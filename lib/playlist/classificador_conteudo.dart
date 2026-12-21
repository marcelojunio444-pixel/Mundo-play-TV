
enum CategoriaClassificada {
  canal,
  radio,
  filme,
  serie,
  naoClassificado,
}

class ResultadoClassificacao {
  final CategoriaClassificada categoria;
  final double confianca;
  final List<String> evidencias;
  final List<String> alertas;
  final int? temporada;
  final int? episodio;

  const ResultadoClassificacao({
    required this.categoria,
    required this.confianca,
    required this.evidencias,
    required this.alertas,
    this.temporada,
    this.episodio,
  });
}

class ClassificadorConteudo {
  static const double confiancaMinima = 0.65;
  static const int pontuacaoMinima = 5;
  static const int diferencaMinima = 3;

  static const Map<CategoriaClassificada, List<String>>
      gruposConhecidos = {
    CategoriaClassificada.canal: [
      'tv',
      'tv ao vivo',
      'canais',
      'canal',
      'channels',
      'channel',
      'live',
      'live tv',
      'live channels',
      'televisao',
      'television',
      'iptv',
      'web tv',
      'canais abertos',
      'canais fechados',
      'canais brasileiros',
      'canais internacionais',
      'canais esportivos',
      'canais de noticias',
      'noticias ao vivo',
      'canais de esportes',
      'canais esportivos ao vivo',
      'sports channels',
      'news channels',
      'televisao ao vivo',
      'tv aberta',
      'tv fechada',
      'channels',
      'adult channels',
      'canales',
      'canal de television',
      'cadena de television',
      '频道',
      '電視頻道',
      '电视台',
      'телеканалы',
      'телеканал',
    ],
    CategoriaClassificada.radio: [
      'radio',
      'radios',
      'web radio',
      'web radios',
      'radio ao vivo',
      'estacoes de radio',
      'estacao de radio',
      'radios brasileiras',
      'radios internacionais',
      'radio fm',
      'radio am',
      'estacoes',
      'web radio ao vivo',
    ],
    CategoriaClassificada.filme: [
      'filme',
      'filmes',
      'movie',
      'movies',
      'film',
      'films',
      'vod',
      'video on demand',
      'cinema',
      'lancamentos',
      'new movies',
      'recent movies',
      'filmes recentes',
      'filmes novos',
      'filmes dublados',
      'filmes legendados',
      'filmes nacionais',
      'filmes internacionais',
      'filmes 4k',
      'filmes hd',
      'filmes completos',
      'longas',
      'longa metragem',
      'longas metragens',
      'movie on demand',
      'filmes sob demanda',
    ],
    CategoriaClassificada.serie: [
      'serie',
      'series',
      'tv shows',
      'shows',
      'temporadas',
      'episodios',
      'seasons',
      'episodes',
      'series tv',
      'series completas',
      'series novas',
      'series dubladas',
      'series legendadas',
      'series hd',
      'series 4k',
      'doramas',
      'dramas asiaticos',
      'novelas',
      'animes',
      'anime series',
      'desenhos',
      'cartoons',
      'series asiaticas',
    ],
  };

