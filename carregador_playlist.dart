
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'analisador_playlist.dart';

/// Erros específicos do carregamento da playlist.
class ErroCarregamentoPlaylist implements Exception {
  final String mensagem;

  const ErroCarregamentoPlaylist(this.mensagem);

  @override
  String toString() => mensagem;
}

/// Carrega e processa playlists M3U progressivamente.
///
/// Não mantém a playlist inteira na memória.
/// Cada conteúdo é entregue individualmente ao consumidor.
class CarregadorPlaylist {
  static const Duration tempoLimitePadrao =
      Duration(seconds: 45);

  final http.Client _cliente;
  final bool _clienteProprio;
  final AnalisadorPlaylist _analisador;
  final Duration tempoLimite;

  CarregadorPlaylist({
    http.Client? cliente,
    AnalisadorPlaylist? analisador,
    this.tempoLimite = tempoLimitePadrao,
  })  : _cliente = cliente ?? http.Client(),
        _clienteProprio = cliente == null,
        _analisador = analisador ?? AnalisadorPlaylist();

  /// Conecta ao servidor e entrega os conteúdos conforme são recebidos.
  ///
  /// O consumidor deve armazenar cada ItemPlaylist recebido,
  /// preferencialmente em um banco de dados local.
  Stream<ItemPlaylist> carregar(String endereco) async* {
    final url = endereco.trim();

    if (url.isEmpty) {
      throw const ErroCarregamentoPlaylist(
        'Informe o endereço da playlist.',
      );
    }

    final uri = Uri.tryParse(url);

    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const ErroCarregamentoPlaylist(
        'Endereço inválido. Utilize HTTP ou HTTPS.',
      );
    }

    try {
      final requisicao = http.Request('GET', uri);

      requisicao.headers['Accept'] =
          'application/x-mpegURL, '
          'application/vnd.apple.mpegurl, '
          'audio/mpegurl, text/plain, */*';

      requisicao.headers['User-Agent'] = 'MundoPlayTV/1.0';

      requisicao.followRedirects = true;

      final resposta = await _cliente
          .send(requisicao)
          .timeout(tempoLimite);

      if (resposta.statusCode < 200 ||
          resposta.statusCode >= 300) {
        throw ErroCarregamentoPlaylist(
          'Erro HTTP ${resposta.statusCode} ao acessar a playlist.',
        );
      }

      final charset = resposta.headers['content-type'] ?? '';

      final decoder = charset.toLowerCase().contains('charset=iso-8859-1')
          ? latin1.decoder
          : utf8.decoder;

      final linhas = resposta.stream
          .transform(decoder)
          .transform(const LineSplitter())
          .timeout(tempoLimite);

      String? linhaExtinf;
      bool encontrouExtinf = false;
      int totalProcessado = 0;

      await for (final linhaOriginal in linhas) {
        final linha = linhaOriginal.trim();

        if (linha.isEmpty) {
          continue;
        }

        if (linha.startsWith('#EXTINF:')) {
          encontrouExtinf = true;

          // Uma nova entrada chegou antes da URL anterior.
          // A entrada incompleta anterior é descartada.
          linhaExtinf = linha;
          continue;
        }

        // Ignora comentários e metadados M3U.
        if (linha.startsWith('#')) {
          continue;
        }

        if (linhaExtinf == null) {
          continue;
        }

        // Reaproveita o analisador já existente.
        // Apenas uma entrada é analisada por vez.
        final resultado = _analisador.analisar(
          '$linhaExtinf\n$linha',
        );

        linhaExtinf = null;

        final itens = <ItemPlaylist>[
          ...resultado.canais,
          ...resultado.filmes,
          ...resultado.series,
          ...resultado.naoClassificados,
        ];

        for (final item in itens) {
          totalProcessado++;
          yield item;
        }
      }

      if (!encontrouExtinf || totalProcessado == 0) {
        throw const ErroCarregamentoPlaylist(
          'Nenhum conteúdo válido foi encontrado na playlist.',
        );
      }
    } on ErroCarregamentoPlaylist {
      rethrow;
    } on TimeoutException {
      throw const ErroCarregamentoPlaylist(
        'O servidor demorou demais para responder.',
      );
    } on http.ClientException {
      throw const ErroCarregamentoPlaylist(
        'Falha na conexão com o servidor.',
      );
    } on FormatException {
      throw const ErroCarregamentoPlaylist(
        'Não foi possível interpretar a codificação da playlist.',
      );
    } catch (_) {
      throw const ErroCarregamentoPlaylist(
        'Ocorreu um erro inesperado ao carregar a playlist.',
      );
    }
  }

  /// Fecha o cliente HTTP quando ele pertence a este carregador.
  void dispose() {
    if (_clienteProprio) {
      _cliente.close();
    }
  }
}
