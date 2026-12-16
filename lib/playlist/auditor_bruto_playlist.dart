
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Resultado de uma auditoria bruta da playlist.
class ResultadoAuditoriaBruta {
  final String diretorio;
  final String arquivoRegistros;
  final String arquivoResumo;
  final int totalRegistros;
  final int registrosInvalidos;
  final int linhasLidas;
  final String status;

  const ResultadoAuditoriaBruta({
    required this.diretorio,
    required this.arquivoRegistros,
    required this.arquivoResumo,
    required this.totalRegistros,
    required this.registrosInvalidos,
    required this.linhasLidas,
    required this.status,
  });
}

/// Auditoria bruta da playlist.
///
/// Não classifica conteúdos e não utiliza SQLite.
/// Registra os dados originais recebidos e preserva
/// os registros já gravados em caso de interrupção.
class AuditorBrutoPlaylist {
  static const Duration tempoLimitePadrao =
      Duration(seconds: 45);

  static const Duration duracaoMaximaPadrao =
      Duration(minutes: 15);

  static const int intervaloGravacao = 100;

  static const Set<String> _esquemasPermitidos = {
    'http',
    'https',
    'rtmp',
    'rtsp',
    'udp',
    'rtp',
  };

  final http.Client _cliente;
  final bool _clienteProprio;
  final Duration tempoLimite;
  final Duration duracaoMaxima;

  bool _encerrado = false;
  bool _auditando = false;

  AuditorBrutoPlaylist({
    http.Client? cliente,
    this.tempoLimite = tempoLimitePadrao,
    this.duracaoMaxima = duracaoMaximaPadrao,
  })  : _cliente = cliente ?? http.Client(),
        _clienteProprio = cliente == null {
    if (tempoLimite <= Duration.zero) {
      throw ArgumentError(
        'O tempo limite deve ser maior que zero.',
      );
    }

    if (duracaoMaxima <= Duration.zero) {
      throw ArgumentError(
        'A duração máxima deve ser maior que zero.',
      );
    }
  }

