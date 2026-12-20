import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Valida credenciais Xtream Codes e monta o endereço M3U Plus.
/// A autenticação é feita antes de iniciar a importação SQLite.
class AutenticadorXtream {
  final http.Client _cliente;
  final bool _clienteProprio;
  final Duration tempoLimite;

  AutenticadorXtream({
    http.Client? cliente,
    this.tempoLimite = const Duration(seconds: 25),
  })  : _cliente = cliente ?? http.Client(),
        _clienteProprio = cliente == null;

  Future<Uri> autenticar({
    required String servidor,
    required String usuario,
    required String senha,
  }) async {
    final base = Uri.tryParse(servidor.trim());
    if (base == null ||
        !base.hasAuthority ||
        base.host.isEmpty ||
        (base.scheme != 'http' && base.scheme != 'https')) {
      throw const FormatException(
        'Servidor inválido. Informe o endereço HTTP ou HTTPS do provedor.',
      );
    }
    if (usuario.trim().isEmpty || senha.isEmpty) {
      throw const FormatException('Usuário e senha são obrigatórios.');
    }

    final endpoint = base.resolve('player_api.php').replace(
      queryParameters: {
        'username': usuario.trim(),
        'password': senha,
      },
    );

    try {
      final resposta = await _cliente
          .get(
            endpoint,
            headers: const {'Accept': 'application/json'},
          )
          .timeout(tempoLimite);

      if (resposta.statusCode < 200 || resposta.statusCode >= 300) {
        throw StateError(
          'O servidor Xtream respondeu HTTP ${resposta.statusCode}.',
        );
      }

      final dados = jsonDecode(utf8.decode(resposta.bodyBytes));
      if (dados is! Map<String, dynamic>) {
        throw const FormatException(
          'Resposta de autenticação Xtream inválida.',
        );
      }

      final usuarioInfo = dados['user_info'];
      if (usuarioInfo is! Map) {
        throw const FormatException(
          'O provedor não retornou os dados de autenticação esperados.',
        );
      }

      final autenticado = usuarioInfo['auth'];
      final autorizado = autenticado == 1 ||
          autenticado == true ||
          autenticado?.toString() == '1';
      if (!autorizado) {
        throw const FormatException(
          'Usuário ou senha rejeitados pelo provedor Xtream.',
        );
      }

      return base.resolve('get.php').replace(
        queryParameters: {
          'username': usuario.trim(),
          'password': senha,
          'type': 'm3u_plus',
          'output': 'ts',
        },
      );
    } on TimeoutException {
      throw const TimeoutException(
        'O provedor Xtream demorou demais para responder à autenticação.',
      );
    } on FormatException {
      rethrow;
    } on StateError {
      rethrow;
    } catch (_) {
      throw const http.ClientException(
        'Não foi possível conectar ao servidor Xtream.',
      );
    }
  }

  void dispose() {
    if (_clienteProprio) _cliente.close();
  }
}