  static const Map<String, CategoriaClassificada>
      _categoriasDeclaradas = {
    'movie': CategoriaClassificada.filme,
    'movies': CategoriaClassificada.filme,
    'film': CategoriaClassificada.filme,
    'films': CategoriaClassificada.filme,
    'filme': CategoriaClassificada.filme,
    'filmes': CategoriaClassificada.filme,
    'vod': CategoriaClassificada.filme,
    'video on demand': CategoriaClassificada.filme,
    'pelicula': CategoriaClassificada.filme,
    'peliculas': CategoriaClassificada.filme,
    'movie on demand': CategoriaClassificada.filme,
    'series': CategoriaClassificada.serie,
    'serie': CategoriaClassificada.serie,
    'show': CategoriaClassificada.serie,
    'shows': CategoriaClassificada.serie,
    'tv show': CategoriaClassificada.serie,
    'tv shows': CategoriaClassificada.serie,
    'tv series': CategoriaClassificada.serie,
    'season': CategoriaClassificada.serie,
    'seasons': CategoriaClassificada.serie,
    'episode': CategoriaClassificada.serie,
    'episodes': CategoriaClassificada.serie,
    'live': CategoriaClassificada.canal,
    'live tv': CategoriaClassificada.canal,
    'linear': CategoriaClassificada.canal,
    'linear tv': CategoriaClassificada.canal,
    'television': CategoriaClassificada.canal,
    'televisao': CategoriaClassificada.canal,
    'television en vivo': CategoriaClassificada.canal,
    'en vivo': CategoriaClassificada.canal,
    'channel': CategoriaClassificada.canal,
    'channels': CategoriaClassificada.canal,
    'tv': CategoriaClassificada.canal,
    'canal': CategoriaClassificada.canal,
    'canais': CategoriaClassificada.canal,
    'radio': CategoriaClassificada.radio,
    'radios': CategoriaClassificada.radio,
    'web radio': CategoriaClassificada.radio,
    'web radios': CategoriaClassificada.radio,
    'radio station': CategoriaClassificada.radio,
    'audio channel': CategoriaClassificada.radio,
  };

  static const List<String> _chavesCategoria = [
    'content type',
    'content category',
    'category',
    'type',
    'stream type',
    'stream category',
    'media type',
    'tipo de conteudo',
    'tipo',
    'tvg-type',
    'content-type',
    'content_type',
    'stream-type',
    'stream_type',
  ];

  static const List<String> _chavesUrl = [
    'type',
    'category',
    'content type',
    'content_type',
    'stream type',
    'stream_type',
    'media type',
    'media_type',
  ];

  static const List<String> _caminhosFilme = [
    'movie',
    'movies',
    'film',
    'films',
    'vod',
  ];

  static const List<String> _caminhosSerie = [
    'series',
    'serie',
    'shows',
    'show',
    'episode',
    'episodes',
  ];

  static const List<String> _caminhosCanal = [
    'live',
    'channel',
    'channels',
  ];

  static const List<String> _caminhosRadio = [
    'radio',
    'radios',
  ];

  static final List<RegExp> _padroesEpisodio = [
    RegExp(
      r'\bS(\d{1,2})\s*[._ -]*EP?\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\bT(\d{1,2})\s*[._ -]*EP?\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(\d{1,2})\s*[xX]\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:temporada|season|temp)\s*(\d{1,2})'
      r'\s*(?:episodio|episode|ep)\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(\d{1,2})[ªa]?\s*temporada'
      r'\s*(?:episodio|ep)\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:temporada|season|temp)\s*(\d{1,2})'
      r'\s*[-_. ]+\s*(?:ep|episodio|episode)\s*(\d{1,3})\b',
      caseSensitive: false,
    ),
  ];

  // Expressões reutilizadas em todos os registros.
  static final RegExp _separadoresGrupo =
      RegExp(r'[/|>,;]+');

  static final RegExp _extensaoVideo =
      RegExp(r'\.(mp4|mkv|avi|mov|m4v)$');

  static final RegExp _extensaoTransmissao =
      RegExp(r'\.(ts|m3u8)$');

  static final RegExp _extensaoAudio =
      RegExp(r'\.(mp3|aac|ogg|opus|flac|wav)$');

  static final RegExp _anoLancamento =
      RegExp(r'\b(19|20)\d{2}\b');

  static final RegExp _acentosECarateres =
      RegExp(r'[_-]+');

  static final RegExp _espacos =
      RegExp(r'\s+');

