
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';

class ErroCarregamentoPlaylist implements Exception {
  final String mensagem;

  const ErroCarregamentoPlaylist(this.mensagem);

  @override
  String toString() => mensagem;
}

class CarregadorPlaylist {
  static const Duration tempoLimitePadrao = Duration(seconds: 45);

  final http.Client _cliente;
  final bool _clienteProprio;
  final AnalisadorPlaylist _analisador;
  final Duration tempoLimite;

  bool _encerrado = false;

  CarregadorPlaylist({
    http.Client? cliente,
    AnalisadorPlaylist? analisador,
    this.tempoLimite = tempoLimitePadrao,
  })  : _cliente = cliente ?? http.Client(),
        _clienteProprio = cliente == null,
        _analisador = analisador ?? AnalisadorPlaylist();

  Stream<ItemPlaylist> carregar(String endereco) async* {
    if (_encerrado) {
      throw StateError(
        'O carregador já foi encerrado.',
      );
    }

    final url = endereco.trim();

    if (url.isEmpty) {
      throw const ErroCarregamentoPlaylist(
        'Informe o endereço da playlist.',
      );
    }

    if (tempoLimite <= Duration.zero) {
      throw ArgumentError(
        'O tempo limite deve ser maior que zero.',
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

      final contentType =
          resposta.headers['content-type']?.toLowerCase() ?? '';

      final charset = RegExp(
        r'charset\s*=\s*["\x27]?([^;"\s]+)',
        caseSensitive: false,
      ).firstMatch(contentType)?.group(1)?.toLowerCase();

      final decoder = charset == 'iso-8859-1' ||
              charset == 'latin1' ||
              charset == 'latin-1'
          ? latin1.decoder
          : utf8.decoder;

      final linhas = resposta.stream
          .transform(decoder)
          .transform(const LineSplitter())
          .timeout(tempoLimite);

      String? linhaExtinf;
      int totalProcessado = 0;

      await for (final linhaOriginal in linhas) {
        final linha = linhaOriginal.trim();

        if (linha.isEmpty) {
          continue;
        }

        if (linha.startsWith('#EXTINF:')) {
          if (linhaExtinf != null) {
            throw const ErroCarregamentoPlaylist(
              'Registro incompleto: um EXTINF não possui URL.',
            );
          }

          linhaExtinf = linha;
          continue;
        }

        // Ignora comentários e diretivas entre EXTINF e URL.
        if (linha.startsWith('#')) {
          continue;
        }

        if (linhaExtinf == null) {
          continue;
        }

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

        if (itens.isEmpty) {
          throw const ErroCarregamentoPlaylist(
            'Não foi possível interpretar um conteúdo da playlist.',
          );
        }

        for (final item in itens) {
          totalProcessado++;
          yield item;
        }
      }

      if (linhaExtinf != null) {
        throw const ErroCarregamentoPlaylist(
          'A playlist terminou com um registro sem URL.',
        );
      }

      if (totalProcessado == 0) {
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

  void dispose() {
    if (_encerrado) return;

    _encerrado = true;

    if (_clienteProprio) {
      _cliente.close();
    }
  }
}
