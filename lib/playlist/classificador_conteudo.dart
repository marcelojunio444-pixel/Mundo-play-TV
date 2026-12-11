
enum CategoriaClassificada {
  canal,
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

  static const Map<CategoriaClassificada, List<String>> gruposConhecidos = {
    CategoriaClassificada.canal: [
      'tv',
      'tv ao vivo',
      'canais',
      'channels',
      'live',
      'live tv',
      'televisao',
      'radio',
    ],
    CategoriaClassificada.filme: [
      'filme',
      'filmes',
      'movie',
      'movies',
      'vod',
      'cinema',
      'lancamentos',
    ],
    CategoriaClassificada.serie: [
      'serie',
      'series',
      'tv shows',
      'shows',
      'temporadas',
      'episodios',
    ],
  };

  static final RegExp _padraoEpisodio = RegExp(
    r'\bS(\d{1,2})\s*E(\d{1,3})\b|\b(\d{1,2})x(\d{1,3})\b',
    caseSensitive: false,
  );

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
      CategoriaClassificada.filme: 0,
      CategoriaClassificada.serie: 0,
    };

    final grupoNormalizado = normalizar(grupo);
    final nomeNormalizado = normalizar(nome);
    final urlNormalizada = normalizar(url);

    // 1. Categoria informada pelo provedor.

    for (final entrada in gruposConhecidos.entries) {
      if (_grupoCorresponde(
        grupoNormalizado,
        entrada.value,
      )) {
        pontos[entrada.key] = pontos[entrada.key]! + 7;
        evidencias.add(
          'O grupo do provedor indica ${entrada.key.name}.',
        );
      }
    }

    // 2. Metadados de categoria.

    final tipoDeclarado = normalizar(
      atributos['content-type'] ??
          atributos['category'] ??
          atributos['type'] ??
          '',
    );

    final declaracoes = <String, CategoriaClassificada>{
      'movie': CategoriaClassificada.filme,
      'filme': CategoriaClassificada.filme,
      'vod': CategoriaClassificada.filme,
      'series': CategoriaClassificada.serie,
      'serie': CategoriaClassificada.serie,
      'show': CategoriaClassificada.serie,
      'live': CategoriaClassificada.canal,
      'channel': CategoriaClassificada.canal,
      'canal': CategoriaClassificada.canal,
    };

    final categoriaDeclarada = declaracoes[tipoDeclarado];

    if (categoriaDeclarada != null) {
      pontos[categoriaDeclarada] =
          pontos[categoriaDeclarada]! + 6;
      evidencias.add('Metadado de categoria identificado.');
    }

    // 3. Identificação de temporada e episódio.

    final episodioMatch = _padraoEpisodio.firstMatch(nome);

    int? temporada;
    int? episodio;

    if (episodioMatch != null) {
      temporada = int.tryParse(
        episodioMatch.group(1) ?? episodioMatch.group(3) ?? '',
      );

      episodio = int.tryParse(
        episodioMatch.group(2) ?? episodioMatch.group(4) ?? '',
      );

      if (temporada != null && episodio != null) {
        pontos[CategoriaClassificada.serie] =
            pontos[CategoriaClassificada.serie]! + 8;

        evidencias.add(
          'Nome contém identificação de temporada e episódio.',
        );
      }
    }

    // 4. Padrões de endereço.

    final caminho = Uri.tryParse(url)?.path.toLowerCase() ?? '';

    if (RegExp(r'/(movie|movies|vod)/').hasMatch(caminho)) {
      pontos[CategoriaClassificada.filme] =
          pontos[CategoriaClassificada.filme]! + 3;

      evidencias.add('Caminho do endereço indica VOD.');
    }

    if (RegExp(r'/(series|serie)/').hasMatch(caminho)) {
      pontos[CategoriaClassificada.serie] =
          pontos[CategoriaClassificada.serie]! + 3;

      evidencias.add('Caminho do endereço indica série.');
    }

    if (RegExp(r'/(live|channel)/').hasMatch(caminho)) {
      pontos[CategoriaClassificada.canal] =
          pontos[CategoriaClassificada.canal]! + 3;

      evidencias.add('Caminho do endereço indica transmissão.');
    }

    // 5. Extensões: evidência auxiliar, nunca decisiva.

    if (RegExp(r'\.(mp4|mkv|avi|mov|m4v)$').hasMatch(caminho)) {
      evidencias.add('Arquivo com extensão de vídeo.');
    }

    if (RegExp(r'\.(ts|m3u8)$').hasMatch(caminho)) {
      evidencias.add('Endereço com extensão comum em transmissões.');
    }

    // 6. Identificadores de programação.

    if (tvgId.trim().isNotEmpty) {
      pontos[CategoriaClassificada.canal] =
          pontos[CategoriaClassificada.canal]! + 2;

      evidencias.add('Identificador tvg-id presente.');
    }

    if (tvgName.trim().isNotEmpty) {
      pontos[CategoriaClassificada.canal] =
          pontos[CategoriaClassificada.canal]! + 1;

      evidencias.add('Identificador tvg-name presente.');
    }

    // 7. O ano isolado não comprova que seja um filme.

    if (RegExp(r'\b(19|20)\d{2}\b').hasMatch(nome)) {
      evidencias.add('Nome contém possível ano de lançamento.');
    }

    // 8. Verificação de conflitos.

    final ordenadas = pontos.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final primeira = ordenadas[0];
    final segunda = ordenadas[1];

    if (primeira.value > 0 &&
        segunda.value > 0 &&
        primeira.value - segunda.value < diferencaMinima) {
      alertas.add(
        'Existem evidências conflitantes entre categorias.',
      );
    }

    if (nomeNormalizado.isEmpty || url.trim().isEmpty) {
      alertas.add('Nome ou endereço ausente.');
    }

    if (!_urlValida(url)) {
      alertas.add('Endereço não é uma URL HTTP ou HTTPS válida.');
    }

    // 9. Decisão conservadora.

    if (alertas.isNotEmpty ||
        primeira.value < pontuacaoMinima ||
        primeira.value - segunda.value < diferencaMinima) {
      alertas.add(
        'Conteúdo encaminhado para Não classificados.',
      );

      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: List.unmodifiable(evidencias),
        alertas: List.unmodifiable(alertas),
      );
    }

    final confianca = primeira.value /
        (primeira.value + segunda.value + 1);

    if (confianca < confiancaMinima) {
      alertas.add('Confiança abaixo do limite estabelecido.');

      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: confianca,
        evidencias: List.unmodifiable(evidencias),
        alertas: List.unmodifiable(alertas),
      );
    }

    return ResultadoClassificacao(
      categoria: primeira.key,
      confianca: confianca,
      evidencias: List.unmodifiable(evidencias),
      alertas: List.unmodifiable(alertas),
      temporada: primeira.key == CategoriaClassificada.serie
          ? temporada
          : null,
      episodio: primeira.key == CategoriaClassificada.serie
          ? episodio
          : null,
    );
  }

  bool _grupoCorresponde(String grupo, List<String> conhecidos) {
    final partes = grupo
        .split(RegExp(r'[/|>]+'))
        .map(normalizar)
        .toList();

    return conhecidos.any(
      (conhecido) => partes.contains(conhecido),
    );
  }

  bool _urlValida(String valor) {
    final uri = Uri.tryParse(valor);

    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String normalizar(String valor) {
    return valor
        .toLowerCase()
        .trim()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('ã', 'a')
        .replaceAll('â', 'a')
        .replaceAll('é', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('õ', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
  }
}