  ResultadoClassificacao classificar({
    required String nome,
    required String url,
    String grupo = '',
    String tvgId = '',
    String tvgName = '',
    Map<String, String> atributos = const {},
  }) {
    final evidencias = <String>[];
    final alertas = <String>[];

    final pontos = <CategoriaClassificada, int>{
      CategoriaClassificada.canal: 0,
      CategoriaClassificada.radio: 0,
      CategoriaClassificada.filme: 0,
      CategoriaClassificada.serie: 0,
    };

    void adicionarEvidencia(String evidencia) {
      if (!evidencias.contains(evidencia)) {
        evidencias.add(evidencia);
      }
    }

    void adicionarPontos(
      CategoriaClassificada categoria,
      int valor,
      String evidencia,
    ) {
      pontos[categoria] = pontos[categoria]! + valor;
      adicionarEvidencia(evidencia);
    }

    final nomeNormalizado = normalizar(nome);
    final grupoNormalizado = normalizar(grupo);

    // A URL é interpretada uma única vez.
    final uri = Uri.tryParse(url.trim());

    const esquemasCatalogaveis = {
      'http', 'https', 'rtsp', 'rtmp', 'rtp', 'udp', 'mms', 'mmsh',
    };
    final urlValida = uri != null &&
        esquemasCatalogaveis.contains(uri.scheme.toLowerCase()) &&
        uri.hasAuthority &&
        uri.host.isNotEmpty;

    if (nomeNormalizado.isEmpty) {
      alertas.add('Nome do conteúdo ausente.');
    }

    if (url.trim().isEmpty || !urlValida) {
      alertas.add(
        'Endereço não utiliza um protocolo de mídia reconhecido.',
      );
    }

    if (alertas.isNotEmpty) {
      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: List.unmodifiable(evidencias),
        alertas: List.unmodifiable(alertas),
      );
    }

