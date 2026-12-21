
import 'classificador_conteudo.dart';

enum TipoConteudo {
  canal,
  radio,
  filme,
  serie,
  naoClassificado,
}

class ItemPlaylist {
  final String nome;
  final String url;
  final String grupo;
  final String tvgId;
  final String tvgName;
  final Map<String, String> atributos;
  final TipoConteudo tipo;
  final double confianca;
  final List<String> evidencias;
  final List<String> alertas;
  final int? temporada;
  final int? episodio;

  const ItemPlaylist({
    required this.nome,
    required this.url,
    required this.grupo,
    required this.tvgId,
    required this.tvgName,
    required this.atributos,
    required this.tipo,
    required this.confianca,
    required this.evidencias,
    required this.alertas,
    this.temporada,
    this.episodio,
  });
}

class ResultadoAnalisePlaylist {
  final List<ItemPlaylist> canais;
  final List<ItemPlaylist> radios;
  final List<ItemPlaylist> filmes;
  final List<ItemPlaylist> series;
  final List<ItemPlaylist> naoClassificados;
  final int totalLinhas;
  final int linhasInvalidas;

  const ResultadoAnalisePlaylist({
    required this.canais,
    required this.radios,
    required this.filmes,
    required this.series,
    required this.naoClassificados,
    required this.totalLinhas,
    required this.linhasInvalidas,
  });

  int get total =>
      canais.length +
      radios.length +
      filmes.length +
      series.length +
      naoClassificados.length;
}

class AnalisadorPlaylist {
  final ClassificadorConteudo classificador = ClassificadorConteudo();

  static final RegExp _atributoRegex = RegExp(
    r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
  );

  /// Analisa uma playlist completa.
  ///
  /// Mantido para compatibilidade com os outros componentes.
  ResultadoAnalisePlaylist analisar(String conteudo) {
    final conteudoSemBOM = conteudo.replaceFirst('\uFEFF', '');

    final linhas = conteudoSemBOM.split(
      RegExp(r'\r\n|\n|\r'),
    );

    final canais = <ItemPlaylist>[];
    final radios = <ItemPlaylist>[];
    final filmes = <ItemPlaylist>[];
    final series = <ItemPlaylist>[];
    final naoClassificados = <ItemPlaylist>[];

    String? linhaExtinf;

    int validas = 0;
    int invalidas = 0;

    for (final linhaOriginal in linhas) {
      final linha = linhaOriginal.trim();

      if (linha.isEmpty) {
        continue;
      }

      if (linha.startsWith('#EXTINF:')) {
        if (linhaExtinf != null) {
          invalidas++;
        }

        linhaExtinf = linha;
        continue;
      }

      if (linha.startsWith('#')) {
        continue;
      }

      if (linhaExtinf == null) {
        continue;
      }

      final extinfAtual = linhaExtinf;
      linhaExtinf = null;

      final item = analisarRegistro(extinfAtual, linha);

      if (item == null) {
        invalidas++;
        continue;
      }

      validas++;

      switch (item.tipo) {
        case TipoConteudo.canal:
          canais.add(item);
          break;

        case TipoConteudo.radio:
          radios.add(item);
          break;

        case TipoConteudo.filme:
          filmes.add(item);
          break;

        case TipoConteudo.serie:
          series.add(item);
          break;

        case TipoConteudo.naoClassificado:
          naoClassificados.add(item);
          break;
      }
    }

    if (linhaExtinf != null) {
      invalidas++;
    }

    return ResultadoAnalisePlaylist(
      canais: List.unmodifiable(canais),
      radios: List.unmodifiable(radios),
      filmes: List.unmodifiable(filmes),
      series: List.unmodifiable(series),
      naoClassificados: List.unmodifiable(naoClassificados),
      totalLinhas: validas,
      linhasInvalidas: invalidas,
    );
  }

  /// Analisa somente um registro M3U.
  ///
  /// Recebe a linha EXTINF e a linha contendo a URL.
  /// Retorna um único ItemPlaylist ou null quando inválido.
  ///
  /// Não cria listas de categorias nem ResultadoAnalisePlaylist.
  ItemPlaylist? analisarRegistro(
    String extinf,
    String url, {
    Map<String, String> diretivas = const {},
  }) {
    final cabecalho = extinf
        .replaceFirst('\uFEFF', '')
        .trim();

    final endereco = url
        .replaceFirst('\uFEFF', '')
        .trim();

    if (!cabecalho.startsWith('#EXTINF:')) {
      return null;
    }

    if (endereco.isEmpty || endereco.startsWith('#')) {
      return null;
    }

    return _criarItem(
      cabecalho,
      endereco,
      diretivas: diretivas,
    );
  }

