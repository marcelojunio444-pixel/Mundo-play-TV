import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../banco_dados.dart';
import '../playlist/sincronizador_playlist.dart';
import '../servicos/servico_atualizacao.dart';
import 'player_page.dart';
import 'login_page.dart';
import '../lib/responsivo/ambiente_aplicativo.dart';

 
// Compartilhado pela lista principal e pelas telas de favoritos/histórico.
// Aceita cabeçalhos HTTP explicitamente preservados na playlist, inclusive
// cabeçalhos personalizados prefixados com "http-".
Map<String, String> _cabecalhosReproducao(
  Map<String, Object?> item,
) {
  final resultado = <String, String>{};
  try {
    final bruto = jsonDecode(item['atributos']?.toString() ?? '{}');
    if (bruto is! Map) return resultado;

    const conhecidosSemPrefixo = {
      'user-agent',
      'referer',
      'referrer',
      'origin',
      'cookie',
      'authorization',
    };

    final nomeValido = RegExp(
      r"^[!#$%&'*+.^_`|~0-9a-z-]+$",
      caseSensitive: false,
    );

    for (final entrada in bruto.entries) {
      final chave = entrada.key.toString().trim().toLowerCase();
      final valor = entrada.value?.toString().trim() ?? '';
      if (valor.isEmpty) continue;

      final possuiPrefixoHttp = chave.startsWith('http-');
      final nome = possuiPrefixoHttp
          ? chave.substring('http-'.length)
          : chave;

      if ((!possuiPrefixoHttp &&
              !conhecidosSemPrefixo.contains(nome)) ||
          !nomeValido.hasMatch(nome)) {
        continue;
      }

      final partes = nome.split(RegExp(r'[-_]+'));
      var canonico = partes
          .map((parte) => parte.isEmpty
              ? ''
              : '${parte[0].toUpperCase()}${parte.substring(1)}')
          .join('-');

      if (canonico == 'Referrer') canonico = 'Referer';
      if (canonico.isNotEmpty) resultado[canonico] = valor;
    }
  } catch (_) {
    // Cabeçalhos opcionais inválidos não bloqueiam a abertura do player.
  }
  return resultado;
}

class HomePage extends StatefulWidget {
  final int? catalogoId;
  final ImportacaoPlaylist? importacao;

  const HomePage({
    super.key,
    this.catalogoId,
    this.importacao,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color roxo = Color(0xFF793BFF);
  static const Color verde = Color(0xFF00E5A0);

  final BancoDados banco = BancoDados();
  final ServicoAtualizacao _servicoAtualizacao = ServicoAtualizacao();

  AtualizacaoDisponivel? _atualizacaoDisponivel;
  bool _verificandoAtualizacao = false;
  bool _baixandoAtualizacao = false;
  File? _apkBaixado;
  int? _codigoApkBaixado;

  bool menuExpandido = true;
  bool carregandoCatalogo = true;
  bool possuiRadio = false;

  int paginaDestaque = 0;
  int? catalogoAtualId;

  late Future<int?> _catalogoDefinitivo;

  final List<Map<String, dynamic>> categorias = [
    {'nome': 'TV ao vivo', 'descricao': 'Canais de televisão', 'icone': Icons.live_tv, 'tipo': 'canal'},
    {'nome': 'Filmes', 'descricao': 'Catálogo de filmes', 'icone': Icons.movie, 'tipo': 'filme'},
    {'nome': 'Séries', 'descricao': 'Temporadas e episódios', 'icone': Icons.video_library, 'tipo': 'serie'},
    {'nome': 'Rádios', 'descricao': 'Estações de rádio', 'icone': Icons.radio, 'tipo': 'radio'},
    {'nome': 'Não classificados', 'descricao': 'Conteúdos que precisam de revisão', 'icone': Icons.help_outline, 'tipo': 'naoClassificado'},
  ];

  final Map<String, int> _contagens = {};
  List<Map<String, Object?>> _destaquesReais = [];
  int _versaoResumo = 0;
  bool _carregandoResumo = false;

  Future<void> _reclassificarEAtualizarResumo(int? id) async {
    await _carregarResumoCatalogo(id);
    if (id == null || !mounted) return;

    try {
      await banco.reclassificarCatalogoSeNecessario(
        catalogoId: id,
        provedorId: 'padrao',
      );
      if (mounted) await _carregarResumoCatalogo(id);
    } catch (erro) {
      // Não ocultar falhas de migração/reclassificação: sem isso a Home
      // parece funcionar, mas mantém contagens antigas sem explicar o motivo.
      if (mounted) {
        mostrarMensagem('Falha ao atualizar a classificação: $erro');
      }
    }
  }

  Future<void> _carregarResumoCatalogo(int? id) async {
    final versao = ++_versaoResumo;
    if (id == null) {
      if (!mounted) return;
      setState(() {
        _contagens.clear();
        _destaquesReais = [];
        _carregandoResumo = false;
        possuiRadio = false;
      });
      return;
    }
    if (mounted) setState(() => _carregandoResumo = true);
    try {
      const tipos = ['canal', 'filme', 'serie', 'radio', 'naoClassificado'];
      final totais = await Future.wait<int>(
        tipos.map((tipo) => banco.contarItensCatalogo(
          catalogoId: id, provedorId: 'padrao', tipo: tipo,
        )),
      );
      // A Home apresenta somente VOD: filmes e séries.
      // Canais e registros não classificados nunca são usados como
      // substitutos de destaque, pois isso mistura as áreas do IPTV.
      final resultados = await Future.wait<List<Map<String, Object?>>>(
        [
          banco.buscarPaginaCatalogo(catalogoId: id, provedorId: 'padrao', tipo: 'filme', limite: 24),
          banco.buscarPaginaCatalogo(catalogoId: id, provedorId: 'padrao', tipo: 'serie', limite: 24),
        ],
      );
      final destaques = <Map<String, Object?>>[
        ...resultados[0].map((item) => {...item, '_tipo': 'filme'}),
        ...resultados[1].map((item) => {...item, '_tipo': 'serie'}),
      ];
      if (!mounted || versao != _versaoResumo) return;
      setState(() {
        for (var i = 0; i < tipos.length; i++) {
          _contagens[tipos[i]] = totais[i];
        }
        _destaquesReais = destaques;
        _carregandoResumo = false;
        paginaDestaque = 0;
        possuiRadio = (_contagens['radio'] ?? 0) > 0;
      });
    } catch (erro) {
      if (!mounted || versao != _versaoResumo) return;
      setState(() => _carregandoResumo = false);
      mostrarMensagem('Não foi possível carregar o catálogo real: $erro');
    }
  }

  String _imagemDoItem(Map<String, Object?> item) {
    try {
      final bruto = jsonDecode(item['atributos']?.toString() ?? '{}');
      if (bruto is Map) {
        // VOD deve priorizar arte de capa. tvg-logo é normalmente
        // o logotipo de um canal e não deve substituir o pôster de uma série.
        for (final chave in ['cover_big', 'cover', 'poster', 'stream_icon', 'tvg-logo', 'logo']) {
          final valor = bruto[chave]?.toString().trim() ?? '';
          final uri = Uri.tryParse(valor);
          if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty) {
            return valor;
          }
        }
      }
    } catch (_) {
      // Capa opcional.
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_verificarAtualizacao());

    catalogoAtualId =
        widget.catalogoId ?? widget.importacao?.catalogoId;

    _catalogoDefinitivo = _resolverCatalogoDefinitivo();

    _inicializarCatalogo();

    if (widget.importacao != null) {
      _acompanharImportacao();
    }
  }

  /// Aguarda a importação e retorna o catálogo ativo ao final.
  Future<int?> _resolverCatalogoDefinitivo() async {
    if (widget.importacao != null) {
      try {
        await widget.importacao!.conclusao;
      } catch (_) {
        // A falha original será tratada em _acompanharImportacao.
      }
    }

    try {
      final id = await banco.obterCatalogoAtivoId(
        provedorId: 'padrao',
      );

      return id;
    } catch (_) {
      return null;
    }
  }

  Future<void> _inicializarCatalogo() async {
    try {
      final id = await banco.obterCatalogoAtivoId(
        provedorId: 'padrao',
      );

      if (!mounted) return;

      if (widget.importacao == null) {
        setState(() {
          catalogoAtualId = id;
          carregandoCatalogo = false;
        });
        unawaited(_reclassificarEAtualizarResumo(id));
      } else {
        setState(() {
          carregandoCatalogo = false;
        });
        unawaited(_reclassificarEAtualizarResumo(catalogoAtualId));
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        carregandoCatalogo = false;
      });
      mostrarMensagem('Não foi possível localizar o catálogo salvo: $e');
    }
  }