    // Uma declaração explícita de tipo do próprio provedor tem precedência
    // sobre o nome do grupo. "group-title" organiza o catálogo, mas não
    // substitui o tipo de mídia declarado em tvg-type/content_type/etc.
    final atributosDeclarados = <String, String>{
      for (final entrada in atributos.entries)
        normalizar(entrada.key): normalizar(entrada.value),
    };
    final tiposDeclarados = <CategoriaClassificada>{};
    for (final chave in _chavesCategoria) {
      final valor = atributosDeclarados[normalizar(chave)];
      if (valor == null || valor.isEmpty) continue;
      final categoria = _categoriaDeclarada(valor);
      if (categoria != null) tiposDeclarados.add(categoria);
    }
    if (tiposDeclarados.length == 1) {
      final categoria = tiposDeclarados.single;
      return ResultadoClassificacao(
        categoria: categoria,
        confianca: 1,
        evidencias: const [
          'Tipo de mídia declarado explicitamente pelo provedor.',
        ],
        alertas: const [],
      );
    }
    if (tiposDeclarados.length > 1) {
      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: const [
          'O provedor declarou tipos de mídia incompatíveis no mesmo registro.',
        ],
        alertas: const [
          'Metadados explícitos de tipo entram em conflito.',
          'Conteúdo preservado em Não classificados para evitar classificação arbitrária.',
        ],
      );
    }

    // 1. Analisa os grupos informados pelo provedor.
    final partesGrupo = grupoNormalizado
        .split(_separadoresGrupo)
        .map((parte) => parte.trim())
        .where((parte) => parte.isNotEmpty)
        .toList();

    // Grupos "24H ..." representam canais/transmissões contínuas.
    // Não podemos deixar palavras como "anime" ou "doramas" sobrescrever
    // essa indicação e deslocar o registro para o catálogo de séries.
    final possuiIndicacao24Horas = RegExp(
      r'\b24\s*(?:h|horas?)\b',
    ).hasMatch(grupoNormalizado) ||
        RegExp(r'\b24\s*(?:h|horas?)\b').hasMatch(nomeNormalizado);
    final segmentosUrl = uri!.pathSegments.map(normalizar).toList();
    final caminhoIndicaSerie =
        segmentosUrl.any(_caminhosSerie.contains);
    final nomeIndicaEpisodio =
        _padroesEpisodio.any((padrao) => padrao.hasMatch(nomeNormalizado));
    final grupoIndicaRadio = gruposConhecidos[
      CategoriaClassificada.radio
    ]!.any(
      (conhecido) => partesGrupo.any(
        (parte) => _grupoCorresponde(parte, conhecido),
      ),
    );
    // Grupos 24H de conteúdo temático (ex.: 24H DORAMAS / 24H ANIMES)
    // são canais lineares, não catálogos de séries. Só preservamos série
    // quando há evidência estrutural de episódio ou caminho /series/.
    final grupoOuNome24Horas = possuiIndicacao24Horas &&
        !caminhoIndicaSerie &&
        !nomeIndicaEpisodio &&
        !grupoIndicaRadio;

    if (grupoOuNome24Horas) {
      adicionarPontos(
        CategoriaClassificada.canal,
        9,
        'Identificação de transmissão contínua 24 horas.',
      );
    }

    for (final entrada in gruposConhecidos.entries) {
      if (grupoOuNome24Horas &&
          entrada.key == CategoriaClassificada.serie) {
        continue;
      }

      final corresponde = entrada.value.any((conhecido) {
        return partesGrupo.any(
          (parte) => _grupoCorresponde(parte, conhecido),
        );
      });

      if (corresponde) {
        adicionarPontos(
          entrada.key,
          6,
          'Categoria identificada pelo grupo do provedor.',
        );
      }
    }

    // 2. Normaliza os atributos para as evidências auxiliares.
    final atributosNormalizados = atributosDeclarados;

    // 3. Identifica temporada e episódio.
    int? temporada;
    int? episodio;

    for (final padrao in _padroesEpisodio) {
      final resultado = padrao.firstMatch(nomeNormalizado);

      if (resultado == null) {
        continue;
      }

      final temporadaEncontrada =
          int.tryParse(resultado.group(1) ?? '');

      final episodioEncontrado =
          int.tryParse(resultado.group(2) ?? '');

      if (temporadaEncontrada == null ||
          episodioEncontrado == null ||
          temporadaEncontrada < 1 ||
          episodioEncontrado < 1) {
        continue;
      }

      temporada = temporadaEncontrada;
      episodio = episodioEncontrado;

      adicionarPontos(
        CategoriaClassificada.serie,
        9,
        'Nome contém identificação de temporada e episódio.',
      );

      break;
    }

    // 4. Analisa os caminhos da URL.
    // Alguns provedores identificam canais no subdomínio "live",
    // sem usar /live/ no caminho (ex.: live.exemplo.com/stream.m3u8).
    // O host é uma evidência estrutural; a extensão .m3u8 sozinha não é.
    final hostIndicaCanal = uri.host
        .split('.')
        .map(normalizar)
        .any((parte) => parte == 'live' || parte == 'livetv');
    if (hostIndicaCanal) {
      adicionarPontos(
        CategoriaClassificada.canal,
        7,
        'Subdomínio do provedor identifica serviço de transmissão ao vivo.',
      );
    }

    final segmentos = uri.pathSegments
        .map(normalizar)
        .where((segmento) => segmento.isNotEmpty)
        .toList();

    if (segmentos.any(_caminhosFilme.contains)) {
      adicionarPontos(
        CategoriaClassificada.filme,
        7,
        'Caminho da URL indica conteúdo de filme.',
      );
    }

    if (segmentos.any(_caminhosSerie.contains)) {
      adicionarPontos(
        CategoriaClassificada.serie,
        7,
        'Caminho da URL indica conteúdo de série.',
      );
    }

    if (segmentos.any(_caminhosCanal.contains)) {
      adicionarPontos(
        CategoriaClassificada.canal,
        7,
        'Caminho da URL indica transmissão de canal.',
      );
    }

    if (segmentos.any(_caminhosRadio.contains)) {
      adicionarPontos(
        CategoriaClassificada.radio,
        7,
        'Caminho da URL indica transmissão de rádio.',
      );
    }

    // 5. Analisa parâmetros da URL.
    final parametros = uri.queryParameters;

    for (final chave in _chavesUrl) {
      String? valor;

      for (final entrada in parametros.entries) {
        if (normalizar(entrada.key) == normalizar(chave)) {
          valor = normalizar(entrada.value);
          break;
        }
      }

      if (valor == null || valor.isEmpty) {
        continue;
      }

      final categoria = _categoriaDeclarada(valor);

      if (categoria != null) {
        adicionarPontos(
          categoria,
          5,
          'Parâmetro da URL indica a categoria do conteúdo.',
        );
        break;
      }
    }

    // 6. Metadados de programação usados em playlists M3U.
    // Uma declaração explícita de rádio prevalece sobre os campos
    // EPG genéricos, que também podem aparecer em listas de áudio.
    final identificadorRadio =
        RegExp(r'\b(radio|radios|web radio)\b')
            .hasMatch(nomeNormalizado);
    final possuiSinalRadio = identificadorRadio ||
        grupoIndicaRadio ||
        pontos[CategoriaClassificada.radio]! > 0;

    // Metadados EPG também aparecem em entradas VOD de alguns provedores.
    // Se grupo, caminho ou metadado já apontou filme/série, não somamos
    // pontos de canal por tvg-id/tvg-name/logo: isso criava empate artificial
    // e empurrava filmes e séries válidos para "Não classificados".
    final possuiEvidenciaVOD =
        pontos[CategoriaClassificada.filme]! > 0 ||
        pontos[CategoriaClassificada.serie]! > 0;

    // Um campo isolado não define canal. A combinação de identificador
    // e nome EPG é forte quando não existe evidência explícita de rádio ou VOD.
    if (!possuiSinalRadio &&
        !possuiEvidenciaVOD &&
        tvgId.trim().isNotEmpty) {
      adicionarPontos(
        CategoriaClassificada.canal,
        3,
        'Identificador tvg-id presente.',
      );
    }

    if (!possuiSinalRadio && !possuiEvidenciaVOD && tvgName.trim().isNotEmpty) {
      adicionarPontos(
        CategoriaClassificada.canal,
        2,
        'Identificador tvg-name presente.',
      );
    }

    final logo = atributosNormalizados['tvg logo'] ??
        atributosNormalizados['logo'] ??
        '';
    if (!possuiSinalRadio && !possuiEvidenciaVOD && logo.isNotEmpty) {
      adicionarPontos(
        CategoriaClassificada.canal,
        1,
        'Logotipo associado ao registro M3U.',
      );
    }

    final numeroCanal = atributosNormalizados['tvg chno'] ??
        atributosNormalizados['channel number'] ??
        atributosNormalizados['channel_number'] ??
        '';
    if (!possuiSinalRadio && !possuiEvidenciaVOD && numeroCanal.isNotEmpty) {
      adicionarPontos(
        CategoriaClassificada.canal,
        3,
        'Número de canal declarado nos metadados.',
      );
    }

    if (identificadorRadio) {
      adicionarPontos(
        CategoriaClassificada.radio,
        6,
        'Nome identifica explicitamente uma estação de rádio.',
      );
    }

    // 7. Extensões indicam formato, não categoria.
    final caminho = uri.path.toLowerCase();

    if (_extensaoVideo.hasMatch(caminho)) {
      adicionarEvidencia(
        'URL termina com extensão de arquivo de vídeo.',
      );
    }

    if (_extensaoTransmissao.hasMatch(caminho)) {
      adicionarEvidencia(
        'URL utiliza formato comum em transmissões de mídia.',
      );
    }

    if (_extensaoAudio.hasMatch(caminho)) {
      adicionarEvidencia(
        'URL utiliza formato comum de áudio.',
      );
    }

    // 8. Ano isolado não comprova que seja um filme.
    if (_anoLancamento.hasMatch(nomeNormalizado)) {
      adicionarEvidencia(
        'Nome contém possível ano de lançamento.',
      );
    }

    // 9. Analisa o resultado sem ordenar uma lista.
    //
    // A ordem de avaliação mantém a prioridade original:
    // canal, rádio, filme e série.
    final categorias = [
      CategoriaClassificada.canal,
      CategoriaClassificada.radio,
      CategoriaClassificada.filme,
      CategoriaClassificada.serie,
    ];

    var primeiraCategoria = categorias.first;
    var primeiraPontuacao = -1;

    var segundaPontuacao = 0;

    for (final categoria in categorias) {
      final pontuacao = pontos[categoria]!;

      if (pontuacao > primeiraPontuacao) {
        segundaPontuacao = primeiraPontuacao < 0
            ? 0
            : primeiraPontuacao;

        primeiraPontuacao = pontuacao;
        primeiraCategoria = categoria;
      } else if (pontuacao > segundaPontuacao) {
        segundaPontuacao = pontuacao;
      }
    }

    if (primeiraPontuacao == 0) {
      alertas.add(
        'Não foram encontradas evidências suficientes.',
      );
    }

    if (segundaPontuacao > 0 &&
        primeiraPontuacao - segundaPontuacao < diferencaMinima) {
      alertas.add(
        'Existem evidências conflitantes entre categorias.',
      );
    }

    if (primeiraPontuacao < pontuacaoMinima) {
      alertas.add(
        'Pontuação abaixo do mínimo necessário.',
      );
    }

    if (alertas.isNotEmpty) {
      alertas.add(
        'Conteúdo encaminhado para Não classificados.',
      );

      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: List.unmodifiable(evidencias),
        alertas: List.unmodifiable(alertas),
        temporada: temporada,
        episodio: episodio,
      );
    }

    // 10. Calcula o indicador interno de confiança.
    final confianca = primeiraPontuacao /
        (primeiraPontuacao + segundaPontuacao + 1);

    if (confianca < confiancaMinima) {
      alertas.add(
        'Confiança abaixo do limite estabelecido.',
      );
      alertas.add(
        'Conteúdo encaminhado para Não classificados.',
      );

      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: confianca,
        evidencias: List.unmodifiable(evidencias),
        alertas: List.unmodifiable(alertas),
        temporada: temporada,
        episodio: episodio,
      );
    }

    return ResultadoClassificacao(
      categoria: primeiraCategoria,
      confianca: confianca,
      evidencias: List.unmodifiable(evidencias),
      alertas: List.unmodifiable(alertas),
      temporada: primeiraCategoria == CategoriaClassificada.serie
          ? temporada
          : null,
      episodio: primeiraCategoria == CategoriaClassificada.serie
          ? episodio
          : null,
    );
  }

  CategoriaClassificada? _categoriaDeclarada(String valor) {
    final normalizado = normalizar(valor);
    final exata = _categoriasDeclaradas[normalizado];
    if (exata != null) return exata;

    // Alguns servidores acrescentam o protocolo/formato ao tipo declarado,
    // por exemplo "Live TV - HLS" ou "Movie (VOD)". Só aceitamos quando
    // um alias completo aparece como expressão delimitada e sem conflito.
    final encontradas = <CategoriaClassificada>{};
    for (final entrada in _categoriasDeclaradas.entries) {
      if (_grupoCorresponde(normalizado, entrada.key)) {
        encontradas.add(entrada.value);
      }
    }
    return encontradas.length == 1 ? encontradas.single : null;
  }

  bool _grupoCorresponde(String grupo, String conhecido) {
    if (grupo == conhecido) {
      return true;
    }

    // "TV" isolado não deve corresponder a qualquer grupo
    // que contenha essas duas letras.
    if (conhecido == 'tv') {
      return false;
    }

    // Idiomas sem separação por espaços (ex.: 频道).
    if (RegExp(r'[^\x00-\x7F]').hasMatch(conhecido)) {
      return grupo.contains(conhecido);
    }

    return grupo.startsWith('$conhecido ') ||
        grupo.endsWith(' $conhecido') ||
        grupo.contains(' $conhecido ');
  }

  String normalizar(String valor) {
    return valor
        .toLowerCase()
        .trim()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('ã', 'a')
        .replaceAll('â', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('ë', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ì', 'i')
        .replaceAll('î', 'i')
        .replaceAll('ï', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ò', 'o')
        .replaceAll('õ', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('ö', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ù', 'u')
        .replaceAll('û', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ç', 'c')
        .replaceAll(_acentosECarateres, ' ')
        .replaceAll(_espacos, ' ');
  }
}
