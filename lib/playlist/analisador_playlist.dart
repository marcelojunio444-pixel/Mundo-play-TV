
enum TipoConteudo {
  canal,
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
    this.temporada,
    this.episodio,
  });
}

class ResultadoAnalisePlaylist {
  final List<ItemPlaylist> canais;
  final List<ItemPlaylist> filmes;
  final List<ItemPlaylist> series;
  final List<ItemPlaylist> naoClassificados;
  final int totalLinhas;
  final int linhasInvalidas;

  const ResultadoAnalisePlaylist({
    required this.canais,
    required this.filmes,
    required this.series,
    required this.naoClassificados,
    required this.totalLinhas,
    required this.linhasInvalidas,
  });

  int get total =>
      canais.length +
      filmes.length +
      series.length +
      naoClassificados.length;
}

class AnalisadorPlaylist {
  static final RegExp _atributoRegex = RegExp(
    r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
  );

  static final RegExp _episodioRegex = RegExp(
    r'''(?:S(\d{1,2})\s*E(\d{1,3})|(\d{1,2})x(\d{1,3})|temporada\s*(\d{1,2}).*?epis[oó]dio\s*(\d{1,3}))''',
    caseSensitive: false,
  );

  static const Set<String> _gruposFilmes = {
    'filme',
    'filmes',
    'movie',
    'movies',
    'vod',
    'cinema',
    'lancamentos',
    'lançamentos',
  };

  static const Set<String> _gruposSeries = {
    'serie',
    'series',
    'série',
    'séries',
    'tv shows',
    'shows',
    'temporadas',
    'episodios',
    'episódios',
  };

  static const Set<String> _gruposCanais = {
    'tv',
    'tv ao vivo',
    'canais',
    'channels',
    'live',
    'live tv',
    'televisao',
    'televisão',
    'radio',
    'rádio',
  };