  Future<void> _acompanharImportacao() async {
    final importacao = widget.importacao;

    if (importacao == null) return;

    try {
      final total = await importacao.conclusao;

      final idDefinitivo = await _catalogoDefinitivo;

      if (!mounted) return;

      setState(() {
        catalogoAtualId = idDefinitivo;
        carregandoCatalogo = false;
      });
      // Só confirma a conclusão depois de atualizar o resumo da Home.
      await _reclassificarEAtualizarResumo(idDefinitivo);
      if (!mounted) return;

      mostrarMensagem(
        'Lista carregada e processada: $total conteúdos gravados no SQLite.',
      );
    } catch (_) {
      final idAnterior = await _catalogoDefinitivo;

      if (!mounted) return;

      setState(() {
        catalogoAtualId = idAnterior;
        carregandoCatalogo = false;
      });
      unawaited(_reclassificarEAtualizarResumo(idAnterior));

      mostrarMensagem(
        idAnterior != null
            ? 'A importação falhou. O catálogo anterior foi recuperado.'
            : 'A importação falhou. Consulte os detalhes na tela.',
      );
    } finally {
      await importacao.dispose();
    }
  }

  void mostrarMensagem(String mensagem) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  void abrirCatalogo(String nome) {
    final categoria = categorias.firstWhere(
      (item) => item['nome'] == nome,
    );

    final id = catalogoAtualId;

    if (id == null) {
      mostrarMensagem(
        carregandoCatalogo
            ? 'Aguarde o carregamento do catálogo.'
            : 'Nenhum catálogo disponível. Importe uma lista primeiro.',
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CatalogoPage(
          titulo: categoria['nome'] as String,
          tipo: categoria['tipo'] as String,
          catalogoId: id,
          catalogoDefinitivo: _catalogoDefinitivo,
        ),
      ),
    );
  }

  // A escolha do menu depende do tipo físico do dispositivo, não da
  // orientação. Um celular continua usando toque + Drawer mesmo em paisagem.
  bool _usaMenuLateral(BuildContext context) {
    final ambiente = AmbienteAplicativo.maybeOf(context);
    if (ambiente == null) {
      return MediaQuery.sizeOf(context).width >= 900;
    }
    if (ambiente.ehTelevisao || ambiente.ehComputador) return true;
    if (ambiente.ehTablet) return ambiente.largura >= 900;
    return false;
  }

