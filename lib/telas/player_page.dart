import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../banco_dados.dart';

class PlayerPage extends StatefulWidget {
  final String titulo;
  final String url;
  final String tipo;
  final List<Map<String, Object?>> fila;
  final int indiceInicial;
  final Map<String, String> httpHeaders;

  const PlayerPage({
    super.key,
    required this.titulo,
    required this.url,
    this.tipo = 'canal',
    this.fila = const [],
    this.indiceInicial = 0,
    this.httpHeaders = const {},
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  VideoPlayerController? _controller;
  final BancoDados _banco = BancoDados();
  late String _urlAtual;
  late String _tituloAtual;
  late int _indiceFila;
  late Map<String, String> _cabecalhosAtuais;
  bool _avancandoFila = false;

  bool _carregando = true;
  bool _telaCheia = false;
  bool _alterandoTelaCheia = false;
  bool _controlesVisiveis = true;
  Timer? _timerOcultarControles;

  String? _erro;

  int _tentativa = 0;

  double? _posicaoEmEdicao;

  static const Color verde = Color(0xFF00E5A0);

  @override
  void initState() {
    super.initState();
    _urlAtual = widget.url;
    _tituloAtual = widget.titulo;
    _indiceFila = widget.indiceInicial;
    _cabecalhosAtuais = Map<String, String>.from(widget.httpHeaders);
    _iniciarPlayer();
  }

  @override
  void didUpdateWidget(covariant PlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.url != widget.url || oldWidget.titulo != widget.titulo) {
      _urlAtual = widget.url;
      _tituloAtual = widget.titulo;
      _indiceFila = widget.indiceInicial;
      _cabecalhosAtuais = Map<String, String>.from(widget.httpHeaders);
      _posicaoEmEdicao = null;
      _iniciarPlayer();
    }
  }

  Map<String, String> _extrairCabecalhos(String atributosJson) {
    final resultado = <String, String>{};
    try {
      final dados = jsonDecode(atributosJson);
      if (dados is! Map) return resultado;
      for (final entrada in dados.entries) {
        final chave = entrada.key.toString().trim().toLowerCase();
        final valor = entrada.value?.toString().trim() ?? '';
        if (valor.isEmpty) continue;
        final nome = chave.startsWith('http-')
            ? chave.substring(5)
            : chave;
        final partes = nome.split(RegExp(r'[-_]+'));
        final cabecalho = partes
            .map((parte) => parte.isEmpty
                ? ''
                : '${parte[0].toUpperCase()}${parte.substring(1)}')
            .join('-');
        if (cabecalho.isNotEmpty &&
            (chave.startsWith('http-') ||
                const {'user-agent', 'referer', 'referrer', 'origin',
                  'cookie', 'authorization'}.contains(chave))) {
          resultado[cabecalho == 'Referrer' ? 'Referer' : cabecalho] = valor;
        }
      }
    } catch (_) {
      // Metadados de cabeçalho inválidos não bloqueiam o player.
    }
    return resultado;
  }

  Future<void> _iniciarPlayer() async {
    final tentativaAtual = ++_tentativa;

    final anterior = _controller;
    _controller = null;

    if (anterior != null) {
      anterior.removeListener(_atualizarEstado);
      await anterior.dispose();
    }

    if (!mounted || tentativaAtual != _tentativa) return;

    setState(() {
      _carregando = true;
      _erro = null;
      _posicaoEmEdicao = null;
    });

    VideoPlayerController? novoController;

    try {
      final uri = Uri.tryParse(_urlAtual.trim());

      if (uri == null ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw Exception('Endereço de vídeo inválido.');
      }

      novoController = VideoPlayerController.networkUrl(
        uri,
        httpHeaders: _cabecalhosAtuais,
      );

      _controller = novoController;
      novoController.addListener(_atualizarEstado);

      await novoController.initialize();

      if (!mounted || tentativaAtual != _tentativa) return;

      await novoController.play();

      if (!mounted || tentativaAtual != _tentativa) return;

      unawaited(_registrarHistorico());

      _avancandoFila = false;
      setState(() {
        _carregando = false;
        _erro = null;
      });
    } catch (e) {
      if (novoController != null &&
          identical(_controller, novoController)) {
        novoController.removeListener(_atualizarEstado);
        _controller = null;
        unawaited(novoController.dispose());
      }

      if (!mounted || tentativaAtual != _tentativa) return;

      _avancandoFila = false;
      setState(() {
        _carregando = false;
        _erro = 'Não foi possível reproduzir este conteúdo.\n$e';
      });
    }
  }

  Future<void> _registrarHistorico() async {
    try {
      await _banco.registrarReproducao(
        url: _urlAtual,
        nome: _tituloAtual,
        tipo: widget.tipo,
      );
    } catch (_) {
      // Falha de histórico nunca pode interromper a reprodução.
    }
  }

  void _atualizarEstado() {
    if (!mounted) return;

    final controller = _controller;

    if (controller == null) return;

    final valor = controller.value;

    // Avanço automático só é válido para episódios de séries.
    if (widget.tipo == 'serie' &&
        valor.isCompleted &&
        !_avancandoFila &&
        _indiceFila + 1 < widget.fila.length) {
      unawaited(_reproduzirProximoEpisodio());
      return;
    }

    if (valor.hasError && _erro == null) {
      setState(() {
        _erro = valor.errorDescription ??
            'Erro durante a reprodução.';
        _carregando = false;
      });
    }
  }

  Future<void> _reproduzirProximoEpisodio() async {
    if (_avancandoFila || _indiceFila + 1 >= widget.fila.length) return;
    _avancandoFila = true;
    _indiceFila++;
    final proximo = widget.fila[_indiceFila];
    _tituloAtual = proximo['nome']?.toString() ?? 'Próximo episódio';
    _cabecalhosAtuais = _extrairCabecalhos(
      proximo['atributos']?.toString() ?? '{}',
    );
    _urlAtual = proximo['url']?.toString() ?? '';
    _posicaoEmEdicao = null;
    await _iniciarPlayer();
  }

  Future<void> _mudarFila(int direcao) async {
    final proximoIndice = _indiceFila + direcao;
    if (_avancandoFila ||
        proximoIndice < 0 ||
        proximoIndice >= widget.fila.length) {
      return;
    }
    _avancandoFila = true;
    _indiceFila = proximoIndice;
    final proximo = widget.fila[_indiceFila];
    _tituloAtual = proximo['nome']?.toString() ?? 'Conteúdo';
    _cabecalhosAtuais = _extrairCabecalhos(
      proximo['atributos']?.toString() ?? '{}',
    );
    _urlAtual = proximo['url']?.toString() ?? '';
    _posicaoEmEdicao = null;
    await _iniciarPlayer();
  }

  Future<void> _alternarReproducao() async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.hasError) {
      return;
    }

    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _erro = 'Não foi possível controlar a reprodução.\n$e';
      });
    }
  }

  Future<void> _avancar(int segundos) async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    final valor = controller.value;

    if (valor.duration <= Duration.zero) return;

    final destino =
        valor.position + Duration(seconds: segundos);

    final limitado = destino < Duration.zero
        ? Duration.zero
        : destino > valor.duration
            ? valor.duration
            : destino;

    try {
      await controller.seekTo(limitado);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _erro = 'Não foi possível alterar a posição do vídeo.';
      });
    }
  }

  Future<void> _definirTelaCheia(bool ativar) async {
    if (_alterandoTelaCheia || _telaCheia == ativar) return;

    _alterandoTelaCheia = true;

    try {
      if (ativar) {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );

        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.edgeToEdge,
        );

        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }

      if (!mounted) return;

      setState(() {
        _telaCheia = ativar;
        _controlesVisiveis = true;
      });
      if (ativar) {
        _agendarOcultacaoControles();
      } else {
        _timerOcultarControles?.cancel();
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _erro = 'Não foi possível alterar o modo de tela.';
      });
    } finally {
      _alterandoTelaCheia = false;
    }
  }

  Future<void> _alternarTelaCheia() async {
    await _definirTelaCheia(!_telaCheia);
  }

  void _agendarOcultacaoControles() {
    _timerOcultarControles?.cancel();
    if (!_telaCheia) return;
    _timerOcultarControles = Timer(const Duration(seconds: 4), () {
      if (!mounted || !_telaCheia || !_controlesVisiveis) return;
      setState(() => _controlesVisiveis = false);
    });
  }

  void _mostrarControles() {
    if (!_telaCheia) return;
    if (!_controlesVisiveis) {
      setState(() => _controlesVisiveis = true);
    }
    _agendarOcultacaoControles();
  }

  void _alternarControles() {
    if (!_telaCheia) return;
    if (_controlesVisiveis) {
      _timerOcultarControles?.cancel();
      setState(() => _controlesVisiveis = false);
    } else {
      _mostrarControles();
    }
  }

  String _formatarTempo(Duration tempo) {
    final horas = tempo.inHours;
    final minutos = tempo.inMinutes.remainder(60);
    final segundos = tempo.inSeconds.remainder(60);

    if (horas > 0) {
      return '${horas.toString().padLeft(2, '0')}:'
          '${minutos.toString().padLeft(2, '0')}:'
          '${segundos.toString().padLeft(2, '0')}';
    }

    return '${minutos.toString().padLeft(2, '0')}:'
        '${segundos.toString().padLeft(2, '0')}';
  }

  Widget _construirControles(
    VideoPlayerController controller,
  ) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, valor, child) {
        final duracao = valor.duration;
        final posicao = valor.position;

        final aoVivo = duracao <= Duration.zero;

        final duracaoMs = duracao.inMilliseconds;

        final posicaoAtual = _posicaoEmEdicao ??
            posicao.inMilliseconds
                .clamp(0, duracaoMs)
                .toDouble();

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          color: Colors.black.withValues(alpha: 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.fila.length > 1)
                    IconButton(
                      tooltip: 'Conteúdo anterior',
                      onPressed: _indiceFila > 0 ? () => _mudarFila(-1) : null,
                      icon: const Icon(Icons.skip_previous,
                          color: Colors.white, size: 30),
                    ),
                  IconButton(
                    tooltip: 'Voltar 10 segundos',
                    onPressed: aoVivo
                        ? null
                        : () => _avancar(-10),
                    icon: const Icon(
                      Icons.replay_10,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                  const SizedBox(width: 20),
                  IconButton(
                    tooltip: valor.isPlaying
                        ? 'Pausar'
                        : 'Reproduzir',
                    onPressed: _alternarReproducao,
                    icon: Icon(
                      valor.isPlaying
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                      color: verde,
                      size: 52,
                    ),
                  ),
                  const SizedBox(width: 20),
                  IconButton(
                    tooltip: 'Avançar 10 segundos',
                    onPressed: aoVivo
                        ? null
                        : () => _avancar(10),
                    icon: const Icon(
                      Icons.forward_10,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                  if (widget.fila.length > 1)
                    IconButton(
                      tooltip: 'Próximo conteúdo',
                      onPressed: _indiceFila + 1 < widget.fila.length
                          ? () => _mudarFila(1)
                          : null,
                      icon: const Icon(Icons.skip_next,
                          color: Colors.white, size: 30),
                    ),
                ],
              ),
              if (aoVivo)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'AO VIVO',
                    style: TextStyle(
                      color: verde,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else ...[
                Slider(
                  value: posicaoAtual,
                  min: 0,
                  max: duracaoMs.toDouble() > 0
                      ? duracaoMs.toDouble()
                      : 1,
                  activeColor: verde,
                  inactiveColor: Colors.white24,
                  onChanged: (novoValor) {
                    setState(() {
                      _posicaoEmEdicao = novoValor;
                    });
                  },
                  onChangeEnd: (novoValor) async {
                    _posicaoEmEdicao = null;

                    try {
                      await controller.seekTo(
                        Duration(
                          milliseconds: novoValor.toInt(),
                        ),
                      );
                    } catch (e) {
                      if (!mounted) return;

                      setState(() {
                        _erro =
                            'Não foi possível alterar a posição do vídeo.';
                      });
                    }

                    if (mounted) {
                      setState(() {});
                    }
                  },
                ),
                Row(
                  mainAxisAlignment:
                      MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatarTempo(
                        Duration(
                          milliseconds: posicaoAtual.toInt(),
                        ),
                      ),
                      style: const TextStyle(
                        color: Colors.white70,
                      ),
                    ),
                    Text(
                      _formatarTempo(duracao),
                      style: const TextStyle(
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: _telaCheia
                      ? 'Sair da tela cheia'
                      : 'Tela cheia',
                  onPressed: _alternarTelaCheia,
                  icon: Icon(
                    _telaCheia
                        ? Icons.fullscreen_exit
                        : Icons.fullscreen,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _tentativa++;
    _timerOcultarControles?.cancel();

    if (_telaCheia) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.edgeToEdge,
        ),
      );

      unawaited(
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    }

    final controller = _controller;
    _controller = null;

    if (controller != null) {
      controller.removeListener(_atualizarEstado);
      unawaited(controller.dispose());
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    final pronto = controller != null &&
        controller.value.isInitialized;

    return PopScope<Object?>(
      canPop: !_telaCheia,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _telaCheia) {
          unawaited(_definirTelaCheia(false));
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _telaCheia
            ? null
            : AppBar(
                backgroundColor: const Color(0xFF090914),
                foregroundColor: Colors.white,
                title: Text(
                  _tituloAtual,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        body: _carregando
            ? const Center(
                child: CircularProgressIndicator(color: verde),
              )
            : _erro != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: Colors.redAccent,
                            size: 52,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _erro!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 20),
                          ElevatedButton(
                            onPressed: _iniciarPlayer,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                : pronto
                    ? _telaCheia
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(color: Colors.black),
                              Center(
                                child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: SizedBox(
                                    width: controller.value.size.width > 0
                                        ? controller.value.size.width
                                        : 16,
                                    height: controller.value.size.height > 0
                                        ? controller.value.size.height
                                        : 9,
                                    child: VideoPlayer(controller),
                                  ),
                                ),
                              ),
                              Center(
                                child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: SizedBox(
                                    width: controller.value.size.width > 0
                                        ? controller.value.size.width
                                        : 16,
                                    height: controller.value.size.height > 0
                                        ? controller.value.size.height
                                        : 9,
                                    child: VideoPlayer(controller),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _alternarControles,
                                child: const ColoredBox(
                                  color: Colors.transparent,
                                  child: SizedBox.expand(),
                                ),
                              ),
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Listener(
                                  behavior: HitTestBehavior.translucent,
                                  onPointerDown: (_) => _mostrarControles(),
                                  child: AnimatedOpacity(
                                    opacity: _controlesVisiveis ? 1 : 0,
                                    duration: const Duration(milliseconds: 220),
                                    child: IgnorePointer(
                                      ignoring: !_controlesVisiveis,
                                      child: _construirControles(controller),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio:
                                        controller.value.aspectRatio > 0
                                            ? controller.value.aspectRatio
                                            : 16 / 9,
                                    child: VideoPlayer(controller),
                                  ),
                                ),
                              ),
                              _construirControles(controller),
                            ],
                          )
                    : const Center(
                        child: Text(
                          'Não foi possível iniciar o player.',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
      ),
    );
  }
}
