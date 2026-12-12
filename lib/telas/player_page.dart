
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

class PlayerPage extends StatefulWidget {
  final String titulo;
  final String url;

  const PlayerPage({
    super.key,
    required this.titulo,
    required this.url,
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  VideoPlayerController? _controller;

  bool _carregando = true;
  bool _telaCheia = false;
  String? _erro;

  int _tentativa = 0;

  static const Color verde = Color(0xFF00E5A0);

  @override
  void initState() {
    super.initState();
    _iniciarPlayer();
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
    });

    try {
      final uri = Uri.tryParse(widget.url);

      if (uri == null ||
          !uri.hasAuthority ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw Exception('Endereço de vídeo inválido.');
      }

      final novoController =
          VideoPlayerController.networkUrl(uri);

      _controller = novoController;
      novoController.addListener(_atualizarEstado);

      await novoController.initialize();

      if (!mounted || tentativaAtual != _tentativa) return;

      await novoController.play();

      if (!mounted || tentativaAtual != _tentativa) return;

      setState(() {
        _carregando = false;
      });
    } catch (e) {
      if (!mounted || tentativaAtual != _tentativa) return;

      setState(() {
        _carregando = false;
        _erro = 'Não foi possível reproduzir este conteúdo.\n$e';
      });
    }
  }

  void _atualizarEstado() {
    if (!mounted) return;

    final controller = _controller;
    if (controller == null) return;

    if (controller.value.hasError) {
      setState(() {
        _erro = controller.value.errorDescription ??
            'Erro durante a reprodução.';
        _carregando = false;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _alternarReproducao() async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      await controller.play();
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

    await controller.seekTo(limitado);
  }

  Future<void> _alternarTelaCheia() async {
    if (_telaCheia) {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
      );

      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.immersiveSticky,
      );

      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }

    if (!mounted) return;

    setState(() {
      _telaCheia = !_telaCheia;
    });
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
    final valor = controller.value;
    final duracao = valor.duration;
    final posicao = valor.position;

    final aoVivo = duracao <= Duration.zero;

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
              value: posicao.inMilliseconds
                  .clamp(0, duracao.inMilliseconds)
                  .toDouble(),
              min: 0,
              max: duracao.inMilliseconds.toDouble(),
              activeColor: verde,
              inactiveColor: Colors.white24,
              onChanged: (valor) {
                controller.seekTo(
                  Duration(milliseconds: valor.toInt()),
                );
              },
            ),
            Row(
              mainAxisAlignment:
                  MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatarTempo(posicao),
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
  }

  @override
  void dispose() {
    _tentativa++;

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

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _telaCheia
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF090914),
              foregroundColor: Colors.white,
              title: Text(
                widget.titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      body: Center(
        child: _carregando
            ? const CircularProgressIndicator(
                color: verde,
              )
            : _erro != null
                ? Padding(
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
                          style: const TextStyle(
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _iniciarPlayer,
                          child: const Text(
                            'Tentar novamente',
                          ),
                        ),
                      ],
                    ),
                  )
                : pronto
                    ? Column(
                        mainAxisAlignment:
                            MainAxisAlignment.center,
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
                    : const Text(
                        'Não foi possível iniciar o player.',
                        style: TextStyle(color: Colors.white),
                      ),
      ),
    );
  }
}
