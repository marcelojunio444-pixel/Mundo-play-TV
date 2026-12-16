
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

/// Lê uma M3U sem utilizar o classificador e sem acessar o SQLite.
///
/// Os registros são gravados progressivamente em JSONL.
/// O resumo é atualizado periodicamente e também quando
/// ocorre uma interrupção.
class AuditorBrutoPlaylist {
  static const Duration tempoLimitePadrao =
      Duration(seconds: 45);

  static const int intervaloGravacao = 100;

  final http.Client _cliente;
  final bool _clienteProprio;
  final Duration tempoLimite;

  bool _encerrado = false;
  bool _auditando = false;

  AuditorBrutoPlaylist({
    http.Client? cliente,
    this.tempoLimite = tempoLimitePadrao,
  })  : _cliente = cliente ?? http.Client(),
        _clienteProprio = cliente == null {
    if (tempoLimite <= Duration.zero) {
      throw ArgumentError(
        'O tempo limite deve ser maior que zero.',
      );
    }
  }

  Future<ResultadoAuditoriaBruta> auditar({
    required String endereco,
    required Directory diretorio,
  }) async {
    if (_encerrado) {
      throw StateError(
        'O auditor já foi encerrado.',
      );
    }

    if (_auditando) {
      throw StateError(
        'Já existe uma auditoria em andamento.',
      );
    }

    _auditando = true;

    final url = endereco.trim();
    final uri = Uri.tryParse(url);

    if (url.isEmpty ||
        uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      _auditando = false;

      throw ArgumentError(
        'Informe uma URL HTTP ou HTTPS válida.',
      );
    }

    IOSink? gravador;

    late File arquivoRegistros;
    late File arquivoResumo;

    final agora = DateTime.now().toUtc();

    final identificador = agora
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');

    int totalRegistros = 0;
    int registrosInvalidos = 0;
    int linhasLidas = 0;
    int registrosDesdeGravacao = 0;

    final Map<String, int> grupos = {};
    final Map<String, int> atributosEncontrados = {};

    String status = 'iniciando';
    String? erroTipo;

    String? linhaExtinf;
    int? numeroLinhaExtinf;

    Future<void> atualizarResumo() async {
      final resumo = <String, dynamic>{
        'versao': 1,
        'identificador': identificador,
        'inicio_utc': agora.toIso8601String(),
        'atualizacao_utc':
            DateTime.now().toUtc().toIso8601String(),
        'status': status,
        'total_registros': totalRegistros,
        'registros_invalidos': registrosInvalidos,
        'linhas_lidas': linhasLidas,
        'grupos': grupos,
        'atributos_encontrados': atributosEncontrados,
        'erro_tipo': erroTipo,
        'arquivo_registros': 'registros.jsonl',
        'observacao':
            'Auditoria bruta. Nenhuma classificação foi aplicada.',
        'seguranca':
            'URLs e atributos sensíveis são mascarados.',
      };

      await arquivoResumo.writeAsString(
        const JsonEncoder.withIndent('  ').convert(resumo),
        encoding: utf8,
        flush: true,
      );
    }

    try {
      await diretorio.create(recursive: true);

      final pastaAuditoria = Directory(
        '${diretorio.path}${Platform.pathSeparator}auditoria_$identificador',
      );

      await pastaAuditoria.create(recursive: true);

      arquivoRegistros = File(
        '${pastaAuditoria.path}${Platform.pathSeparator}registros.jsonl',
      );

      arquivoResumo = File(
        '${pastaAuditoria.path}${Platform.pathSeparator}resumo.json',
      );

      gravador = arquivoRegistros.openWrite(
        mode: FileMode.write,
        encoding: utf8,
      );

      status = 'conectando';
      await atualizarResumo();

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
        await resposta.stream.drain<void>();

        throw HttpException(
          'Resposta HTTP ${resposta.statusCode}.',
        );
      }

      final contentType =
          resposta.headers['content-type']?.toLowerCase() ?? '';

      if (contentType.contains('text/html') ||
          contentType.contains('application/xhtml')) {
        await resposta.stream.drain<void>();

        throw const FormatException(
          'O servidor respondeu HTML em vez de uma playlist.',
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

      status = 'recebendo';
      await atualizarResumo();

      final linhas = resposta.stream
          .transform(decoder)
          .transform(const LineSplitter())
          .timeout(tempoLimite);

      await for (final linhaOriginal in linhas) {
        if (_encerrado) {
          throw StateError(
            'Auditoria interrompida pelo aplicativo.',
          );
        }

        linhasLidas++;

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

        if (linhaExtinf == null) {
          registrosInvalidos++;
          continue;
        }

        final extinf = linhaExtinf!;
        final linhaExtinfAtual = numeroLinhaExtinf!;

        linhaExtinf = null;
        numeroLinhaExtinf = null;

        final separador = _localizarSeparadorNome(extinf);

        if (separador < 0) {
          registrosInvalidos++;
          continue;
        }

        final cabecalho = extinf.substring(0, separador);
        final nome = extinf.substring(separador + 1).trim();

        if (nome.isEmpty || linha.isEmpty) {
          registrosInvalidos++;
          continue;
        }

        final atributos = _extrairAtributos(cabecalho);

        final grupo = atributos['group-title'] ?? '';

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
          'nome': nome,
          'grupo': grupo,
          'atributos': _sanitizarAtributos(atributos),
          'url': _mascararUrl(linha),
        };

        gravador.writeln(jsonEncode(registro));

        totalRegistros++;
        registrosDesdeGravacao++;

        if (registrosDesdeGravacao >= intervaloGravacao) {
          await gravador.flush();
          registrosDesdeGravacao = 0;
          await atualizarResumo();
        }
      }

      if (linhaExtinf != null) {
        registrosInvalidos++;
      }

      status = 'concluida';
    } catch (erro) {
      status = 'interrompida';
      erroTipo = erro.runtimeType.toString();
    } finally {
      if (gravador != null) {
        try {
          await gravador.flush();
          await gravador.close();
        } catch (_) {
          status = 'interrompida';
          erroTipo ??= 'ErroGravacao';
        }
      }

      if (!_encerrado || arquivoResumoExiste(diretorio)) {
        // O resumo final é gravado depois do fechamento
        // do JSONL, preservando os registros já recebidos.
        try {
          await atualizarResumo();
        } catch (_) {
          status = 'interrompida';
          erroTipo ??= 'ErroResumo';
        }
      }

      _auditando = false;
    }

    return ResultadoAuditoriaBruta(
      diretorio: arquivoRegistros.parent.path,
      arquivoRegistros: arquivoRegistros.path,
      arquivoResumo: arquivoResumo.path,
      totalRegistros: totalRegistros,
      registrosInvalidos: registrosInvalidos,
      linhasLidas: linhasLidas,
      status: status,
    );
  }