  void selecionarCategoria(String nome) {
    // Somente o Drawer de celular deve ser fechado pela navegação.
    // A barra lateral de TV/tablet permanece estável ao trocar de seção.
    if (!_usaMenuLateral(context)) {
      Navigator.of(context).maybePop();
    }

    if (nome == 'Trocar lista') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const LoginPage(forcarLogin: true),
        ),
      );
      return;
    }

    if (nome == 'Início') return;

    if (nome == 'Configurações') {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => const ConfiguracoesPage(),
      ));
      return;
    }

    if (nome == 'Favoritos' || nome == 'Histórico') {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => ListaUsuarioPage(historico: nome == 'Histórico'),
      ));
      return;
    }

    if (categorias.any((item) => item['nome'] == nome)) {
      abrirCatalogo(nome);
      return;
    }

    mostrarMensagem(
      'Esta opção ainda será implementada.',
    );
  }

  Widget construirMenu(bool compacto) {
    final itens = [
      {'nome': 'Início', 'icone': Icons.home_rounded},
      {'nome': 'TV ao vivo', 'icone': Icons.live_tv, 'tipo': 'canal'},
      {'nome': 'Filmes', 'icone': Icons.movie, 'tipo': 'filme'},
      {'nome': 'Séries', 'icone': Icons.video_library, 'tipo': 'serie'},
      if (possuiRadio) {'nome': 'Rádios', 'icone': Icons.radio, 'tipo': 'radio'},
      {'nome': 'Não classificados', 'icone': Icons.help_outline, 'tipo': 'naoClassificado'},
      {'nome': 'Favoritos', 'icone': Icons.favorite},
      {'nome': 'Histórico', 'icone': Icons.history},
      {'nome': 'Configurações', 'icone': Icons.settings},
      {'nome': 'Trocar lista', 'icone': Icons.swap_horiz},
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
                              item['tipo'] == null
                                  ? nome
                                  : '$nome (${_contagens[item['tipo']] ?? 0})',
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

  Widget construirDestaque(Map<String, Object?> item) {
    final nome = item['nome']?.toString() ?? 'Conteúdo';
    final tipo = item['_tipo']?.toString() ?? '';
    final imagem = _imagemDoItem(item);
    final tipoLabel = switch (tipo) {
      'filme' => 'FILME',
      'serie' => 'SÉRIE',
      'canal' => 'TV AO VIVO',
      'naoClassificado' => 'CONTEÚDO',
      _ => 'DESTAQUE',
    };
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 5),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: painel, borderRadius: BorderRadius.circular(20)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (imagem.isNotEmpty)
            Image.network(imagem, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _construirCapaFallback(nome, tipo)),
          if (imagem.isEmpty) _construirCapaFallback(nome, tipo),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerRight,
                end: Alignment.centerLeft,
                colors: [Colors.transparent, fundo.withValues(alpha: 0.90)],
              ),
            ),
          ),
          Positioned(
            left: 22, right: 22, bottom: 22,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tipoLabel, style: const TextStyle(
                  color: verde, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2,
                )),
                const SizedBox(height: 7),
                Text(nome, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirCapaFallback(String nome, String tipo) {
    return Container(
      color: painel,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(tipo == 'filme' ? Icons.movie_outlined : Icons.video_library_outlined,
            color: roxo, size: 34),
          const SizedBox(height: 8),
          Text(nome, maxLines: 3, overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _construirCardVOD(Map<String, Object?> item) {
    final nome = item['nome']?.toString() ?? 'Sem título';
    final tipo = item['_tipo']?.toString() ?? '';
    final imagem = _imagemDoItem(item);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => abrirCatalogo(tipo == 'filme' ? 'Filmes' : 'Séries'),
      child: Container(
        decoration: BoxDecoration(color: painel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white10)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: imagem.isEmpty
            ? _construirCapaFallback(nome, tipo)
            : Image.network(imagem, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _construirCapaFallback(nome, tipo))),
          Padding(padding: const EdgeInsets.all(8), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tipo == 'filme' ? 'FILME' : 'SÉRIE',
                style: const TextStyle(color: verde, fontSize: 9, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(nome, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
            ],
          )),
        ]),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_verificarAtualizacao());
    }
  }

  Future<void> _verificarAtualizacao() async {
    if (_verificandoAtualizacao) return;
    _verificandoAtualizacao = true;
    try {
      final atualizacao = await _servicoAtualizacao.verificar();
      if (!mounted) return;
      setState(() {
        _atualizacaoDisponivel = atualizacao;
      });
    } catch (_) {
      // A indisponibilidade do servidor de atualização não bloqueia a Home.
    } finally {
      _verificandoAtualizacao = false;
    }
  }

  Future<void> _baixarEInstalarAtualizacao() async {
    final atualizacao = _atualizacaoDisponivel;
    if (atualizacao == null || _baixandoAtualizacao) return;

    if (!atualizacao.possuiIntegridadeValida) {
      mostrarMensagem(
        'A atualização foi anunciada, mas ainda não possui verificação '
        'SHA-256 publicada. A instalação foi bloqueada por segurança.',
      );
      return;
    }

    setState(() {
      _baixandoAtualizacao = true;
    });

    try {
      File apk;
      final arquivoEmCache = _apkBaixado;
      if (_codigoApkBaixado == atualizacao.codigo &&
          arquivoEmCache != null &&
          await arquivoEmCache.exists()) {
        apk = arquivoEmCache;
      } else {
        apk = await _servicoAtualizacao.baixar(atualizacao);
        _apkBaixado = apk;
        _codigoApkBaixado = atualizacao.codigo;
      }
      if (!mounted) return;

      final abriuInstalador = await _servicoAtualizacao.instalar(apk);
      if (!mounted) return;

      if (!abriuInstalador) {
        mostrarMensagem(
          'Permita que o Mundo Play TV instale aplicativos nesta fonte. '
          'Depois, volte ao app e toque em ATUALIZAR novamente.',
        );
      }
    } catch (erro) {
      if (mounted) {
        mostrarMensagem('Não foi possível preparar a atualização: $erro');
      }
    } finally {
      if (mounted) {
        setState(() {
          _baixandoAtualizacao = false;
        });
      }
    }
  }

  Widget _construirBannerAtualizacao() {
    final atualizacao = _atualizacaoDisponivel;
    if (atualizacao == null) return const SizedBox.shrink();

    final hashValido = atualizacao.possuiIntegridadeValida;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: roxo.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.system_update, color: verde),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ATUALIZAÇÃO DISPONÍVEL • ${atualizacao.versao}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (atualizacao.notas.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              atualizacao.notas,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _baixandoAtualizacao || !hashValido
                  ? null
                  : _baixarEInstalarAtualizacao,
              icon: _baixandoAtualizacao
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: Text(
                _baixandoAtualizacao
                    ? 'BAIXANDO E VALIDANDO...'
                    : hashValido
                        ? 'ATUALIZAR'
                        : 'ATUALIZAÇÃO AINDA NÃO VALIDADA',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: roxo,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirAtalhosCategorias(double largura, bool compacto) {
    final disponiveis = categorias.where((categoria) {
      return categoria['tipo'] != 'radio' || possuiRadio;
    }).toList();
    final colunas = largura >= 700 ? 4 : largura >= 460 ? 3 : 2;
    const espacamento = 8.0;
    final larguraItem =
        (largura - espacamento * (colunas - 1)) / colunas;

    return Wrap(
      spacing: espacamento,
      runSpacing: espacamento,
      children: disponiveis.map((categoria) {
        final nome = categoria['nome'] as String;
        final tipo = categoria['tipo'] as String;
        final icone = categoria['icone'] as IconData;
        final total = _contagens[tipo] ?? 0;
        return SizedBox(
          width: larguraItem,
          height: compacto ? 44 : 54,
          child: Material(
            color: painel,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () => abrirCatalogo(nome),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Row(
                  children: [
                    Icon(icone, color: verde, size: compacto ? 18 : 21),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        nome,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compacto ? 11 : 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      total.toString(),
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget construirConteudo() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ambiente = AmbienteAplicativo.maybeOf(context);
        final compacto = ambiente?.usaLayoutCompacto == true ||
            constraints.maxHeight < 480 ||
            constraints.maxWidth < 420;
        final padding = compacto ? 10.0 : 20.0;
        final alturaBanner = constraints.maxHeight < 480
            ? 125.0
            : constraints.maxHeight < 650
                ? 165.0
                : 210.0;
        final destaques = _destaquesReais;
        final larguraConteudo =
            (constraints.maxWidth - padding * 2)
                .clamp(0.0, double.infinity)
                .toDouble();

        return ListView(
          padding: EdgeInsets.all(padding),
          children: [
            Text(
              'Bem-vindo ao Mundo Play TV',
              style: TextStyle(
                color: Colors.white,
                fontSize: compacto ? 18 : 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Seu entretenimento começa aqui.',
              style: TextStyle(
                color: Colors.white54,
                fontSize: compacto ? 11 : 14,
              ),
            ),
            SizedBox(height: compacto ? 10 : 18),
            const Text(
              'CATEGORIAS',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 8),
            _construirAtalhosCategorias(larguraConteudo, compacto),
            SizedBox(height: compacto ? 10 : 18),
            _construirBannerAtualizacao(),
            const SizedBox(height: 8),
            const Text(
              'EM DESTAQUE',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: alturaBanner,
              child: _carregandoResumo
                  ? const Center(child: CircularProgressIndicator())
                  : destaques.isEmpty
                      ? Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: painel,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Os destaques aparecerão aqui quando houver filmes ou séries no catálogo.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white60),
                            ),
                          ),
                        )
                      : PageView.builder(
                          key: ValueKey(_versaoResumo),
                          itemCount: destaques.length,
                          onPageChanged: (index) =>
                              setState(() => paginaDestaque = index),
                          itemBuilder: (context, index) =>
                              construirDestaque(destaques[index]),
                        ),
            ),
            if (destaques.length > 1) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  destaques.length,
                  (index) => AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: paginaDestaque == index ? 20 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: paginaDestaque == index ? verde : Colors.white30,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
            if (destaques.isNotEmpty) ...[
              SizedBox(height: compacto ? 14 : 24),
              const Text(
                'FILMES E SÉRIES',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: destaques.length,
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: compacto ? 130 : 160,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.68,
                ),
                itemBuilder: (context, index) =>
                    _construirCardVOD(destaques[index]),
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _servicoAtualizacao.dispose();
    if (widget.importacao != null) {
      unawaited(widget.importacao!.dispose());
    }

    unawaited(banco.fechar());

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final telaGrande = _usaMenuLateral(context);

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
                tooltip: menuExpandido ? 'Recolher menu' : 'Expandir menu',
                icon: Icon(menuExpandido ? Icons.menu_open : Icons.menu),
                onPressed: () => setState(() {
                  menuExpandido = !menuExpandido;
                }),
              )
            : null,
        title: const Text(
          'Mundo Play TV',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      // O menu não fica mais sobreposto ao conteúdo nem é removido ao
      // recolher. Em TV/desktop ele ocupa sua própria coluna; no celular,
      // inclusive horizontal, o conteúdo usa a tela e o menu é um Drawer.
      body: telaGrande
          ? Row(
              children: [
                construirMenu(!menuExpandido),
                Expanded(child: construirConteudo()),
              ],
            )
          : construirConteudo(),
    );
  }
}

// ======================================================
// TELA DE CATÁLOGO
// ======================================================

class CatalogoPage extends StatefulWidget {
  final String titulo;
  final String tipo;
  final int catalogoId;
  final Future<int?> catalogoDefinitivo;

  const CatalogoPage({
    super.key,
    required this.titulo,
    required this.tipo,
    required this.catalogoId,
    required this.catalogoDefinitivo,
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
  final Set<String> _urlsFavoritas = {};

  int? catalogoIdAtual;
  int pagina = 0;
  int totalItens = 0;
  final List<int> _cursores = [0];
  int _versaoConsulta = 0;

  bool carregando = false;
  bool temMais = true;

  String pesquisa = '';
  String? erro;

  @override
  void initState() {
    super.initState();

    catalogoIdAtual = widget.catalogoId;

    carregarItens();
    _carregarFavoritos();

    widget.catalogoDefinitivo.then(
      _aplicarCatalogoDefinitivo,
    );
  }

  void _aplicarCatalogoDefinitivo(int? idDefinitivo) {
    if (!mounted) return;

    // O ID pode ser o mesmo: durante a importação progressiva a tela
    // pode ter carregado apenas os primeiros lotes desse catálogo.
    // Ao concluir, reinicia a consulta para expor todo o conteúdo.
    setState(() {
      _versaoConsulta++;
      catalogoIdAtual = idDefinitivo;
      itens.clear();
      pagina = 0;
      totalItens = 0;
      _cursores..clear()..add(0);
      temMais = idDefinitivo != null;
      carregando = false;
      erro = null;
    });

    if (idDefinitivo != null) {
      carregarItens();
    }
  }

  /// Cada consulta recebe uma versão.
  /// Resultados antigos são descartados quando uma nova
  /// pesquisa ou atualização começa.
  Future<void> carregarItens({bool reiniciar = false}) async {
    if (!mounted) return;

    if (reiniciar) {
      _versaoConsulta++;

      setState(() {
        itens.clear();
        pagina = 0;
        totalItens = 0;
        _cursores..clear()..add(0);
        temMais = true;
        erro = null;
      });
    }

    if (carregando && !reiniciar) return;

    final id = catalogoIdAtual;

    if (id == null) {
      setState(() {
        itens.clear();
        temMais = false;
        carregando = false;
      });
      return;
    }

    final versaoConsulta = _versaoConsulta;

    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      if (reiniciar || totalItens == 0) {
        final total = await banco.contarItensCatalogoFiltrado(
          catalogoId: id,
          provedorId: 'padrao',
          tipo: widget.tipo,
          pesquisa: pesquisa.isEmpty ? null : pesquisa,
        );
        if (!mounted || versaoConsulta != _versaoConsulta) return;
        totalItens = total;
      }
      final cursor = pagina < _cursores.length ? _cursores[pagina] : null;
      if (cursor == null) {
        if (mounted && versaoConsulta == _versaoConsulta) {
          setState(() => carregando = false);
        }
        return;
      }
      final novosItens = await banco.buscarProximaPaginaCatalogo(
        catalogoId: id,
        ultimoId: cursor,
        provedorId: 'padrao',
        tipo: widget.tipo,
        pesquisa: pesquisa.isEmpty ? null : pesquisa,
        limite: tamanhoPagina,
      );

      if (!mounted || versaoConsulta != _versaoConsulta) {
        return;
      }

      setState(() {
        itens..clear()..addAll(novosItens);
        if (novosItens.length == tamanhoPagina) {
          final proximoCursor = novosItens.last['id'] as int;
          if (_cursores.length == pagina + 1) {
            _cursores.add(proximoCursor);
          } else if (_cursores.length > pagina + 1) {
            _cursores[pagina + 1] = proximoCursor;
          }
        }
        temMais = (pagina + 1) * tamanhoPagina < totalItens;
        carregando = false;
      });
    } catch (e) {
      if (!mounted || versaoConsulta != _versaoConsulta) {
        return;
      }

      setState(() {
        erro = 'Não foi possível carregar o catálogo: $e';
        carregando = false;
      });
    }
  }

  Future<void> _carregarFavoritos() async {
    try {
      final urls = await banco.obterUrlsFavoritas();
      if (!mounted) return;
      setState(() {
        _urlsFavoritas
          ..clear()
          ..addAll(urls);
      });
    } catch (_) {
      // A falha na consulta de favoritos não bloqueia o catálogo.
    }
  }

  Future<void> _alternarFavorito(Map<String, Object?> item) async {
    final url = item['url']?.toString() ?? '';
    if (url.isEmpty) return;
    final nome = item['nome']?.toString() ?? 'Conteúdo';
    final novoEstado = await banco.alternarFavorito(
      url: url,
      nome: nome,
      tipo: widget.tipo,
    );
    if (!mounted) return;
    setState(() {
      if (novoEstado) {
        _urlsFavoritas.add(url);
      } else {
        _urlsFavoritas.remove(url);
      }
    });
  }

  void pesquisar() {
    pesquisa = pesquisaController.text.trim();
    carregarItens(reiniciar: true);
  }

  void _paginaAnterior() {
    if (pagina <= 0 || carregando) return;
    setState(() => pagina--);
    carregarItens();
  }

  void _proximaPagina() {
    if (!temMais || carregando) return;
    setState(() => pagina++);
    carregarItens();
  }

  IconData _iconeTipo() {
    switch (widget.tipo) {
      case 'canal':
        return Icons.live_tv;
      case 'radio':
        return Icons.radio;
      case 'filme':
        return Icons.movie;
      case 'serie':
        return Icons.video_library;
      case 'naoClassificado':
        return Icons.help_outline;
      default:
        return Icons.play_circle_outline;
    }
  }

  Future<void> _abrirItem(Map<String, Object?> item) async {
    final grupo = item['grupo']?.toString().toLowerCase() ?? '';
    final restrito = ['adult', 'xxx', '18+', 'erotico', 'erótico']
        .any(grupo.contains);
    if (restrito && !await _validarPinParental()) return;

    final nome = item['nome']?.toString() ?? 'Conteúdo';
    final url = item['url']?.toString().trim() ?? '';
    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(
            'Endereço de reprodução não encontrado.',
          )),
        );
      }
      return;
    }

    if (widget.tipo == 'filme' || widget.tipo == 'serie') {
      await abrirDetalhes(item);
      return;
    }

    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => PlayerPage(
        titulo: nome,
        url: url,
        tipo: widget.tipo,
        fila: (widget.tipo == 'canal' || widget.tipo == 'radio')
            ? List<Map<String, Object?>>.from(itens)
            : const [],
        indiceInicial: itens.indexOf(item),
        httpHeaders: _cabecalhosReproducao(item),
      ),
    ));
  }

  Future<bool> _validarPinParental() async {
    const armazenamento = FlutterSecureStorage();
    final pinSalvo = await armazenamento.read(
          key: 'mundo_play_pin_parental',
        ) ??
        '0000';
    final informado = await showDialog<String>(
      context: context,
      builder: (context) => const _DialogoPinNumerico(),
    );
    if (informado != null && informado != pinSalvo && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN parental incorreto.')),
      );
    }
    return informado != null && informado == pinSalvo;
  }

  Future<void> abrirDetalhes(Map<String, Object?> item) async {
    final nome = item['nome']?.toString() ?? 'Conteúdo';
    final url = item['url']?.toString() ?? '';
    final grupo = item['grupo']?.toString() ?? '';
    final atributos = <String, String>{};
    try {
      final bruto = jsonDecode(item['atributos']?.toString() ?? '{}');
      if (bruto is Map) {
        bruto.forEach((chave, valor) {
          if (valor != null) atributos[chave.toString()] = valor.toString();
        });
      }
    } catch (_) {
      // Metadados opcionais não podem bloquear a tela de detalhes.
    }
    final logo = atributos['cover_big'] ??
        atributos['cover'] ??
        atributos['poster'] ??
        atributos['stream_icon'] ??
        atributos['tvg-logo'] ??
        atributos['logo'] ??
        '';
    final descricao = atributos['description'] ?? atributos['plot'] ?? '';
    final ano = atributos['year'] ?? atributos['release-year'] ?? '';
    final genero = atributos['genre'] ?? '';

    if (widget.tipo == 'filme') {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: painel,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (logo.isNotEmpty)
                  Center(
                    child: Image.network(
                      logo,
                      height: 180,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.movie, color: verde, size: 42,
                      ),
                    ),
                  )
                else
                  const Icon(Icons.movie, color: verde, size: 42),
                const SizedBox(height: 12),
                Text(nome, style: const TextStyle(
                  color: Colors.white, fontSize: 20,
                  fontWeight: FontWeight.bold,
                )),
                if (grupo.isNotEmpty)
                  Text(grupo, style: const TextStyle(color: Colors.white60)),
                if (ano.isNotEmpty || genero.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text([ano, genero].where((valor) => valor.isNotEmpty).join(' • '),
                    style: const TextStyle(color: Colors.white60)),
                ],
                if (descricao.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(descricao, style: const TextStyle(color: Colors.white70)),
                ],
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(context, MaterialPageRoute(
                      builder: (_) => PlayerPage(
                        titulo: nome,
                        url: url,
                        tipo: 'filme',
                        httpHeaders: _cabecalhosReproducao(item),
                      ),
                    ));
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Reproduzir filme'),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }

    final base = nome
        .replaceAll(RegExp('S[0-9]{1,2}[ ._-]*E[P]?[ ]*[0-9]{1,3}', caseSensitive: false), '')
        .replaceAll(RegExp('T[0-9]{1,2}[ ._-]*E[P]?[ ]*[0-9]{1,3}', caseSensitive: false), '')
        .replaceAll(RegExp('[0-9]{1,2}[ ]*[xX][ ]*[0-9]{1,3}'), '')
        .replaceAll(RegExp('(temporada|season|temp)[ ]*[0-9]{1,2}[ ]*(episodio|episode|ep)[ ]*[0-9]{1,3}', caseSensitive: false), '')
        .trim();
    final episodios = await banco.buscarEpisodiosSerie(
      catalogoId: catalogoIdAtual!,
      tituloBase: base,
    );
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: painel,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text(base.isEmpty ? nome : base,
                  style: const TextStyle(
                    color: Colors.white, fontSize: 20,
                    fontWeight: FontWeight.bold,
                  )),
              ),
              Expanded(
                child: episodios.isEmpty
                    ? const Center(child: Text(
                        'Nenhum episódio relacionado foi encontrado.',
                        style: TextStyle(color: Colors.white70)))
                    : ListView.builder(
                        itemCount: episodios.length,
                        itemBuilder: (context, index) {
                          final episodio = episodios[index];
                          final titulo = episodio['nome']?.toString() ?? 'Episódio';
                          final endereco = episodio['url']?.toString() ?? '';
                          final temporada = episodio['temporada']?.toString() ?? '';
                          final numero = episodio['episodio']?.toString() ?? '';
                          return ListTile(
                            leading: const Icon(Icons.play_circle_outline,
                                color: verde),
                            title: Text(titulo,
                                style: const TextStyle(color: Colors.white)),
                            subtitle: Text([
                              if (temporada.isNotEmpty) 'Temporada $temporada',
                              if (numero.isNotEmpty) 'Episódio $numero',
                            ].join(' • '),
                              style: const TextStyle(color: Colors.white60)),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(context, MaterialPageRoute(
                                builder: (_) => PlayerPage(
                                  titulo: titulo,
                                  url: endereco,
                                  tipo: 'serie',
                                  fila: episodios,
                                  indiceInicial: index,
                                  httpHeaders: _cabecalhosReproducao(episodio),
                                ),
                              ));
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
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
          _iconeTipo(),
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
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: _urlsFavoritas.contains(item['url']?.toString())
                  ? 'Remover dos favoritos'
                  : 'Adicionar aos favoritos',
              onPressed: () => _alternarFavorito(item),
              icon: Icon(
                _urlsFavoritas.contains(item['url']?.toString())
                    ? Icons.favorite
                    : Icons.favorite_border,
                color: _urlsFavoritas.contains(item['url']?.toString())
                    ? Colors.pinkAccent
                    : Colors.white54,
              ),
            ),
            const Icon(Icons.play_circle_outline, color: Colors.white54),
          ],
        ),
        onTap: () => unawaited(_abrirItem(item)),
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
        title: Text('${widget.titulo} • $totalItens'),
        actions: [
          IconButton(
            tooltip: 'Atualizar lista',
            onPressed: () {
              carregarItens(reiniciar: true);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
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
                            onPressed: () {
                              carregarItens(reiniciar: true);
                            },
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
                              'Nenhum conteúdo encontrado. '
                              'Atualize a lista para verificar novos itens.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white54,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: itens.length + 1,
                            itemBuilder: (context, index) {
                              if (index < itens.length) {
                                return construirItem(itens[index]);
                              }
                              final totalPaginas =
                                  (totalItens / tamanhoPagina).ceil();
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16, horizontal: 8,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    OutlinedButton(
                                      onPressed: pagina > 0 && !carregando
                                          ? _paginaAnterior
                                          : null,
                                      child: const Text('Anterior'),
                                    ),
                                    Text(
                                      'Página ' + (pagina + 1).toString() +
                                          ' de ' + (totalPaginas == 0 ? 1 : totalPaginas).toString(),
                                      style: const TextStyle(color: Colors.white70),
                                    ),
                                    ElevatedButton(
                                      onPressed: temMais && !carregando
                                          ? _proximaPagina
                                          : null,
                                      child: const Text('Próxima'),
                                    ),
                                  ],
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

/// Lista de favoritos ou histórico, sempre consultando o catálogo ativo.
class ListaUsuarioPage extends StatefulWidget {
  final bool historico;

  const ListaUsuarioPage({super.key, required this.historico});

  @override
  State<ListaUsuarioPage> createState() => _ListaUsuarioPageState();
}

class _ListaUsuarioPageState extends State<ListaUsuarioPage> {
  final BancoDados _banco = BancoDados();
  late Future<List<Map<String, Object?>>> _itens;

  @override
  void initState() {
    super.initState();
    _itens = _carregar();
  }

  Future<List<Map<String, Object?>>> _carregar() {
    return widget.historico
        ? _banco.listarHistorico()
        : _banco.listarFavoritos();
  }

  Future<void> _atualizar() async {
    setState(() {
      _itens = _carregar();
    });
  }

  Future<void> _abrirItem(Map<String, Object?> item) async {
    final grupo = item['grupo']?.toString().toLowerCase() ?? '';
    final restrito = ['adult', 'xxx', '18+', 'erotico', 'erótico']
        .any((termo) => grupo.contains(termo));
    if (restrito) {
      const armazenamento = FlutterSecureStorage();
      final pinSalvo = await armazenamento.read(
            key: 'mundo_play_pin_parental',
          ) ??
          '0000';
      final informado = await showDialog<String>(
        context: context,
        builder: (context) => const _DialogoPinNumerico(),
      );
      if (informado == null || informado != pinSalvo) return;
    }

    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => PlayerPage(
        titulo: item['nome']?.toString() ?? 'Conteúdo',
        url: item['url']?.toString() ?? '',
        tipo: item['tipo']?.toString() ?? 'canal',
        httpHeaders: _cabecalhosReproducao(item),
      ),
    ));
  }

  Future<void> _removerFavorito(Map<String, Object?> item) async {
    await _banco.alternarFavorito(
      url: item['url']?.toString() ?? '',
      nome: item['nome']?.toString() ?? 'Conteúdo',
      tipo: item['tipo']?.toString() ?? 'canal',
    );
    await _atualizar();
  }

  @override
  void dispose() {
    _banco.fechar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090914),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090914),
        foregroundColor: Colors.white,
        title: Text(widget.historico ? 'Histórico' : 'Favoritos'),
        actions: [
          IconButton(
            onPressed: _atualizar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _itens,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Text('Não foi possível carregar esta lista.',
                  style: TextStyle(color: Colors.white70)),
            );
          }
          final itens = snapshot.data ?? const [];
          if (itens.isEmpty) {
            return Center(
              child: Text(
                widget.historico
                    ? 'Nenhum conteúdo reproduzido ainda.'
                    : 'Você ainda não adicionou favoritos.',
                style: const TextStyle(color: Colors.white60),
              ),
            );
          }
          return ListView.builder(
            itemCount: itens.length,
            itemBuilder: (context, index) {
              final item = itens[index];
              final nome = item['nome']?.toString() ?? 'Conteúdo';
              final tipo = item['tipo']?.toString() ?? 'canal';
              return ListTile(
                leading: Icon(
                  tipo == 'filme'
                      ? Icons.movie
                      : tipo == 'serie'
                          ? Icons.video_library
                          : tipo == 'radio'
                              ? Icons.radio
                              : Icons.live_tv,
                  color: const Color(0xFF00E5A0),
                ),
                title: Text(nome,
                    style: const TextStyle(color: Colors.white)),
                subtitle: widget.historico
                    ? Text(
                        'Reproduções: ${item['reproducoes'] ?? 1}',
                        style: const TextStyle(color: Colors.white54),
                      )
                    : null,
                trailing: widget.historico
                    ? null
                    : IconButton(
                        tooltip: 'Remover favorito',
                        onPressed: () => _removerFavorito(item),
                        icon: const Icon(Icons.favorite,
                            color: Colors.pinkAccent),
                      ),
                onTap: () => unawaited(_abrirItem(item)),
              );
            },
          );
        },
      ),
    );
  }
}

