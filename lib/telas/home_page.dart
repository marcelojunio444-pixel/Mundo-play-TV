
import 'package:flutter/material.dart';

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

  bool menuExpandido = true;
  int paginaDestaque = 0;
  String categoriaSelecionada = 'Início';

  final List<Map<String, dynamic>> destaques = [
    {
      'titulo': 'SEU ENTRETENIMENTO',
      'subtitulo': 'Tudo em um só lugar.',
      'icone': Icons.live_tv,
      'cor': Color(0xFF5625A8),
    },
    {
      'titulo': 'FILMES E SÉRIES',
      'subtitulo': 'Explore seu catálogo.',
      'icone': Icons.movie,
      'cor': Color(0xFF174A78),
    },
    {
      'titulo': 'TV AO VIVO',
      'subtitulo': 'Seus canais favoritos.',
      'icone': Icons.connected_tv,
      'cor': Color(0xFF12664F),
    },
  ];

  final List<Map<String, dynamic>> categorias = [
    {
      'nome': 'TV ao vivo',
      'descricao': 'Canais de televisão',
      'icone': Icons.live_tv,
    },
    {
      'nome': 'Filmes',
      'descricao': 'Catálogo de filmes',
      'icone': Icons.movie,
    },
    {
      'nome': 'Séries',
      'descricao': 'Temporadas e episódios',
      'icone': Icons.video_library,
    },
  ];

  void selecionarCategoria(String nome) {
    setState(() {
      categoriaSelecionada = nome;
    });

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
                  Icon(Icons.play_circle_fill, color: verde, size: 34),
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
                final selecionado = categoriaSelecionada == nome;

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Tooltip(
                    message: nome,
                    child: ListTile(
                      selected: selecionado,
                      selectedTileColor: roxo.withValues(alpha: 0.22),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        icone,
                        color: selecionado ? verde : Colors.white70,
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

  Widget construirCardCategoria(Map<String, dynamic> item) {
    return Container(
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
            item['descricao'] as String,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget construirConteudo() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final largura = constraints.maxWidth;
        final alturaDestaque = largura < 600 ? 190.0 : 230.0;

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
              height: 145,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: categorias.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  return construirCardCategoria(categorias[index]);
                },
              ),
            ),
            const SizedBox(height: 32),
            const Text(
              'Continue explorando',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: painel,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.video_library_outlined,
                    color: verde,
                    size: 32,
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Seu catálogo aparecerá aqui depois que a conexão com seu provedor for implementada.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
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
                      menuExpandido ? Icons.menu_open : Icons.menu,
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
                tooltip: 'Buscar',
                icon: const Icon(Icons.search),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'A busca será implementada na próxima etapa.',
                      ),
                    ),
                  );
                },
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
