
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/carregador_playlist.dart';

class ResultadoAuditoriaPlaylist {
  final int totalRegistros;
  final int canais;
  final int radios;
  final int filmes;
  final int series;
  final int naoClassificados;
  final int episodios;

  const ResultadoAuditoriaPlaylist({
    required this.totalRegistros,
    required this.canais,
    required this.radios,
    required this.filmes,
    required this.series,
    required this.naoClassificados,
    required this.episodios,
  });

  int get totalIdentificado => canais + radios + filmes + series;

  int get totalNaoIdentificado => naoClassificados;

  Map<String, dynamic> toJson() {
    return {
      'total_registros': totalRegistros,
      'canais': canais,
      'radios': radios,
      'filmes': filmes,
      'series': series,
      'nao_classificados': naoClassificados,
      'episodios': episodios,
      'total_identificado': totalIdentificado,
      'total_nao_identificado': totalNaoIdentificado,
    };
  }
}

class AuditorPlaylist {
  final CarregadorPlaylist _carregador;
  final bool _carregadorProprio;

  bool _encerrado = false;
  bool _auditando = false;

  AuditorPlaylist({
    CarregadorPlaylist? carregador,
  })  : _carregador = carregador ?? CarregadorPlaylist(),
        _carregadorProprio = carregador == null;

  Future<ResultadoAuditoriaPlaylist> auditar(
    String endereco,
  ) async {
    if (_encerrado) {
      throw StateError(
        'O auditor da playlist já foi encerrado.',
      );
    }

    if (_auditando) {
      throw StateError(
        'Já existe uma auditoria em andamento.',
      );
    }

    _auditando = true;

    try {
      int canais = 0;
      int radios = 0;
      int filmes = 0;
      int series = 0;
      int naoClassificados = 0;
      int episodios = 0;

      await for (final item in _carregador.carregar(endereco)) {
        if (_encerrado) {
          throw StateError(
            'A auditoria foi encerrada durante a leitura.',
          );
        }

        switch (item.tipo) {
          case TipoConteudo.canal:
            canais++;
            break;

          case TipoConteudo.radio:
            radios++;
            break;

          case TipoConteudo.filme:
            filmes++;
            break;

          case TipoConteudo.serie:
            series++;

            if (item.temporada != null ||
                item.episodio != null) {
              episodios++;
            }
            break;

          case TipoConteudo.naoClassificado:
            naoClassificados++;
            break;
        }
      }

      if (_encerrado) {
        throw StateError(
          'A auditoria foi encerrada durante a leitura.',
        );
      }

      final total = canais +
          radios +
          filmes +
          series +
          naoClassificados;

      return ResultadoAuditoriaPlaylist(
        totalRegistros: total,
        canais: canais,
        radios: radios,
        filmes: filmes,
        series: series,
        naoClassificados: naoClassificados,
        episodios: episodios,
      );
    } finally {
      _auditando = false;
    }
  }

  void dispose() {
    if (_encerrado) {
      return;
    }

    _encerrado = true;

    if (_carregadorProprio) {
      _carregador.dispose();
    }
  }
}
