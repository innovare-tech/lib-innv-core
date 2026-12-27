// O que sai pela rede é o que quem chamou mandou, contra um servidor de verdade.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:innovare_core/data/auth_manager.dart';
import 'package:innovare_core/data/rest_connect.dart';
import 'package:innovare_core/data/rest_context.dart';
import 'package:innovare_core/data/rest_options.dart';

class _Context extends RestContext {
  final String _uri;
  _Context(this._uri);

  @override
  String uri() => _uri;

  @override
  RestOptions? options() => null;
}

class _Auth extends AuthManager {
  String token = 'velho';

  @override
  String getAccessToken() => token;

  @override
  Future<bool> refreshToken() async {
    token = 'novo';
    return true;
  }

  @override
  Future<void> logout() async {}
}

class _Api extends RestConnect<_Context> {
  _Api(super.context, super.auth);
}

void main() {
  late HttpServer server;
  late _Api api;
  late List<String> received;
  late bool expired;

  setUp(() async {
    RestConnect.resetSessionState();
    received = [];
    expired = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final denied = expired && request.headers.value('authorization') != 'Bearer novo';
      if (!denied) received.add(body);
      request.response
        ..statusCode = denied ? HttpStatus.unauthorized : HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write('{"successful": true, "code": "ok"}');
      await request.response.close();
    });
    api = _Api(_Context('http://127.0.0.1:${server.port}'), _Auth());
  });

  tearDown(() => server.close(force: true));

  FormData file(String content) =>
      FormData({'file': MultipartFile(utf8.encode(content), filename: 'a.txt')});

  test('um envio menor logo depois do maior, no mesmo endereço, chega como foi escrito', () async {
    await api.doPUT('/agente', body: {'nome': 'Maria com um nome bem comprido'});
    await api.doPUT('/agente', body: {'nome': 'Ana'});
    await api.doPOST('/mensagens', body: {'texto': 'Meu carro parou na estrada'});
    await api.doPOST('/mensagens', body: {'texto': 'ABC1D23'});

    expect([for (final body in received) (jsonDecode(body) as Map).values.single],
        ['Maria com um nome bem comprido', 'Ana', 'Meu carro parou na estrada', 'ABC1D23']);
  });

  test('dois arquivos seguidos, o segundo menor: vão os dois', () async {
    await api.doPOST('/arquivos', body: file('um arquivo grande ' * 20));
    await api.doPOST('/arquivos', body: file('pequeno'));

    expect(received, hasLength(2));
    expect(received.last, contains('pequeno'));
    expect(received.last, isNot(contains('um arquivo grande')));
  });

  test('o acesso venceu no meio do envio do arquivo: ele vai inteiro na segunda tentativa', () async {
    expired = true;
    await api.doPOST('/arquivos', body: file('conteúdo do arquivo'));

    expect(received.single, contains('conteúdo do arquivo'));
  });
}
