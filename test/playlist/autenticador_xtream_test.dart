import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mundo_play_tv/playlist/autenticador_xtream.dart';

class ClienteXtreamFalso extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest) executar;
  Uri? requisicao;

  ClienteXtreamFalso(this.executar);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requisicao = request.url;
    final response = await executar(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

void main() {
  group('Autenticador Xtream', () {
    test('Valida credenciais e gera URL M3U Plus', () async {
      final cliente = ClienteXtreamFalso((_) async => http.Response(
            jsonEncode({'user_info': {'auth': 1}}),
            200,
            headers: {'content-type': 'application/json'},
          ));
      final autenticador = AutenticadorXtream(cliente: cliente);

      final playlist = await autenticador.autenticar(
        servidor: 'https://provedor.exemplo:8080',
        usuario: 'cliente',
        senha: 'senha segura',
      );

      expect(cliente.requisicao?.path, '/player_api.php');
      expect(cliente.requisicao?.queryParameters['username'], 'cliente');
      expect(playlist.path, '/get.php');
      expect(playlist.queryParameters['type'], 'm3u_plus');
      expect(playlist.queryParameters['output'], 'ts');
      expect(playlist.queryParameters['password'], 'senha segura');

      autenticador.dispose();
    });

    test('Rejeita credenciais inválidas', () async {
      final cliente = ClienteXtreamFalso((_) async => http.Response(
            jsonEncode({'user_info': {'auth': 0}}),
            200,
          ));
      final autenticador = AutenticadorXtream(cliente: cliente);

      await expectLater(
        autenticador.autenticar(
          servidor: 'https://provedor.exemplo',
          usuario: 'cliente',
          senha: 'errada',
        ),
        throwsA(isA<FormatException>()),
      );

      autenticador.dispose();
    });
  });
}
