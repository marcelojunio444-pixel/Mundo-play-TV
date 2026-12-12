
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum TipoDispositivo {
  celular,
  tablet,
  televisao,
  computador,
}

enum ClasseTela {
  compacta,
  intermediaria,
  ampla,
}

class AmbienteAplicativo extends InheritedWidget {
  final Size tamanho;
  final Orientation orientacao;
  final TargetPlatform plataforma;
  final TipoDispositivo dispositivo;
  final ClasseTela classeTela;
  final bool identificacaoTvConfirmada;

  const AmbienteAplicativo({
    super.key,
    required this.tamanho,
    required this.orientacao,
    required this.plataforma,
    required this.dispositivo,
    required this.classeTela,
    required this.identificacaoTvConfirmada,
    required super.child,
  });

  bool get ehCelular =>
      dispositivo == TipoDispositivo.celular;

  bool get ehTablet =>
      dispositivo == TipoDispositivo.tablet;

  bool get ehTelevisao =>
      dispositivo == TipoDispositivo.televisao;

  bool get ehComputador =>
      dispositivo == TipoDispositivo.computador;

  bool get estaEmPaisagem =>
      orientacao == Orientation.landscape;

  double get largura => tamanho.width;

  double get altura => tamanho.height;

  static AmbienteAplicativo of(BuildContext context) {
    final ambiente = context
        .dependOnInheritedWidgetOfExactType<
            AmbienteAplicativo>();

    assert(
      ambiente != null,
      'AmbienteAplicativo não foi integrado ao MaterialApp.',
    );

    return ambiente!;
  }

  static AmbienteAplicativo? maybeOf(
    BuildContext context,
  ) {
    return context
        .dependOnInheritedWidgetOfExactType<
            AmbienteAplicativo>();
  }

  @override
  bool updateShouldNotify(
    AmbienteAplicativo oldWidget,
  ) {
    return tamanho != oldWidget.tamanho ||
        orientacao != oldWidget.orientacao ||
        plataforma != oldWidget.plataforma ||
        dispositivo != oldWidget.dispositivo ||
        classeTela != oldWidget.classeTela ||
        identificacaoTvConfirmada !=
            oldWidget.identificacaoTvConfirmada;
  }
}

class NucleoResponsivo extends StatefulWidget {
  final Widget child;

  const NucleoResponsivo({
    super.key,
    required this.child,
  });

  @override
  State<NucleoResponsivo> createState() =>
      _NucleoResponsivoState();
}

class _NucleoResponsivoState
    extends State<NucleoResponsivo> {
  static const MethodChannel _canal =
      MethodChannel('mundo_play_tv/dispositivo');

  bool _ehTelevisao = false;
  bool _identificacaoConcluida = false;

  @override
  void initState() {
    super.initState();
    _detectarTelevisao();
  }

  Future<void> _detectarTelevisao() async {
    try {
      final resultado = await _canal.invokeMethod<bool>(
        'isTelevision',
      );

      if (!mounted) return;

      setState(() {
        _ehTelevisao = resultado ?? false;
        _identificacaoConcluida = true;
      });
    } on PlatformException {
      _finalizarIdentificacao();
    } on MissingPluginException {
      _finalizarIdentificacao();
    } catch (_) {
      _finalizarIdentificacao();
    }
  }

  void _finalizarIdentificacao() {
    if (!mounted) return;

    setState(() {
      _ehTelevisao = false;
      _identificacaoConcluida = true;
    });
  }

  TipoDispositivo _identificarDispositivo(
    TargetPlatform plataforma,
    Size tamanho,
  ) {
    if (_ehTelevisao) {
      return TipoDispositivo.televisao;
    }

    if (plataforma == TargetPlatform.android ||
        plataforma == TargetPlatform.iOS) {
      if (tamanho.shortestSide < 600) {
        return TipoDispositivo.celular;
      }

      return TipoDispositivo.tablet;
    }

    return TipoDispositivo.computador;
  }

  ClasseTela _identificarClasseTela(Size tamanho) {
    final menorLado = tamanho.shortestSide;

    if (menorLado < 600) {
      return ClasseTela.compacta;
    }

    if (menorLado < 900) {
      return ClasseTela.intermediaria;
    }

    return ClasseTela.ampla;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final media = MediaQuery.of(context);

        final tamanho = Size(
          constraints.hasBoundedWidth
              ? constraints.maxWidth
              : media.size.width,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : media.size.height,
        );

        final plataforma = Theme.of(context).platform;

        final dispositivo = _identificarDispositivo(
          plataforma,
          tamanho,
        );

        final classeTela =
            _identificarClasseTela(tamanho);

        return AmbienteAplicativo(
          tamanho: tamanho,
          orientacao: media.orientation,
          plataforma: plataforma,
          dispositivo: dispositivo,
          classeTela: classeTela,
          identificacaoTvConfirmada:
              _identificacaoConcluida,
          child: widget.child,
        );
      },
    );
  }
}
