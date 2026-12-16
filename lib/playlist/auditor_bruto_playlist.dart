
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

/// Auditoria bruta, sem classificação e sem acesso ao SQLite.
///
/// Os registros são gravados progressivamente em JSONL.
/// O resumo é atualizado periodicamente e ao final.
class AuditorBrutoPlaylist {
  static const Duration tempoLimitePadrao =
      Duration(seconds: 45);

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

    final identificador = agora
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');

    int totalRegistros = 0;
    int registrosInvalidos = 0;
    int linhasLidas = 0;
    int registrosDesdeGravacao = 0;

    int? codigoHttp;

    final Map<String, int> grupos = {};
    final Map<String, int> atributosEncontrados = {};

    String status = 'iniciando';
    String? erroTipo;

    String? linhaExtinf;
    int? numeroLinhaExtinf;

    Future<void> atualizarResumo() async {
      final arquivo = arquivoResumo;

      if (arquivo == null) {
        return;
      }

      final resumo = <String, dynamic>{
        'versao': 3,
        'identificador': identificador,
        'inicio_utc': agora.toIso8601String(),
        'atualizacao_utc':
            DateTime.now().toUtc().toIso8601String(),
        'status': status,
        'total_registros': totalRegistros,
        'registros_invalidos': registrosInvalidos,
        'linhas_lidas': linhasLidas,
        'codigo_http': codigoHttp,
        'erro_tipo': erroTipo,
        'grupos': grupos,
        'atributos_encontrados': atributosEncontrados,
        'arquivo_registros': 'registros.jsonl',
        'classificacao_aplicada': false,
        'sqlite_utilizado': false,
        'observacao':
            'Auditoria bruta. Nenhuma classificação foi aplicada.',
        'seguranca':
            'Credenciais conhecidas são mascaradas nos campos tratados. '
                'A sanitizacao nao garante detectar todos os formatos '
                'possiveis de credenciais.',
      };

      await arquivo.writeAsString(
        const JsonEncoder.withIndent('  ').convert(resumo),
        encoding: utf8,
        flush: true,
      );
    }

    try {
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
      await atualizarResumo();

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

        codigoHttp = resposta.statusCode;

        if (resposta.statusCode < 200 ||
            resposta.statusCode >= 300) {
          await resposta.stream
              .timeout(tempoLimite)
              .drain<void>();

          throw HttpException(
            'Resposta HTTP ${resposta.statusCode}.',
          );
        }

        final contentType =
            resposta.headers['content-type']?.toLowerCase() ?? '';

        if (contentType.contains('text/html') ||
            contentType.contains('application/xhtml')) {
          await resposta.stream
              .timeout(tempoLimite)
              .drain<void>();

          throw const FormatException(
            'O servidor respondeu HTML em vez de uma playlist.',
          );
        }

        final charset = RegExp(
          r'charset\s*=\s*["\x27]?([^;"\s]+)',
          caseSensitive: false,
        ).firstMatch(contentType)?.group(1)?.toLowerCase();

        final StreamTransformer<List<int>, String> decoder =
            charset == 'iso-8859-1' ||
                    charset == 'latin1' ||
                    charset == 'latin-1'
                ? latin1.decoder
                : const Utf8Decoder(allowMalformed: true);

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

          final separador = _localizarSeparadorNome(extinf);

          if (separador < 0) {
            registrosInvalidos++;
            continue;
          }

          final cabecalho = extinf.substring(0, separador);
          final nome = extinf.substring(separador + 1).trim();

          if (nome.isEmpty) {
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
            'extinf_original_sanitizada':
                _sanitizarExtinf(extinf),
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

        status = totalRegistros == 0
            ? 'concluida_sem_registros'
            : 'concluida';
      } catch (erro) {
        status = 'interrompida';
        erroTipo = erro.runtimeType.toString();
      }
    } finally {
      final gravadorFinal = gravador;

      if (gravadorFinal != null) {
        try {
          await gravadorFinal.flush();
          await gravadorFinal.close();
        } catch (erro) {
          status = 'interrompida';
          erroTipo ??= erro.runtimeType.toString();

          try {
            await gravadorFinal.close();
          } catch (_) {}
        }
      }

      try {
        await atualizarResumo();
      } catch (erro) {
        status = 'interrompida';
        erroTipo ??= erro.runtimeType.toString();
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

  Map<String, String> _extrairAtributos(String cabecalho) {
    final atributos = <String, String>{};

    final regex = RegExp(
      r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
    );

    for (final match in regex.allMatches(cabecalho)) {
      final chave = match.group(1);

      if (chave == null) {
        continue;
      }

      final valorOriginal = match.group(2);

      if (valorOriginal == null) {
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

  String _sanitizarExtinf(String linha) {
    final regex = RegExp(
      r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
    );

    return linha.replaceAllMapped(regex, (match) {
      final chave = match.group(1);
      final valorOriginal = match.group(2);

      if (chave == null || valorOriginal == null) {
        return match.group(0) ?? '';
      }

      final aspas = valorOriginal.startsWith('"')
          ? '"'
          : valorOriginal.startsWith("'")
              ? "'"
              : '';

      var valor = valorOriginal;

      if (aspas.isNotEmpty &&
          valor.length >= 2 &&
          valor.endsWith(aspas)) {
        valor = valor.substring(1, valor.length - 1);
      }

      if (_atributoSensivel(chave)) {
        return '$chave=$aspas[REMOVIDO]$aspas';
      }

      if (valor.startsWith('http://') ||
          valor.startsWith('https://')) {
        final urlSegura = _mascararUrl(valor);
        return '$chave=$aspas$urlSegura$aspas';
      }

      return match.group(0) ?? '';
    });
  }

  bool _atributoSensivel(String chave) {
    final normalizada = chave
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');

    const nomesSensiveis = {
      'password',
      'passwd',
      'pass',
      'pwd',
      'token',
      'accesstoken',
      'refreshtoken',
      'authorization',
      'auth',
      'secret',
      'apikey',
      'username',
      'user',
      'login',
    };

    if (nomesSensiveis.contains(normalizada)) {
      return true;
    }

    return normalizada.contains('password') ||
        normalizada.contains('passwd') ||
        normalizada.contains('token') ||
        normalizada.contains('secret') ||
        normalizada.contains('apikey');
  }

  String _mascararUrl(String valor) {
    final uri = Uri.tryParse(valor);

    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !_esquemasPermitidos.contains(uri.scheme.toLowerCase())) {
      return '[URL NAO VALIDADA]';
    }

    final parametros = <String, dynamic>{};

    for (final entrada in uri.queryParametersAll.entries) {
      parametros[entrada.key] = _atributoSensivel(entrada.key)
          ? List<String>.filled(
              entrada.value.length,
              '[REMOVIDO]',
            )
          : entrada.value;
    }

    final partes = uri.pathSegments.toList();

    if (partes.length >= 4 &&
        const {'live', 'movie', 'series'}.contains(
          partes.first.toLowerCase(),
        )) {
      partes[1] = '[REMOVIDO]';
      partes[2] = '[REMOVIDO]';
    }

    final urlSegura = uri.replace(
      userInfo: '',
      pathSegments: partes,
      queryParameters: parametros.isEmpty ? null : parametros,
      fragment: '',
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