class _DialogoPinNumerico extends StatefulWidget {
  const _DialogoPinNumerico();

  @override
  State<_DialogoPinNumerico> createState() => _DialogoPinNumericoState();
}

class _DialogoPinNumericoState extends State<_DialogoPinNumerico> {
  String _valor = '';

  @override
  Widget build(BuildContext context) {
    const painel = Color(0xFF151529);
    const roxo = Color(0xFF793BFF);
    const verde = Color(0xFF00E5A0);
    return AlertDialog(
      backgroundColor: painel,
      title: const Text('Controle parental', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(4, (i) => Container(
                width: 42,
                height: 50,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF090914),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: i < _valor.length ? roxo : Colors.white30),
                ),
                child: Text(i < _valor.length ? '●' : '',
                  style: const TextStyle(color: verde, fontSize: 17)),
              )),
            ),
            const SizedBox(height: 14),
            Row(
              children: List.generate(10, (i) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      onPressed: _valor.length == 4 ? null : () => setState(() => _valor += '$i'),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                      ),
                      child: Text('$i', style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ),
              )),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: _valor.isEmpty ? null : () => setState(() => _valor = ''),
                  child: const Text('Limpar'),
                ),
                TextButton(
                  onPressed: _valor.isEmpty ? null : () => setState(() => _valor = _valor.substring(0, _valor.length - 1)),
                  child: const Text('Apagar'),
                ),
                const Spacer(),
                const Text('Código pin padrão: 0000',
                  style: TextStyle(color: Colors.white54, fontSize: 9)),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ElevatedButton(
          onPressed: _valor.length == 4 ? () => Navigator.pop(context, _valor) : null,
          style: ElevatedButton.styleFrom(backgroundColor: roxo),
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}

