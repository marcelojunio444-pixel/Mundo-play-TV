import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
        _analisador = analisador ?? AnalisadorPlaylist() {
    if (tempoLimite <= Duration.zero) {
      throw ArgumentError(
        'O tempo limite deve ser maior que zero.',
      );
    }
  }

  Stream<ItemPlaylist> carregar(String endereco) async* {
    if (_encerrado) {
      throw const ErroCarregamentoPlaylist(
        'O carregador já foi encerrado.',
      );
    }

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
        await resposta.stream.listen((_) {}).cancel();

        throw ErroCarregamentoPlaylist(
          _mensagemHttp(resposta.statusCode),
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
      int numeroLinha = 0;

      await for (final linhaOriginal in linhas) {
        numeroLinha++;

        final linha = linhaOriginal
            .replaceFirst('\uFEFF', '')
            .trim();

        if (linha.isEmpty) {
          continue;
        }

        // Detecta páginas HTML devolvidas no lugar da playlist.
        if (_pareceHtml(linha)) {
          throw ErroCarregamentoPlaylist(
            'O servidor devolveu uma página HTML em vez da '
            'playlist M3U. Verifique autenticação, endereço '
            'e possíveis bloqueios do servidor '
            '(linha $numeroLinha).',
          );
        }

        if (linha.startsWith('#EXTINF:')) {
          if (linhaExtinf != null) {
            throw ErroCarregamentoPlaylist(
              'Registro incompleto: um EXTINF não possui URL '
              'antes da próxima entrada (linha $numeroLinha).',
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

        if (resultado.linhasInvalidas > 0 ||
            resultado.total != 1) {
          throw ErroCarregamentoPlaylist(
            'Registro M3U inválido ou incompatível com o '
            'analisador (linha $numeroLinha). '
            'Verifique os atributos, o nome e a URL do conteúdo.',
          );
        }

        final itens = <ItemPlaylist>[
          ...resultado.canais,
          ...resultado.filmes,
          ...resultado.series,
          ...resultado.naoClassificados,
        ];

        if (itens.length != 1) {
          throw ErroCarregamentoPlaylist(
            'O registro da linha $numeroLinha não gerou '
            'exatamente um conteúdo válido.',
          );
        }

        totalProcessado++;

        yield itens.single;
      }

      if (linhaExtinf != null) {
        throw ErroCarregamentoPlaylist(
          'Playlist incompleta: o último EXTINF não possui '
          'endereço (linha $numeroLinha).',
        );
      }

      if (totalProcessado == 0) {
        throw const ErroCarregamentoPlaylist(
          'A resposta do servidor não contém registros M3U '
          'válidos. Verifique se o endereço retorna uma '
          'playlist e não uma página de autenticação ou erro.',
        );
      }
    } on ErroCarregamentoPlaylist {
      rethrow;
    } on TimeoutException {
      throw const ErroCarregamentoPlaylist(
        'Tempo limite excedido: o servidor demorou demais '
        'para responder ou interrompeu o envio da playlist.',
      );
    } on SocketException catch (erro) {
      throw ErroCarregamentoPlaylist(
        'Falha de rede: ${erro.message}. '
        'Verifique a conexão, o DNS e a disponibilidade do servidor.',
      );
    } on http.ClientException catch (erro) {
      throw ErroCarregamentoPlaylist(
        'Falha na comunicação HTTP: ${erro.message}. '
        'Verifique a conexão com o servidor.',
      );
    } on FormatException {
      throw const ErroCarregamentoPlaylist(
        'Erro de codificação: não foi possível interpretar '
        'o texto recebido. Verifique o charset da playlist.',
      );
    } catch (erro) {
      throw ErroCarregamentoPlaylist(
        'Erro inesperado durante a importação: '
        '${erro.runtimeType}. Consulte o diagnóstico técnico.',
      );
    }
  }

  bool _pareceHtml(String linha) {
    final texto = linha.toLowerCase();

    return texto.startsWith('<!doctype html') ||
        texto.startsWith('<html') ||
        texto.startsWith('<head') ||
        texto.startsWith('<body');
  }

  String _mensagemHttp(int statusCode) {
    switch (statusCode) {
      case 400:
        return 'HTTP 400: o servidor considerou a requisição inválida.';

      case 401:
        return 'HTTP 401: autenticação necessária ou credenciais rejeitadas.';

      case 403:
        return 'HTTP 403: acesso negado pelo servidor. Verifique '
            'as permissões e restrições do provedor.';

      case 404:
        return 'HTTP 404: playlist não encontrada no endereço informado.';

      case 408:
        return 'HTTP 408: o servidor encerrou a requisição por tempo excedido.';

      case 429:
        return 'HTTP 429: muitas requisições. O servidor limitou o acesso.';

      default:
        if (statusCode >= 500) {
          return 'HTTP $statusCode: falha no servidor do provedor.';
        }

        return 'HTTP $statusCode: o servidor recusou a requisição.';
    }
  }

  void dispose() {
    if (_encerrado) {
      return;
    }

    _encerrado = true;

    if (_clienteProprio) {
      _cliente.close();
    }
  }
}