  Future<ResultadoAuditoriaBruta> auditar({
    required String endereco,
    required Directory diretorio,
  }) async {
    if (_encerrado) {
      throw StateError('O auditor já foi encerrado.');
    }

    if (_auditando) {
      throw StateError(
        'Já existe uma auditoria em andamento.',
      );
    }

    final enderecoLimpo = endereco.trim();
    final uri = Uri.tryParse(enderecoLimpo);

    if (enderecoLimpo.isEmpty ||
        uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      throw ArgumentError(
        'Informe uma URL HTTP ou HTTPS válida para a playlist.',
      );
    }

    _auditando = true;

    File? arquivoRegistros;
    File? arquivoResumo;
    IOSink? gravador;

    final agora = DateTime.now().toUtc();
    final cronometro = Stopwatch()..start();

    final identificador = agora
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');

    int totalRegistros = 0;
    int registrosInvalidos = 0;
    int linhasLidas = 0;
    int registrosDesdeGravacao = 0;

    int? codigoHttp;

    String status = 'iniciando';
    String etapa = 'preparacao';

    String? erroTipo;
    String? erroMensagem;
    String? erroStackTrace;
    int? linhaErro;

    String? erroFinalizacaoTipo;
    String? erroFinalizacaoMensagem;
    String? erroFinalizacaoStackTrace;

    String? urlRespostaFinal;
    String? contentType;
    String? charset;

    Map<String, String> cabecalhosResposta = {};
    Map<String, String> cabecalhosRequisicao = {};

    final Map<String, int> grupos = {};
    final Map<String, int> atributosEncontrados = {};
    final Map<String, int> protocolosEncontrados = {};

    String? linhaExtinf;
    int? numeroLinhaExtinf;

    /// Registra a primeira falha sem permitir que uma falha
    /// posterior de finalização apague o diagnóstico original.
    void registrarFalha(
      Object erro,
      StackTrace stackTrace, {
      required String etapaFalha,
    }) {
      status = 'interrompida';

      if (erroTipo == null) {
        erroTipo = erro.runtimeType.toString();
        erroMensagem = erro.toString();
        erroStackTrace = stackTrace.toString();
        etapa = etapaFalha;
        linhaErro ??= linhasLidas;
      } else {
        erroFinalizacaoTipo ??= erro.runtimeType.toString();
        erroFinalizacaoMensagem ??= erro.toString();
        erroFinalizacaoStackTrace ??= stackTrace.toString();
      }
    }

    Future<void> atualizarResumo() async {
      final arquivo = arquivoResumo;

      if (arquivo == null) {
        return;
      }

      final resumo = <String, dynamic>{
        'versao': 6,
        'identificador': identificador,
        'inicio_utc': agora.toIso8601String(),
        'atualizacao_utc':
            DateTime.now().toUtc().toIso8601String(),
        'duracao_segundos':
            cronometro.elapsed.inMilliseconds / 1000,
        'duracao_maxima_segundos': duracaoMaxima.inSeconds,
        'limite_inatividade_segundos': tempoLimite.inSeconds,

        'status': status,
        'etapa': etapa,

        'total_registros': totalRegistros,
        'registros_invalidos': registrosInvalidos,
        'linhas_lidas': linhasLidas,
        'linha_erro': linhaErro,

        'codigo_http': codigoHttp,
        'url_playlist': enderecoLimpo,
        'url_resposta_final': urlRespostaFinal,
        'content_type': contentType,
        'charset': charset,

        'cabecalhos_requisicao': cabecalhosRequisicao,
        'cabecalhos_resposta': cabecalhosResposta,

        'erro_tipo': erroTipo,
        'erro_mensagem': erroMensagem,
        'erro_stack_trace': erroStackTrace,

        'erro_finalizacao_tipo': erroFinalizacaoTipo,
        'erro_finalizacao_mensagem': erroFinalizacaoMensagem,
        'erro_finalizacao_stack_trace':
            erroFinalizacaoStackTrace,

        'grupos': grupos,
        'atributos_encontrados': atributosEncontrados,
        'protocolos_encontrados': protocolosEncontrados,

        'arquivo_registros': 'registros.jsonl',

        'classificacao_aplicada': false,
        'sqlite_utilizado': false,

        'observacao':
            'Auditoria bruta. Nenhuma classificação foi aplicada.',
        'observacao_dados':
            'Relatório técnico integral. Pode conter URLs, '
                'credenciais e informações de acesso do provedor.',
      };

      // Grava primeiro em arquivo temporário. O arquivo de resumo
      // anterior só é substituído depois que a nova gravação termina.
      final temporario = File('${arquivo.path}.tmp');

      try {
        await temporario.writeAsString(
          const JsonEncoder.withIndent('  ').convert(resumo),
          encoding: utf8,
          flush: true,
        );

        // No Android, rename no mesmo diretório substitui o destino
        // atomicamente, evitando deixar um resumo parcialmente escrito.
        await temporario.rename(arquivo.path);
      } finally {
        if (await temporario.exists()) {
          try {
            await temporario.delete();
          } catch (_) {
            // A falha de limpeza não deve apagar o erro principal.
          }
        }
      }
    }

    try {
      etapa = 'criacao_diretorio';

      await diretorio.create(recursive: true);

      final pastaAuditoria = Directory(
        '${diretorio.path}${Platform.pathSeparator}'
        'auditoria_$identificador',
      );

      await pastaAuditoria.create(recursive: true);

      arquivoRegistros = File(
        '${pastaAuditoria.path}${Platform.pathSeparator}'
        'registros.jsonl',
      );

      arquivoResumo = File(
        '${pastaAuditoria.path}${Platform.pathSeparator}'
        'resumo.json',
      );

      gravador = arquivoRegistros.openWrite(
        mode: FileMode.write,
        encoding: utf8,
      );

      status = 'conectando';
      etapa = 'preparacao_requisicao';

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

      cabecalhosRequisicao =
          Map<String, String>.from(requisicao.headers);

      await atualizarResumo();

      etapa = 'conexao_http';

      final resposta = await _cliente
          .send(requisicao)
          .timeout(tempoLimite);

      codigoHttp = resposta.statusCode;

      urlRespostaFinal =
          resposta.request?.url.toString();

      cabecalhosResposta =
          Map<String, String>.from(resposta.headers);

      contentType =
          resposta.headers['content-type'];

      if (resposta.statusCode < 200 ||
          resposta.statusCode >= 300) {
        throw HttpException(
          'O servidor respondeu com HTTP ${resposta.statusCode}.',
        );
      }

      if ((contentType ?? '').toLowerCase().contains('text/html') ||
          (contentType ?? '').toLowerCase().contains('application/xhtml')) {
        throw const FormatException(
          'O servidor respondeu HTML em vez de uma playlist.',
        );
      }

      charset = RegExp(
        r'charset\s*=\s*["\x27]?([^;"\s]+)',
        caseSensitive: false,
      ).firstMatch(contentType ?? '')?.group(1);

      final charsetNormalizado = charset?.toLowerCase();

      final StreamTransformer<List<int>, String> decoder =
          charsetNormalizado == 'iso-8859-1' ||
                  charsetNormalizado == 'latin1' ||
                  charsetNormalizado == 'latin-1'
              ? latin1.decoder
              : const Utf8Decoder(allowMalformed: true);

      etapa = 'recebimento';
      status = 'recebendo';

      await atualizarResumo();

      final linhas = resposta.stream
          .transform(decoder)
          .transform(const LineSplitter());

      final iterador = StreamIterator<String>(linhas);

      try {
        while (true) {
          if (_encerrado) {
            throw StateError(
              'Auditoria interrompida pelo aplicativo.',
            );
          }

          final restante =
              duracaoMaxima - cronometro.elapsed;

          if (restante <= Duration.zero) {
            throw TimeoutException(
              'A duração máxima da auditoria foi atingida.',
            );
          }

          final limiteEspera = restante < tempoLimite
              ? restante
              : tempoLimite;

          bool possuiLinha;

          try {
            possuiLinha = await iterador
                .moveNext()
                .timeout(limiteEspera);
          } on TimeoutException {
            if (cronometro.elapsed >= duracaoMaxima) {
              throw TimeoutException(
                'A duração máxima da auditoria foi atingida.',
              );
            }

            throw TimeoutException(
              'O servidor ficou sem enviar dados durante '
              '${tempoLimite.inSeconds} segundos.',
            );
          }

          if (!possuiLinha) {
            break;
          }

          final linhaOriginal = iterador.current;

          linhasLidas++;

          etapa = 'processamento_linha';
          linhaErro = linhasLidas;

          final linha = linhaOriginal
              .replaceFirst('\uFEFF', '')
              .trim();

          if (linha.isEmpty) {
            continue;
          }

          if (linha.startsWith('#EXTINF:')) {
            if (linhaExtinf != null) {
              registrosInvalidos++;
            }

            linhaExtinf = linha;
            numeroLinhaExtinf = linhasLidas;
            continue;
          }

          if (linha.startsWith('#')) {
            continue;
          }

          final extinf = linhaExtinf;

          if (extinf == null) {
            registrosInvalidos++;
            continue;
          }

          final linhaExtinfAtual = numeroLinhaExtinf;

          linhaExtinf = null;
          numeroLinhaExtinf = null;

          if (linhaExtinfAtual == null) {
            registrosInvalidos++;
            continue;
          }

          final urlConteudo = Uri.tryParse(linha);

          if (urlConteudo == null ||
              !urlConteudo.hasAuthority ||
              urlConteudo.host.isEmpty ||
              !_esquemasPermitidos.contains(
                urlConteudo.scheme.toLowerCase(),
              )) {
            registrosInvalidos++;
            continue;
          }

          final protocolo =
              urlConteudo.scheme.toLowerCase();

          protocolosEncontrados.update(
            protocolo,
            (quantidade) => quantidade + 1,
            ifAbsent: () => 1,
          );

          final separador =
              _localizarSeparadorNome(extinf);

          if (separador < 0) {
            registrosInvalidos++;
            continue;
          }

          final cabecalho =
              extinf.substring(0, separador);

          final nome =
              extinf.substring(separador + 1).trim();

          if (nome.isEmpty) {
            registrosInvalidos++;
            continue;
          }

          final atributos =
              _extrairAtributos(cabecalho);

          final grupo =
              atributos['group-title'] ?? '';

          if (grupo.isNotEmpty) {
            grupos.update(
              grupo,
              (quantidade) => quantidade + 1,
              ifAbsent: () => 1,
            );
          }

          for (final chave in atributos.keys) {
            atributosEncontrados.update(
              chave,
              (quantidade) => quantidade + 1,
              ifAbsent: () => 1,
            );
          }

          final registro = <String, dynamic>{
            'numero_registro': totalRegistros + 1,
            'linha_extinf': linhaExtinfAtual,
            'linha_url': linhasLidas,
            'extinf_original': extinf,
            'nome': nome,
            'grupo': grupo,
            'atributos': atributos,
            'protocolo': protocolo,
            'url_original': linha,
          };

          etapa = 'gravacao_registro';

          gravador.writeln(jsonEncode(registro));

          totalRegistros++;
          registrosDesdeGravacao++;

          if (registrosDesdeGravacao >= intervaloGravacao) {
            await gravador.flush();

            registrosDesdeGravacao = 0;

            etapa = 'gravacao_resumo';
            await atualizarResumo();

            etapa = 'recebimento';
          } else {
            etapa = 'recebimento';
          }
        }

        if (linhaExtinf != null) {
          registrosInvalidos++;
        }
      } finally {
        // O cancelamento também é tentado quando moveNext sofre timeout.
        // O erro de cancelamento será tratado pelo catch externo.
        await iterador.cancel();
      }

      status = totalRegistros == 0
          ? 'concluida_sem_registros'
          : 'concluida';

      etapa = 'finalizacao';
      linhaErro = null;
    } catch (erro, stackTrace) {
      final etapaDaFalha = erro is TimeoutException &&
              cronometro.elapsed >= duracaoMaxima
          ? 'limite_duracao'
          : etapa;

      registrarFalha(
        erro,
        stackTrace,
        etapaFalha: etapaDaFalha,
      );
    } finally {
      final gravadorFinal = gravador;

      if (gravadorFinal != null) {
        // Flush e close são tentados separadamente. Assim, uma falha
        // no flush não impede a tentativa de fechar o arquivo.
        try {
          await gravadorFinal.flush();
        } catch (erro, stackTrace) {
          registrarFalha(
            erro,
            stackTrace,
            etapaFalha: 'fechamento_arquivo_flush',
          );
        }

        try {
          await gravadorFinal.close();
        } catch (erro, stackTrace) {
          registrarFalha(
            erro,
            stackTrace,
            etapaFalha: 'fechamento_arquivo',
          );
        }
      }

      cronometro.stop();

      // O resumo final só é atualizado depois da tentativa de fechar
      // o JSONL, para refletir o total efetivamente gravado.
      try {
        await atualizarResumo();
      } catch (erro, stackTrace) {
        registrarFalha(
          erro,
          stackTrace,
          etapaFalha: 'gravacao_resumo',
        );

        // Uma segunda tentativa pode registrar a falha no resumo
        // caso o primeiro erro tenha sido temporário.
        try {
          await atualizarResumo();
        } catch (erroSecundario, stackTraceSecundario) {
          registrarFalha(
            erroSecundario,
            stackTraceSecundario,
            etapaFalha: 'gravacao_resumo',
          );
        }
      }

      _auditando = false;
    }

    final registrosFinal = arquivoRegistros;
    final resumoFinal = arquivoResumo;

    if (registrosFinal == null || resumoFinal == null) {
      throw StateError(
        'Não foi possível criar os arquivos da auditoria.',
      );
    }

    return ResultadoAuditoriaBruta(
      diretorio: registrosFinal.parent.path,
      arquivoRegistros: registrosFinal.path,
      arquivoResumo: resumoFinal.path,
      totalRegistros: totalRegistros,
      registrosInvalidos: registrosInvalidos,
      linhasLidas: linhasLidas,
      status: status,
    );
  }

  Map<String, String> _extrairAtributos(
    String cabecalho,
  ) {
    final atributos = <String, String>{};

    final regex = RegExp(
      r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
    );

    for (final match in regex.allMatches(cabecalho)) {
      final chave = match.group(1);
      final valorOriginal = match.group(2);

      if (chave == null || valorOriginal == null) {
        continue;
      }

      final chaveNormalizada = chave.toLowerCase();

      var valor = valorOriginal.trim();

      if (valor.length >= 2 &&
          ((valor.startsWith('"') && valor.endsWith('"')) ||
              (valor.startsWith("'") && valor.endsWith("'")))) {
        valor = valor.substring(1, valor.length - 1);
      }

      atributos[chaveNormalizada] = valor;
    }

    return atributos;
  }

  int _localizarSeparadorNome(String linha) {
    String? aspasAbertas;

    for (int i = 0; i < linha.length; i++) {
      final caractere = linha[i];

      if (aspasAbertas != null) {
        if (caractere == aspasAbertas) {
          aspasAbertas = null;
        }

        continue;
      }

      if (caractere == '"' || caractere == "'") {
        aspasAbertas = caractere;
        continue;
      }

      if (caractere == ',') {
        return i;
      }
    }

    return -1;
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
