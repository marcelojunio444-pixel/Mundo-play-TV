
import 'classificador_conteudo.dart';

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
  final ClassificadorConteudo classificador = ClassificadorConteudo();

  static final RegExp _atributoRegex = RegExp(
    r'''([a-zA-Z0-9_-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s]+)''',
  );

  ResultadoAnalisePlaylist analisar(String conteudo) {
    final conteudoSemBOM = conteudo.replaceFirst('\uFEFF', '');

    // Aceita arquivos com finais de linha LF, CRLF ou CR.
    final linhas = conteudoSemBOM.split(
      RegExp(r'\r\n|\n|\r'),
    );

    final canais = <ItemPlaylist>[];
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
        // Um novo EXTINF antes da URL anterior indica
        // que o registro anterior estava incompleto.
        if (linhaExtinf != null) {
          invalidas++;
        }

        linhaExtinf = linha;
        continue;
      }

      // Diretivas M3U não representam endereços de conteúdo.
      if (linha.startsWith('#')) {
        continue;
      }

      // Ignora linhas que não possuem um EXTINF associado.
      if (linhaExtinf == null) {
        continue;
      }

      final item = _criarItem(linhaExtinf, linha);

      // Cada EXTINF é consumido uma única vez,
      // mesmo quando a URL ou os dados são inválidos.
      linhaExtinf = null;

      if (item == null) {
        invalidas++;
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
    }

    // Registra um último EXTINF que não recebeu URL.
    if (linhaExtinf != null) {
      invalidas++;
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
    if (!_urlPareceValida(url)) {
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

    final grupo = atributos['group-title'] ?? '';
    final tvgId = atributos['tvg-id'] ?? '';
    final tvgName = atributos['tvg-name'] ?? '';

    // Toda decisão de categoria passa pelo mesmo classificador.
    final resultado = classificador.classificar(
      nome: nome,
      url: url,
      grupo: grupo,
      tvgId: tvgId,
      tvgName: tvgName,
      atributos: atributos,
    );

    final tipo = _converterCategoria(resultado.categoria);

    return ItemPlaylist(
      nome: nome,
      url: url,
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

  TipoConteudo _converterCategoria(CategoriaClassificada categoria) {
    switch (categoria) {
      case CategoriaClassificada.canal:
        return TipoConteudo.canal;

      case CategoriaClassificada.filme:
        return TipoConteudo.filme;

      case CategoriaClassificada.serie:
        return TipoConteudo.serie;

      case CategoriaClassificada.naoClassificado:
        return TipoConteudo.naoClassificado;
    }
  }

  // Procura a vírgula que separa os atributos do nome.
  // Ignora vírgulas que estejam dentro de aspas.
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

  bool _urlPareceValida(String valor) {
    final endereco = valor.trim();

    if (endereco.isEmpty) {
      return false;
    }

    // URLs de playlist não devem conter espaços ou controles.
    if (RegExp(r'[\s\u0000-\u001F\u007F]').hasMatch(endereco)) {
      return false;
    }

    final uri = Uri.tryParse(endereco);

    if (uri == null) {
      return false;
    }

    final esquema = uri.scheme.toLowerCase();

    return (esquema == 'http' || esquema == 'https') &&
        uri.hasAuthority &&
        uri.host.isNotEmpty;
  }
}