  ItemPlaylist? _criarItem(
    String extinf,
    String url, {
    Map<String, String> diretivas = const {},
  }) {
    final endereco = _normalizarUrl(url);

    if (endereco == null) {
      return null;
    }

    final separador = _localizarSeparadorNome(extinf);

    if (separador < 0 || separador == extinf.length - 1) {
      return null;
    }

    final cabecalho = extinf.substring(0, separador);
    final nome = extinf.substring(separador + 1).trim();

    if (nome.isEmpty) {
      return null;
    }

    final atributos = <String, String>{};

    for (final correspondencia in _atributoRegex.allMatches(cabecalho)) {
      final chave = correspondencia.group(1)!.toLowerCase();

      var valor = correspondencia.group(2)!.trim();

      if (valor.length >= 2 &&
          ((valor.startsWith('"') && valor.endsWith('"')) ||
              (valor.startsWith("'") && valor.endsWith("'")))) {
        valor = valor.substring(1, valor.length - 1);
      }

      atributos[chave] = valor;
    }

    // Diretivas M3U associadas ao próximo endereço são preservadas
    // junto aos atributos do registro, sem substituir EXTINF.
    for (final entrada in diretivas.entries) {
      final chave = entrada.key.toLowerCase();
      final valor = entrada.value.trim();
      if (valor.isEmpty) continue;

      // #EXTGRP pode complementar um group-title vazio declarado no
      // EXTINF. putIfAbsent não substitui a chave quando ela existe vazia.
      if (chave == 'group-title' &&
          (atributos[chave]?.trim().isEmpty ?? true)) {
        atributos[chave] = valor;
      } else {
        atributos.putIfAbsent(chave, () => valor);
      }
    }

    final grupo = atributos['group-title'] ?? '';
    final tvgId = atributos['tvg-id'] ?? '';
    final tvgName = atributos['tvg-name'] ?? '';

    final resultado = classificador.classificar(
      nome: nome,
      url: endereco,
      grupo: grupo,
      tvgId: tvgId,
      tvgName: tvgName,
      atributos: atributos,
    );

    final tipo = _converterCategoria(resultado.categoria);

    return ItemPlaylist(
      nome: nome,
      url: endereco,
      grupo: grupo,
      tvgId: tvgId,
      tvgName: tvgName,
      atributos: Map.unmodifiable(atributos),
      tipo: tipo,
      confianca: resultado.confianca,
      evidencias: List.unmodifiable(resultado.evidencias),
      alertas: List.unmodifiable(resultado.alertas),
      temporada: resultado.temporada,
      episodio: resultado.episodio,
    );
  }

  String? _normalizarUrl(String valor) {
    final endereco = valor.trim();

    if (endereco.isEmpty) {
      return null;
    }

    if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(endereco)) {
      return null;
    }

    final enderecoCodificado = endereco.replaceAll(' ', '%20');

    final uri = Uri.tryParse(enderecoCodificado);

    if (uri == null) {
      return null;
    }

    final esquema = uri.scheme.toLowerCase();

    const esquemasCatalogaveis = {
      'http', 'https', 'rtsp', 'rtmp', 'rtp', 'udp', 'mms', 'mmsh',
    };

    if (!esquemasCatalogaveis.contains(esquema) ||
        !uri.hasAuthority ||
        uri.host.isEmpty) {
      return null;
    }

    return enderecoCodificado;
  }

  TipoConteudo _converterCategoria(CategoriaClassificada categoria) {
    switch (categoria) {
      case CategoriaClassificada.canal:
        return TipoConteudo.canal;

      case CategoriaClassificada.radio:
        return TipoConteudo.radio;

      case CategoriaClassificada.filme:
        return TipoConteudo.filme;

      case CategoriaClassificada.serie:
        return TipoConteudo.serie;

      case CategoriaClassificada.naoClassificado:
        return TipoConteudo.naoClassificado;
    }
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
}