  ResultadoAnalisePlaylist analisar(String conteudo) {
    final linhas = conteudo
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\r?\n'));

    final canais = <ItemPlaylist>[];
    final filmes = <ItemPlaylist>[];
    final series = <ItemPlaylist>[];
    final naoClassificados = <ItemPlaylist>[];

    String? linhaExtinf;
    int invalidas = 0;
    int validas = 0;

    for (final linhaOriginal in linhas) {
      final linha = linhaOriginal.trim();

      if (linha.isEmpty) continue;

      if (linha.startsWith('#EXTINF:')) {
        linhaExtinf = linha;
        continue;
      }

      if (linha.startsWith('#')) {
        continue;
      }

      if (linhaExtinf == null) {
        continue;
      }

      if (!_urlPareceValida(linha)) {
        invalidas++;
        linhaExtinf = null;
        continue;
      }

      final item = _criarItem(linhaExtinf, linha);

      if (item == null) {
        invalidas++;
        linhaExtinf = null;
        continue;
      }

      validas++;

      switch (item.tipo) {
        case TipoConteudo.canal:
          canais.add(item);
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

      linhaExtinf = null;
    }

    return ResultadoAnalisePlaylist(
      canais: List.unmodifiable(canais),
      filmes: List.unmodifiable(filmes),
      series: List.unmodifiable(series),
      naoClassificados: List.unmodifiable(naoClassificados),
      totalLinhas: validas,
      linhasInvalidas: invalidas,
    );
  }

  ItemPlaylist? _criarItem(String extinf, String url) {
    final separador = extinf.indexOf(',');

    if (separador < 0 || separador == extinf.length - 1) {
      return null;
    }

    final cabecalho = extinf.substring(0, separador);
    final nome = extinf.substring(separador + 1).trim();

    if (nome.isEmpty) return null;

    final atributos = <String, String>{};

    for (final correspondencia in _atributoRegex.allMatches(cabecalho)) {
      final chave = correspondencia.group(1)!.toLowerCase();
      var valor = correspondencia.group(2)!.trim();

      if ((valor.startsWith('"') && valor.endsWith('"')) ||
          (valor.startsWith("'") && valor.endsWith("'"))) {
        valor = valor.substring(1, valor.length - 1);
      }

      atributos[chave] = valor;
    }

    final grupo = atributos['group-title'] ?? '';
    final tvgId = atributos['tvg-id'] ?? '';
    final tvgName = atributos['tvg-name'] ?? '';

    final classificacao = _classificar(
      nome: nome,
      grupo: grupo,
      tvgId: tvgId,
      tvgName: tvgName,
      atributos: atributos,
      url: url,
    );

    return ItemPlaylist(
      nome: nome,
      url: url,
      grupo: grupo,
      tvgId: tvgId,
      tvgName: tvgName,
      atributos: Map.unmodifiable(atributos),
      tipo: classificacao.tipo,
      confianca: classificacao.confianca,
      evidencias: List.unmodifiable(classificacao.evidencias),
      temporada: classificacao.temporada,
      episodio: classificacao.episodio,
    );
  }

  _Classificacao _classificar({
    required String nome,
    required String grupo,
    required String tvgId,
    required String tvgName,
    required Map<String, String> atributos,
    required String url,
  }) {
    int pontosCanal = 0;
    int pontosFilme = 0;
    int pontosSerie = 0;

    final evidencias = <String>[];

    final grupoNormalizado = _normalizar(grupo);
    final nomeNormalizado = _normalizar(nome);
    final tvgIdNormalizado = _normalizar(tvgId);
    final tvgNameNormalizado = _normalizar(tvgName);
    final urlNormalizada = _normalizar(url);

    // 1. Categoria declarada pelo grupo do provedor.

    if (_gruposCanais.contains(grupoNormalizado)) {
      pontosCanal += 7;
      evidencias.add('Grupo declarado como canal.');
    }

    if (_gruposFilmes.contains(grupoNormalizado)) {
      pontosFilme += 7;
      evidencias.add('Grupo declarado como filme.');
    }

    if (_gruposSeries.contains(grupoNormalizado)) {
      pontosSerie += 7;
      evidencias.add('Grupo declarado como série.');
    }

    // 2. Padrões explícitos de temporada e episódio.

    final episodioMatch = _episodioRegex.firstMatch(nome);

    int? temporada;
    int? episodio;

    if (episodioMatch != null) {
      temporada = int.tryParse(
        episodioMatch.group(1) ??
            episodioMatch.group(3) ??
            episodioMatch.group(5) ??
            '',
      );

      episodio = int.tryParse(
        episodioMatch.group(2) ??
            episodioMatch.group(4) ??
            episodioMatch.group(6) ??
            '',
      );

      if (temporada != null && episodio != null) {
        pontosSerie += 8;
        evidencias.add('Nome contém temporada e episódio.');
      }
    }

    // 3. Categorias explícitas em outros metadados.

    final categoria = _normalizar(
      atributos['category'] ??
          atributos['content-type'] ??
          atributos['type'] ??
          '',
    );

    if (categoria.contains('movie') ||
        categoria.contains('filme') ||
        categoria.contains('vod')) {
      pontosFilme += 5;
      evidencias.add('Metadado indica conteúdo de filme.');
    }

    if (categoria.contains('series') ||
        categoria.contains('serie') ||
        categoria.contains('show')) {
      pontosSerie += 5;
      evidencias.add('Metadado indica conteúdo de série.');
    }

    if (categoria.contains('live') ||
        categoria.contains('channel')) {
      pontosCanal += 5;
      evidencias.add('Metadado indica canal ao vivo.');
    }

    // 4. Indícios no endereço.

    if (_contemTermo(urlNormalizada, [
      'movie',
      'movies',
      'filmes',
      'vod',
    ])) {
      pontosFilme += 2;
      evidencias.add('Endereço apresenta padrão de VOD.');
    }

    if (_contemTermo(urlNormalizada, [
      'series',
      'serie',
      'episodio',
      'episode',
    ])) {
      pontosSerie += 2;
      evidencias.add('Endereço apresenta padrão de série.');
    }

    if (_contemTermo(urlNormalizada, [
      'live',
      'channel',
      'canal',
    ])) {
      pontosCanal += 2;
      evidencias.add('Endereço apresenta padrão de canal.');
    }

    // 5. Extensões de vídeo: indício fraco, nunca decisivo.

    final caminho = Uri.tryParse(url)?.path.toLowerCase() ?? '';

    if (RegExp(r'\.(mp4|mkv|avi|mov|m4v)$').hasMatch(caminho)) {
      evidencias.add('Extensão de arquivo de vídeo identificada.');
    }

    if (RegExp(r'\.(ts|m3u8)$').hasMatch(caminho)) {
      evidencias.add('Extensão comum em transmissões identificada.');
    }

    // 6. Nome e identificadores de canal.

    if (_contemTermo(nomeNormalizado, [
      'canal',
      'tv',
      'hd',
      'fhd',
      'uhd',
      '4k',
      'ao vivo',
    ])) {
      pontosCanal += 1;
      evidencias.add('Nome contém indício de canal.');
    }

    if (tvgId.isNotEmpty || tvgName.isNotEmpty) {
      pontosCanal += 1;
      evidencias.add('Identificador de programação presente.');
    }

    // 7. Nome de filme é um indício fraco.
    // Não basta conter um ano para classificar como filme.

    if (RegExp(r'\b(19|20)\d{2}\b').hasMatch(nome)) {
      pontosFilme += 1;
      evidencias.add('Nome contém possível ano de lançamento.');
    }

    // Nomes e identificadores de TV não são provas absolutas.

    if (tvgIdNormalizado.isNotEmpty &&
        tvgNameNormalizado.isNotEmpty &&
        tvgIdNormalizado == tvgNameNormalizado) {
      pontosCanal += 1;
      evidencias.add('Identificadores de TV são compatíveis.');
    }

    // 8. Escolha conservadora: exige pontuação mínima
    // e diferença suficiente para a segunda hipótese.

    final pontuacoes = <TipoConteudo, int>{
      TipoConteudo.canal: pontosCanal,
      TipoConteudo.filme: pontosFilme,
      TipoConteudo.serie: pontosSerie,
    };

    final ordenadas = pontuacoes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final maior = ordenadas[0];
    final segunda = ordenadas[1];

    if (maior.value < 5 || maior.value - segunda.value < 3) {
      evidencias.add(
        'Evidências insuficientes ou conflitantes. Classificação pendente.',
      );

      return _Classificacao(
        tipo: TipoConteudo.naoClassificado,
        confianca: 0,
        evidencias: evidencias,
      );
    }

    final confianca = (maior.value / (maior.value + segunda.value + 1))
        .clamp(0.0, 1.0)
        .toDouble();

    return _Classificacao(
      tipo: maior.key,
      confianca: confianca,
      evidencias: evidencias,
      temporada: maior.key == TipoConteudo.serie ? temporada : null,
      episodio: maior.key == TipoConteudo.serie ? episodio : null,
    );
  }

  bool _urlPareceValida(String valor) {
    final uri = Uri.tryParse(valor);

    if (uri == null) return false;

    return (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String _normalizar(String valor) {
    return valor
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  bool _contemTermo(String texto, List<String> termos) {
    for (final termo in termos) {
      final regex = RegExp(
        r'(^|[^a-z0-9])' +
            RegExp.escape(termo) +
            r'([^a-z0-9]|$)',
        caseSensitive: false,
      );

      if (regex.hasMatch(texto)) return true;
    }

    return false;
  }
}

class _Classificacao {
  final TipoConteudo tipo;
  final double confianca;
  final List<String> evidencias;
  final int? temporada;
  final int? episodio;

  const _Classificacao({
    required this.tipo,
    required this.confianca,
    required this.evidencias,
    this.temporada,
    this.episodio,
  });
}
