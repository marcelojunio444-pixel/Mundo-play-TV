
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
  // Timeout de inatividade entre blocos recebidos. Não é um limite
  // para a duração total da importação; listas grandes podem levar minutos.
  static const Duration tempoLimitePadrao = Duration(minutes: 3);

  final http.Client _cliente;
  final bool _clienteProprio;
  final AnalisadorPlaylist _analisador;
  final Duration tempoLimite;

  bool _encerrado = false;

  int totalExtinf = 0;
  int totalRegistrosValidos = 0;
  int registrosIgnorados = 0;
  int bytesRecebidos = 0;
  int tempoAnaliseMicros = 0;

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

    totalExtinf = 0;
    totalRegistrosValidos = 0;
    registrosIgnorados = 0;
    bytesRecebidos = 0;
    tempoAnaliseMicros = 0;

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
          'audio/mpegurl, '
          'audio/x-mpegurl, '
          'text/plain, '
          '*/*';

      requisicao.headers['User-Agent'] = 'MundoPlayTV/1.0';

      requisicao.followRedirects = true;
      requisicao.maxRedirects = 5;

      final resposta = await _cliente
          .send(requisicao)
          .timeout(tempoLimite);

      if (resposta.statusCode < 200 ||
          resposta.statusCode >= 300) {
        final mensagem = _mensagemHttp(
          resposta.statusCode,
          resposta.headers,
        );

        await resposta.stream.listen((_) {}).cancel();

        throw ErroCarregamentoPlaylist(mensagem);
      }

      final contentType =
          resposta.headers['content-type']?.toLowerCase() ?? '';

      final cabecalhoCloudflare =
          resposta.headers['cf-mitigated']?.toLowerCase() ?? '';

      if (cabecalhoCloudflare == 'challenge') {
        await resposta.stream.listen((_) {}).cancel();

        throw const ErroCarregamentoPlaylist(
          'O servidor apresentou um desafio de segurança '
          'do Cloudflare. O aplicativo não consegue concluir '
          'essa validação automaticamente. O provedor precisa '
          'liberar o acesso autorizado do aplicativo.',
        );
      }

      if (contentType.contains('text/html') ||
          contentType.contains('application/xhtml')) {
        await resposta.stream.listen((_) {}).cancel();

        final servidor =
            resposta.headers['server']?.toLowerCase() ?? '';

        if (servidor.contains('cloudflare')) {
          throw const ErroCarregamentoPlaylist(
            'O servidor respondeu com uma página HTML do '
            'Cloudflare em vez da playlist M3U. Verifique '
            'as regras de segurança e a liberação do aplicativo '
            'junto ao provedor.',
          );
        }

        throw const ErroCarregamentoPlaylist(
          'O servidor devolveu uma página HTML em vez da '
          'playlist M3U. Verifique o endereço, a autenticação '
          'e a disponibilidade da playlist.',
        );
      }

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
          .map((bloco) {
            bytesRecebidos += bloco.length;
            return bloco;
          })
          .transform(decoder)
          .transform(const LineSplitter())
          .timeout(tempoLimite);

      String? linhaExtinf;
      final diretivasRegistro = <String, String>{};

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

        if (_pareceHtml(linha)) {
          if (_pareceDesafioCloudflare(linha)) {
            throw ErroCarregamentoPlaylist(
              'O servidor apresentou uma página de validação '
              'do Cloudflare na linha $numeroLinha. '
              'O provedor precisa autorizar o acesso do aplicativo.',
            );
          }

          throw ErroCarregamentoPlaylist(
            'O servidor devolveu HTML em vez da playlist M3U '
            '(linha $numeroLinha). Verifique o endereço, '
            'a autenticação e possíveis bloqueios do servidor.',
          );
        }

        if (linha.startsWith('#EXTINF:')) {
          totalExtinf++;
          if (linhaExtinf != null) {
            registrosIgnorados++;
          }

          linhaExtinf = linha;
          diretivasRegistro.clear();
          continue;
        }

        if (linha.startsWith('#EXTGRP:')) {
          if (linhaExtinf != null) {
            final grupo = linha.substring('#EXTGRP:'.length).trim();
            if (grupo.isNotEmpty) diretivasRegistro['group-title'] = grupo;
          }
          continue;
        }

        if (linha.startsWith('#EXTVLCOPT:')) {
          if (linhaExtinf != null) {
            final opcao = linha.substring('#EXTVLCOPT:'.length);
            final separador = opcao.indexOf('=');
            if (separador > 0) {
              final chave = opcao.substring(0, separador).trim().toLowerCase();
              final valor = opcao.substring(separador + 1).trim();
              if (chave.startsWith('http-') && valor.isNotEmpty) {
                diretivasRegistro[chave] = valor;
              } else if (valor.isNotEmpty) {
                diretivasRegistro['m3u-vlcopt-$chave'] = valor;
              }
            }
          }
          continue;
        }

        if (linha.startsWith('#EXTHTTP:')) {
          if (linhaExtinf != null) {
            final bruto = linha.substring('#EXTHTTP:'.length).trim();
            try {
              final cabecalhos = jsonDecode(bruto);
              if (cabecalhos is Map) {
                for (final entrada in cabecalhos.entries) {
                  final chave = entrada.key.toString().trim().toLowerCase();
                  final valor = entrada.value?.toString().trim() ?? '';
                  if (chave.isNotEmpty && valor.isNotEmpty) {
                    diretivasRegistro['http-$chave'] = valor;
                  }
                }
              }
            } on FormatException {
              diretivasRegistro['m3u-exthttp'] = bruto;
            }
          }
          continue;
        }

        if (linha.startsWith('#')) {
          if (linhaExtinf != null) {
            final separador = linha.indexOf(':');
            if (separador > 1) {
              final nomeDiretiva = linha.substring(1, separador)
                  .trim()
                  .toLowerCase();
              final valorDiretiva = linha.substring(separador + 1).trim();
              if (nomeDiretiva.isNotEmpty && valorDiretiva.isNotEmpty) {
                // Diretivas já tratadas acima não são duplicadas. As demais
                // ficam preservadas para diagnóstico e evolução do parser.
                final chave = 'm3u-$nomeDiretiva';
                if (!diretivasRegistro.containsKey(chave)) {
                  diretivasRegistro[chave] = valorDiretiva;
                } else {
                  diretivasRegistro['$chave-2'] = valorDiretiva;
                }
              }
            } else if (linha.startsWith('#KODIPROP:')) {
              diretivasRegistro['m3u-kodiprop'] =
                  linha.substring('#KODIPROP:'.length).trim();
            }
          }
          continue;
        }

        if (linhaExtinf == null) {
          continue;
        }

        final extinfAtual = linhaExtinf;
        linhaExtinf = null;

        // Analisa diretamente um registro.
        // Evita criar ResultadoAnalisePlaylist e listas
        // temporárias para cada conteúdo da playlist.
        final cronometroAnalise = Stopwatch()..start();
        final item = _analisador.analisarRegistro(
          extinfAtual,
          linha,
          diretivas: Map<String, String>.from(diretivasRegistro),
        );
        cronometroAnalise.stop();
        tempoAnaliseMicros += cronometroAnalise.elapsedMicroseconds;
        diretivasRegistro.clear();

        if (item == null) {
          registrosIgnorados++;
          continue;
        }

        totalProcessado++;
        totalRegistrosValidos++;

        yield item;
      }

      if (linhaExtinf != null) {
        registrosIgnorados++;
      }

      final tamanhoDeclarado = int.tryParse(
        resposta.headers['content-length'] ?? '',
      );
      final codificacaoConteudo =
          resposta.headers['content-encoding']?.toLowerCase() ?? '';
      if (tamanhoDeclarado != null &&
          (codificacaoConteudo.isEmpty || codificacaoConteudo == 'identity') &&
          bytesRecebidos != tamanhoDeclarado) {
        throw ErroCarregamentoPlaylist(
          'A transferência foi interrompida: o servidor declarou '
          '$tamanhoDeclarado bytes, mas o aplicativo recebeu '
          '$bytesRecebidos bytes. O catálogo anterior foi preservado.',
        );
      }

      if (totalProcessado == 0) {
        throw ErroCarregamentoPlaylist(
          'A resposta do servidor não contém registros M3U '
          'válidos. Foram encontrados $registrosIgnorados '
          'registros incompletos ou inválidos. Verifique '
          'o endereço, a autenticação e o formato da playlist.',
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
        _mensagemSocket(erro),
      );
    } on HandshakeException {
      throw const ErroCarregamentoPlaylist(
        'Falha na negociação HTTPS. Verifique o certificado '
        'e a configuração de segurança TLS do servidor.',
      );
    } on HttpException {
      throw const ErroCarregamentoPlaylist(
        'A conexão HTTP foi interrompida ou o servidor '
        'enviou uma resposta inválida.',
      );
    } on http.ClientException {
      throw const ErroCarregamentoPlaylist(
        'Falha na comunicação HTTP. A conexão com o servidor '
        'foi interrompida ou não pôde ser estabelecida.',
      );
    } on FormatException {
      throw const ErroCarregamentoPlaylist(
        'Erro de codificação: não foi possível interpretar '
        'o texto recebido. Verifique o charset da playlist.',
      );
    } catch (erro) {
      throw ErroCarregamentoPlaylist(
        'Erro inesperado durante a importação: '
        '${erro.runtimeType}.',
      );
    }
  }

  String _mensagemSocket(SocketException erro) {
    final mensagem = erro.message.toLowerCase();

    final falhaDns = mensagem.contains('failed host lookup') ||
        mensagem.contains('name or service not known') ||
        mensagem.contains('temporary failure in name resolution') ||
        mensagem.contains('no address associated with hostname') ||
        mensagem.contains('nodename nor servname') ||
        mensagem.contains('getaddrinfo failed') ||
        mensagem.contains('eai_noname');

    if (falhaDns) {
      return 'Falha de DNS: não foi possível localizar o '
          'servidor informado. Verifique o domínio, a conexão '
          'e a resolução DNS.';
    }

    if (mensagem.contains('connection refused')) {
      return 'Conexão recusada: o servidor foi localizado, '
          'mas recusou a conexão.';
    }

    if (mensagem.contains('connection timed out') ||
        mensagem.contains('timed out')) {
      return 'Tempo limite de conexão excedido. O servidor '
          'não respondeu dentro do prazo.';
    }

    if (mensagem.contains('network is unreachable') ||
        mensagem.contains('no route to host')) {
      return 'Falha de rede: não existe uma rota disponível '
          'para alcançar o servidor.';
    }

    return 'Falha de rede: não foi possível estabelecer ou '
        'manter a conexão com o servidor. Verifique a internet, '
        'o DNS e a disponibilidade do provedor.';
  }

  bool _pareceHtml(String linha) {
    final texto = linha.trimLeft().toLowerCase();

    return texto.startsWith('<!doctype html') ||
        texto.startsWith('<html') ||
        texto.startsWith('<head') ||
        texto.startsWith('<body') ||
        texto.startsWith('<script') ||
        texto.startsWith('<title');
  }

  bool _pareceDesafioCloudflare(String linha) {
    final texto = linha.toLowerCase();

    return texto.contains('challenge-platform') ||
        texto.contains('cf-chl-') ||
        texto.contains('just a moment') ||
        texto.contains('attention required') ||
        texto.contains('cloudflare');
  }

  String _mensagemHttp(
    int statusCode,
    Map<String, String> headers,
  ) {
    final servidor =
        headers['server']?.toLowerCase() ?? '';

    final identificadorCloudflare =
        headers.containsKey('cf-ray');

    final indicioCloudflare =
        servidor.contains('cloudflare') ||
        identificadorCloudflare ||
        headers.containsKey('cf-mitigated');

    if (statusCode == 403 && indicioCloudflare) {
      return 'HTTP 403: o Cloudflare ou uma regra de segurança '
          'do servidor negou o acesso. O provedor precisa '
          'verificar a liberação do aplicativo.';
    }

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
