
import 'dart:convert';

import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/carregador_playlist.dart';

class ResultadoAuditoriaPlaylist {
  final int totalRegistros;
  final int canais;
  final int filmes;
  final int series;
  final int naoClassificados;
  final int episodios;
  final int possiveisDuplicados;

  const ResultadoAuditoriaPlaylist({
    required this.totalRegistros,
    required this.canais,
    required this.filmes,
    required this.series,
    required this.naoClassificados,
    required this.episodios,
    required this.possiveisDuplicados,
  });

  int get totalIdentificado => canais + filmes + series;

  Map<String, dynamic> toJson() {
    return {
      'total_registros': totalRegistros,
      'canais': canais,
      'filmes': filmes,
      'series': series,
      'nao_classificados': naoClassificados,
      'episodios': episodios,
      'possiveis_duplicados': possiveisDuplicados,
    };
  }
}

class AuditorPlaylist {
  final CarregadorPlaylist _carregador;
  final bool _carregadorProprio;

  bool _encerrado = false;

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

    int canais = 0;
    int filmes = 0;
    int series = 0;
    int naoClassificados = 0;
    int episodios = 0;
    int duplicados = 0;

    final Set<String> identificadores = {};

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

      final identificador = _criarIdentificador(item);

      if (!identificadores.add(identificador)) {
        duplicados++;
      }
    }

    return ResultadoAuditoriaPlaylist(
      totalRegistros: canais +
          filmes +
          series +
          naoClassificados,
      canais: canais,
      filmes: filmes,
      series: series,
      naoClassificados: naoClassificados,
      episodios: episodios,
      possiveisDuplicados: duplicados,
    );
  }

  String _criarIdentificador(ItemPlaylist item) {
    final dados = [
      item.nome.trim().toLowerCase(),
      item.url.trim(),
      item.grupo.trim().toLowerCase(),
      item.tipo.name,
      item.tvgId?.trim().toLowerCase() ?? '',
    ];

    final conteudo = jsonEncode(dados);

    return base64Url.encode(
      utf8.encode(conteudo),
    );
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