  Map<String, String> _extrairAtributos(String cabecalho) {
    final atributos = <String, String>{};

    final regex = RegExp(
      r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
    );

    for (final match in regex.allMatches(cabecalho)) {
      final chave = match.group(1)!.toLowerCase();

      var valor = match.group(2)!.trim();

      if (valor.length >= 2 &&
          ((valor.startsWith('"') && valor.endsWith('"')) ||
              (valor.startsWith("'") && valor.endsWith("'")))) {
        valor = valor.substring(1, valor.length - 1);
      }

      atributos[chave] = valor;
    }

    return atributos;
  }

  Map<String, String> _sanitizarAtributos(
    Map<String, String> atributos,
  ) {
    final resultado = <String, String>{};

    for (final entrada in atributos.entries) {
      final chave = entrada.key;
      final valor = entrada.value;

      if (_atributoSensivel(chave)) {
        resultado[chave] = '[REMOVIDO]';
      } else if (valor.startsWith('http://') ||
          valor.startsWith('https://')) {
        resultado[chave] = _mascararUrl(valor);
      } else {
        resultado[chave] = valor;
      }
    }

    return resultado;
  }

  bool _atributoSensivel(String chave) {
    return RegExp(
      r'password|passwd|token|authorization|auth|secret|api[_-]?key',
      caseSensitive: false,
    ).hasMatch(chave);
  }

  String _mascararUrl(String valor) {
    final uri = Uri.tryParse(valor);

    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return '[URL NÃO VALIDADA]';
    }

    final parametros = <String, String>{};

    for (final entrada in uri.queryParametersAll.entries) {
      final chave = entrada.key;

      final sensivel = _atributoSensivel(chave);

      parametros[chave] = sensivel
          ? '[REMOVIDO]'
          : entrada.value.join(',');
    }

    final partes = uri.pathSegments.toList();

    if (partes.length >= 4 &&
        const {'live', 'movie', 'series'}.contains(
          partes.first.toLowerCase(),
        )) {
      partes[1] = '[REMOVIDO]';
      partes[2] = '[REMOVIDO]';
    }

    final urlSegura = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      pathSegments: partes,
      queryParameters:
          parametros.isEmpty ? null : parametros,
    );

    return urlSegura.toString();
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

  bool arquivoResumoExiste(Directory diretorio) {
    return diretorio.existsSync();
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