/// Configura o PIN parental e permite limpar os dados de interação.
class ConfiguracoesPage extends StatefulWidget {
  const ConfiguracoesPage({super.key});

  @override
  State<ConfiguracoesPage> createState() => _ConfiguracoesPageState();
}

class _ConfiguracoesPageState extends State<ConfiguracoesPage> {
  static const _armazenamento = FlutterSecureStorage();
  static const _chavePin = 'mundo_play_pin_parental';
  static const _fundo = Color(0xFF090914);
  static const _painel = Color(0xFF151529);
  static const _roxo = Color(0xFF793BFF);
  static const _verde = Color(0xFF00E5A0);

  final _banco = BancoDados();
  String _pinDigitado = '';
  bool _possuiPin = false;
  bool _carregando = true;
  bool _limpando = false;
  Map<String, Object?> _diagnostico = {};

  @override
  void initState() {
    super.initState();
    _verificarPin();
    _carregarDiagnostico();
  }

  Future<void> _carregarDiagnostico() async {
    try {
      final resumo = await _banco.obterDiagnosticoCatalogoAtivo();
      if (!mounted) return;
      setState(() => _diagnostico = resumo);
    } catch (_) {
      // A ausência de diagnóstico não bloqueia as configurações.
    }
  }

  String _numero(Object? valor) =>
      (valor as num?)?.toInt().toString() ?? '0';

