
import 'dart:async';

import 'package:flutter/material.dart';

import '../banco_dados.dart';
import 'player_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color roxo = Color(0xFF793BFF);
  static const Color verde = Color(0xFF00E5A0);

  final BancoDados banco = BancoDados();

  bool menuExpandido = true;
  int paginaDestaque = 0;

  late Future<Map<String, int>> contagens;

  final List<Map<String, dynamic>> destaques = [
    {
      'titulo': 'SEU ENTRETENIMENTO',
      'subtitulo': 'Tudo em um só lugar.',
      'icone': Icons.live_tv,
      'cor': const Color(0xFF5625A8),
    },
    {
      'titulo': 'FILMES E SÉRIES',
      'subtitulo': 'Explore seu catálogo.',
      'icone': Icons.movie,
      'cor': const Color(0xFF174A78),
    },
    {
      'titulo': 'TV AO VIVO',
      'subtitulo': 'Seus canais favoritos.',
      'icone': Icons.connected_tv,
      'cor': const Color(0xFF12664F),
    },
  ];

  final List<Map<String, dynamic>> categorias = [
    {
      'nome': 'TV ao vivo',
      'descricao': 'Canais de televisão',
      'icone': Icons.live_tv,
      'tipo': 'canal',
    },
    {
      'nome': 'Filmes',
      'descricao': 'Catálogo de filmes',
      'icone': Icons.movie,
      'tipo': 'filme',
    },
    {
      'nome': 'Séries',
      'descricao': 'Temporadas e episódios',
      'icone': Icons.video_library,
      'tipo': 'serie',
    },
  ];

  @override
  void initState() {
    super.initState();
    contagens = carregarContagens();
  }

  Future<Map<String, int>> carregarContagens() async {
    final resultados = await Future.wait([
      banco.contarItens(provedorId: 'padrao', tipo: 'canal'),
      banco.contarItens(provedorId: 'padrao', tipo: 'filme'),
      banco.contarItens(provedorId: 'padrao', tipo: 'serie'),
    ]);

    return {
      'canal': resultados[0],
      'filme': resultados[1],
      'serie': resultados[2],
    };
  }

  void atualizarContagens() {
    setState(() {
      contagens = carregarContagens();
    });
  }

  void abrirCatalogo(String nome) {
    final categoria = categorias.firstWhere(
      (item) => item['nome'] == nome,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogoPage(
          titulo: categoria['nome'] as String,
          tipo: categoria['tipo'] as String,
        ),
      ),
    );
  }

  void selecionarCategoria(String nome) {
    if (nome == 'Início') return;

    if (nome == 'TV ao vivo' ||
        nome == 'Filmes' ||
        nome == 'Séries') {
      final telaPequena =
          MediaQuery.of(context).size.width < 900;

      if (telaPequena) {
        Navigator.pop(context);
      }

      abrirCatalogo(nome);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Esta opção ainda será implementada.'),
      ),
    );

    if (MediaQuery.of(context).size.width < 900) {
      Navigator.pop(context);
    }
  }

  Widget construirMenu(bool compacto) {
    final itens = [
      {'nome': 'Início', 'icone': Icons.home_rounded},
      {'nome': 'TV ao vivo', 'icone': Icons.live_tv},
      {'nome': 'Filmes', 'icone': Icons.movie},
      {'nome': 'Séries', 'icone': Icons.video_library},
      {'nome': 'Favoritos', 'icone': Icons.favorite},
      {'nome': 'Configurações', 'icone': Icons.settings},
    ];

    return Container(
      width: compacto ? 76 : 230,
      color: painel,
      child: Column(
        children: [
          const SizedBox(height: 24),
          if (!compacto)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(
                    Icons.play_circle_fill,
                    color: verde,
                    size: 34,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'MUNDO PLAY TV',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            const Icon(
              Icons.play_circle_fill,
              color: verde,
              size: 36,
            ),
          const SizedBox(height: 30),
          Expanded(
            child: ListView(
              children: itens.map((item) {
                final nome = item['nome'] as String;
                final icone = item['icone'] as IconData;
                final selecionado = nome == 'Início';

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Tooltip(
                    message: nome,
                    child: ListTile(
                      selected: selecionado,
                      selectedTileColor:
                          roxo.withValues(alpha: 0.22),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        icone,
                        color: selecionado
                            ? verde
                            : Colors.white70,
                      ),
                      title: compacto
                          ? null
                          : Text(
                              nome,
                              style: TextStyle(
                                color: selecionado
                                    ? Colors.white
                                    : Colors.white70,
                              ),
                            ),
                      onTap: () => selecionarCategoria(nome),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (!compacto)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'MUNDO PLAY TV\nVersão em desenvolvimento',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 10,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget construirDestaque(Map<String, dynamic> item) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: [
            item['cor'] as Color,
            const Color(0xFF17172B),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: 20,
            top: 10,
            bottom: 10,
            child: Icon(
              item['icone'] as IconData,
              size: 125,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item['titulo'] as String,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  item['subtitulo'] as String,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget construirCardCategoria(
    Map<String, dynamic> item,
    Map<String, int> totais,
  ) {
    final tipo = item['tipo'] as String;
    final total = totais[tipo] ?? 0;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => abrirCatalogo(item['nome'] as String),
      child: Container(
        width: 190,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: painel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              item['icone'] as IconData,
              color: verde,
              size: 34,
            ),
            const Spacer(),
            Text(
              item['nome'] as String,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '$total conteúdos',
              style: const TextStyle(
                color: verde,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              item['descricao'] as String,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget construirResumo(Map<String, int> totais) {
    final totalGeral = totais.values.fold<int>(
      0,
      (soma, valor) => soma + valor,
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.video_library_outlined,
            color: verde,
            size: 32,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              totalGeral == 0
                  ? 'Nenhum conteúdo importado. Adicione sua lista M3U para preencher o catálogo.'
                  : 'Seu catálogo possui $totalGeral conteúdos importados.',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Atualizar catálogo',
            onPressed: atualizarContagens,
            icon: const Icon(Icons.refresh, color: verde),
          ),
        ],
      ),
    );
  }

  Widget construirConteudo() {
    return FutureBuilder<Map<String, int>>(
      future: contagens,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Erro ao consultar o catálogo: ${snapshot.error}',
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: verde),
          );
        }

        final totais = snapshot.data!;

        return LayoutBuilder(
          builder: (context, constraints) {
            final alturaDestaque =
                constraints.maxWidth < 600 ? 190.0 : 230.0;

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Bem-vindo ao Mundo Play TV',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Seu entretenimento começa aqui.',
                  style: TextStyle(color: Colors.white54),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  height: alturaDestaque,
                  child: PageView.builder(
                    itemCount: destaques.length,
                    onPageChanged: (index) {
                      setState(() {
                        paginaDestaque = index;
                      });
                    },
                    itemBuilder: (context, index) {
                      return construirDestaque(destaques[index]);
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(destaques.length, (index) {
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: paginaDestaque == index ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: paginaDestaque == index
                            ? verde
                            : Colors.white30,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Explore as categorias',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 165,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categorias.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      return construirCardCategoria(
                        categorias[index],
                        totais,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Seu catálogo',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                construirResumo(totais),
              ],
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    unawaited(banco.fechar());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final telaGrande = constraints.maxWidth >= 900;

        return Scaffold(
          backgroundColor: fundo,
          drawer: telaGrande
              ? null
              : Drawer(
                  backgroundColor: painel,
                  child: construirMenu(false),
                ),
          appBar: AppBar(
            backgroundColor: fundo,
            foregroundColor: Colors.white,
            elevation: 0,
            leading: telaGrande
                ? IconButton(
                    icon: Icon(
                      menuExpandido
                          ? Icons.menu_open
                          : Icons.menu,
                    ),
                    onPressed: () {
                      setState(() {
                        menuExpandido = !menuExpandido;
                      });
                    },
                  )
                : null,
            title: const Text(
              'Mundo Play TV',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            actions: [
              IconButton(
                tooltip: 'Atualizar catálogo',
                icon: const Icon(Icons.refresh),
                onPressed: atualizarContagens,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Row(
            children: [
              if (telaGrande) construirMenu(!menuExpandido),
              Expanded(child: construirConteudo()),
            ],
          ),
        );
      },
    );
  }
}

// ======================================================
// TELA DE CATÁLOGO
// ======================================================

class CatalogoPage extends StatefulWidget {
  final String titulo;
  final String tipo;

  const CatalogoPage({
    super.key,
    required this.titulo,
    required this.tipo,
  });

  @override
  State<CatalogoPage> createState() => _CatalogoPageState();
}

class _CatalogoPageState extends State<CatalogoPage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color verde = Color(0xFF00E5A0);

  static const int tamanhoPagina = 50;

  final BancoDados banco = BancoDados();
  final TextEditingController pesquisaController =
      TextEditingController();

  final List<Map<String, Object?>> itens = [];

  int pagina = 0;
  bool carregando = false;
  bool temMais = true;
  String pesquisa = '';
  String? erro;

  @override
  void initState() {
    super.initState();
    carregarItens();
  }

  Future<void> carregarItens({bool reiniciar = false}) async {
    if (carregando) return;

    if (reiniciar) {
      itens.clear();
      pagina = 0;
      temMais = true;
    }

    if (!temMais) return;

    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      final novosItens = await banco.buscarPagina(
        provedorId: 'padrao',
        tipo: widget.tipo,
        pesquisa: pesquisa.isEmpty ? null : pesquisa,
        limite: tamanhoPagina,
        pagina: pagina,
      );

      if (!mounted) return;

      setState(() {
        itens.addAll(novosItens);
        pagina++;
        temMais = novosItens.length == tamanhoPagina;
        carregando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        erro = 'Não foi possível carregar o catálogo: $e';
        carregando = false;
      });
    }
  }

  void pesquisar() {
    pesquisa = pesquisaController.text.trim();
    carregarItens(reiniciar: true);
  }

  Widget construirItem(Map<String, Object?> item) {
    final nome = item['nome']?.toString() ?? 'Sem nome';
    final grupo = item['grupo']?.toString() ?? '';
    final temporada = item['temporada']?.toString() ?? '';
    final episodio = item['episodio']?.toString() ?? '';

    String detalhe = grupo;

    if (widget.tipo == 'serie') {
      final partes = <String>[];

      if (temporada.isNotEmpty) {
        partes.add('Temporada $temporada');
      }

      if (episodio.isNotEmpty) {
        partes.add('Episódio $episodio');
      }

      if (partes.isNotEmpty) {
        detalhe = partes.join(' • ');
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: ListTile(
        leading: Icon(
          widget.tipo == 'canal'
              ? Icons.live_tv
              : widget.tipo == 'filme'
                  ? Icons.movie
                  : Icons.video_library,
          color: verde,
          size: 30,
        ),
        title: Text(
          nome,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: detalhe.isEmpty
            ? null
            : Text(
                detalhe,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54),
              ),
        trailing: const Icon(
          Icons.play_circle_outline,
          color: Colors.white54,
        ),
        onTap: () {
          final url = item['url']?.toString().trim() ?? '';

          if (url.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Endereço de reprodução não encontrado.',
                ),
              ),
            );
            return;
          }

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PlayerPage(
                titulo: nome,
                url: url,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    pesquisaController.dispose();
    unawaited(banco.fechar());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      appBar: AppBar(
        backgroundColor: fundo,
        foregroundColor: Colors.white,
        title: Text(widget.titulo),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: pesquisaController,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => pesquisar(),
              decoration: InputDecoration(
                hintText:
                    'Buscar ${widget.titulo.toLowerCase()}...',
                hintStyle:
                    const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(
                  Icons.search,
                  color: verde,
                ),
                suffixIcon: IconButton(
                  icon: const Icon(
                    Icons.arrow_forward,
                    color: verde,
                  ),
                  onPressed: pesquisar,
                ),
                filled: true,
                fillColor: painel,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: erro != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            erro!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => carregarItens(),
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                : itens.isEmpty && carregando
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: verde,
                        ),
                      )
                    : itens.isEmpty
                        ? const Center(
                            child: Text(
                              'Nenhum conteúdo encontrado.',
                              style: TextStyle(
                                color: Colors.white54,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount:
                                itens.length + (temMais ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index < itens.length) {
                                return construirItem(itens[index]);
                              }

                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                child: Center(
                                  child: carregando
                                      ? const CircularProgressIndicator(
                                          color: verde,
                                        )
                                      : ElevatedButton(
                                          onPressed: carregarItens,
                                          child: const Text(
                                            'Carregar mais',
                                          ),
                                        ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