  Widget _painelDiagnostico() {
    if (_diagnostico.isEmpty) {
      return const Text(
        'Ainda não existe relatório de importação para o catálogo ativo.',
        style: TextStyle(color: Colors.white54, fontSize: 12),
      );
    }
    final tiposBrutos = _diagnostico['por_tipo'];
    final tipos = tiposBrutos is Map
        ? Map<String, Object?>.from(tiposBrutos)
        : <String, Object?>{};
    final linhas = <String, Object?>{
      'Canais': tipos['canal'],
      'Rádios': tipos['radio'],
      'Filmes': tipos['filme'],
      'Séries': tipos['serie'],
      'Não classificados': tipos['naoClassificado'],
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _painel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_diagnostico.containsKey('extinf_encontrados')) ...[
            _linhaDiagnostico('Entradas EXTINF recebidas', _diagnostico['extinf_encontrados']),
            _linhaDiagnostico('Registros válidos analisados', _diagnostico['registros_validos']),
            _linhaDiagnostico('Registros inválidos/incompletos', _diagnostico['registros_invalidos_ou_incompletos']),
            _linhaDiagnostico('URLs duplicadas', _diagnostico['urls_duplicadas']),
            _linhaDiagnostico('Novos registros gravados', _diagnostico['novos_registros_sqlite']),
          ] else
            const Text(
              'Catálogo antigo: métricas da transferência não foram registradas na época da importação.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          _linhaDiagnostico('Total confirmado no SQLite', _diagnostico['total_sqlite']),
          const Divider(color: Colors.white12),
          for (final entrada in linhas.entries)
            _linhaDiagnostico(entrada.key, entrada.value),
          if (_numero(tipos['naoClassificado']) != '0')
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _abrirNaoClassificados,
                icon: const Icon(Icons.folder_open),
                label: const Text('Consultar conteúdos sem categoria'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _linhaDiagnostico(String titulo, Object? valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(titulo, style: const TextStyle(color: Colors.white70, fontSize: 12))),
          Text(_numero(valor), style: const TextStyle(color: _verde, fontSize: 12, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Future<void> _abrirNaoClassificados() async {
    final id = await _banco.obterCatalogoAtivoId();
    if (!mounted || id == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogoPage(
          titulo: 'Outros conteúdos',
          tipo: 'naoClassificado',
          catalogoId: id,
          catalogoDefinitivo: Future<int?>.value(id),
        ),
      ),
    );
  }

  Future<void> _verificarPin() async {
    try {
      var salvo = await _armazenamento.read(key: _chavePin);
      if (salvo == null || salvo.isEmpty) {
        // PIN inicial solicitado para a primeira utilização.
        salvo = '0000';
        await _armazenamento.write(key: _chavePin, value: salvo);
      }
      if (!mounted) return;
      setState(() {
        _possuiPin = salvo != null && salvo.isNotEmpty;
        _carregando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _carregando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível acessar o armazenamento seguro do PIN.')),
      );
    }
  }

  void _adicionarDigito(String digito) {
    if (_pinDigitado.length >= 4) return;
    setState(() => _pinDigitado += digito);
  }

  void _apagarDigito() {
    if (_pinDigitado.isEmpty) return;
    setState(() => _pinDigitado = _pinDigitado.substring(0, _pinDigitado.length - 1));
  }

  Future<void> _salvarPin() async {
    if (_pinDigitado.length != 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Digite os quatro números do PIN.')),
      );
      return;
    }
    try {
      await _armazenamento.write(key: _chavePin, value: _pinDigitado);
      if (!mounted) return;
      setState(() => _pinDigitado = '');
      await _verificarPin();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN parental salvo com segurança.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar o PIN.')),
      );
    }
  }

  Future<bool> _confirmarLimpeza(String titulo, String mensagem) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _painel,
        title: Text(titulo, style: const TextStyle(color: Colors.white)),
        content: Text(mensagem, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _roxo),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    return confirmado == true;
  }

  Future<void> _limparItem({
    required String titulo,
    required Future<int> Function() executar,
  }) async {
    if (_limpando) return;
    final confirmado = await _confirmarLimpeza(
      'Limpar $titulo?',
      titulo == 'Limpar tudo'
          ? 'Esta ação remove todos os favoritos e todo o histórico. A playlist e os conteúdos importados serão preservados.'
          : 'Esta ação remove somente os registros de $titulo. A playlist e os conteúdos importados serão preservados.',
    );
    if (!confirmado || !mounted) return;

    setState(() => _limpando = true);
    try {
      final quantidade = await executar();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$titulo: $quantidade registro(s) removido(s).')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível limpar $titulo.')),
      );
    } finally {
      if (mounted) setState(() => _limpando = false);
    }
  }

  Widget _quadradosPin() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(4, (indice) {
        final preenchido = indice < _pinDigitado.length;
        return Container(
          width: 48,
          height: 56,
          margin: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _fundo,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: preenchido ? _roxo : Colors.white30,
              width: 1.5,
            ),
          ),
          child: Text(
            preenchido ? '●' : '',
            style: const TextStyle(color: _verde, fontSize: 18),
          ),
        );
      }),
    );
  }

  Widget _tecladoNumerico() {
    return Row(
      children: List.generate(10, (indice) {
        final digito = indice.toString();
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: _pinDigitado.length < 4 ? () => _adicionarDigito(digito) : null,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  backgroundColor: _painel,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                ),
                child: Text(digito, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _linhaLimpeza(String titulo, Future<int> Function() executar) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: _painel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(titulo, style: const TextStyle(color: Colors.white, fontSize: 13)),
          ),
          SizedBox(
            height: 36,
            child: OutlinedButton(
              onPressed: _limpando ? null : () => _limparItem(titulo: titulo, executar: executar),
              style: OutlinedButton.styleFrom(
                foregroundColor: _verde,
                side: const BorderSide(color: _verde),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              child: const Text('Limpar'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fundo,
      appBar: AppBar(
        backgroundColor: _fundo,
        foregroundColor: Colors.white,
        title: const Text('Configurações'),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator(color: _verde))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'CONTROLE PARENTAL',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
                const SizedBox(height: 8),
                Text(
                  _possuiPin ? 'PIN parental configurado.' : 'Não foi possível confirmar o PIN parental.',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 16),
                _quadradosPin(),
                const SizedBox(height: 12),
                _tecladoNumerico(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    TextButton(
                      onPressed: _pinDigitado.isEmpty ? null : () => setState(() => _pinDigitado = ''),
                      child: const Text('Limpar'),
                    ),
                    TextButton(
                      onPressed: _pinDigitado.isEmpty ? null : _apagarDigito,
                      child: const Text('Apagar'),
                    ),
                    const Spacer(),
                    ElevatedButton(
                      onPressed: _salvarPin,
                      style: ElevatedButton.styleFrom(backgroundColor: _roxo, foregroundColor: Colors.white),
                      child: const Text('Salvar PIN'),
                    ),
                  ],
                ),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Código pin padrão: 0000',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(color: Colors.white12),
                const SizedBox(height: 12),
                const Text(
                  'INTEGRIDADE DO CATÁLOGO',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
                const SizedBox(height: 8),
                _painelDiagnostico(),
                const SizedBox(height: 20),
                const Text(
                  'GERENCIAR CATEGORIAS',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
                const SizedBox(height: 8),
                _linhaLimpeza('Canais favoritos', () => _banco.limparFavoritosTipo(tipo: 'canal')),
                _linhaLimpeza('Filmes favoritos', () => _banco.limparFavoritosTipo(tipo: 'filme')),
                _linhaLimpeza('Séries favoritas', () => _banco.limparFavoritosTipo(tipo: 'serie')),
                _linhaLimpeza('Filmes assistidos', () => _banco.limparHistoricoTipo(tipo: 'filme')),
                _linhaLimpeza('Séries assistidas', () => _banco.limparHistoricoTipo(tipo: 'serie')),
                const SizedBox(height: 12),
                const Text(
                  'LIMPAR ARMAZENAMENTO',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
                const SizedBox(height: 8),
                _linhaLimpeza('Limpar tudo', () => _banco.limparDadosUsuario()),
                const Text(
                  'Limpar tudo remove favoritos e histórico. A playlist importada permanece salva.',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
    );
  }
}