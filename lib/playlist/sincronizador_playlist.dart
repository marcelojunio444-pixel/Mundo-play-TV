
import 'package:mundo_play_tv/dados/banco_dados.dart';
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/carregador_playlist.dart';

/// Coordena o carregamento e o armazenamento da playlist.
class SincronizadorPlaylist {
  final CarregadorPlaylist _carregador;
  final BancoDados _banco;

  final bool _carregadorProprio;
  final bool _bancoProprio;

  static const int tamanhoLotePadrao = 500;

  SincronizadorPlaylist({
    CarregadorPlaylist? carregador,
    BancoDados? banco,
  })  : _carregador = carregador ?? CarregadorPlaylist(),
        _banco = banco ?? BancoDados(),
        _carregadorProprio = carregador == null,
        _bancoProprio = banco == null;

  /// Carrega a playlist e salva os conteúdos em lotes.
  ///
  /// Retorna a quantidade de registros processados.
  ///
  /// O catálogo antigo não é apagado durante a operação.
  Future<int> sincronizar(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    if (endereco.trim().isEmpty) {
      throw ArgumentError('O endereço da playlist é obrigatório.');
    }

    if (provedorId.trim().isEmpty) {
      throw ArgumentError('O identificador do provedor é obrigatório.');
    }

    if (tamanhoLote <= 0) {
      throw ArgumentError('O tamanho do lote deve ser maior que zero.');
    }

    final lote = <ItemPlaylist>[];
    int totalSalvo = 0;

    await for (final item in _carregador.carregar(endereco)) {
      lote.add(item);

      if (lote.length >= tamanhoLote) {
        final quantidade = await _banco.salvarLote(
          List<ItemPlaylist>.from(lote),
          provedorId: provedorId,
          tamanhoLote: tamanhoLote,
        );

        totalSalvo += quantidade;
        lote.clear();

        aoSalvar?.call(totalSalvo);
      }
    }

    // Salva os registros restantes do último lote.
    if (lote.isNotEmpty) {
      final quantidade = await _banco.salvarLote(
        List<ItemPlaylist>.from(lote),
        provedorId: provedorId,
        tamanhoLote: tamanhoLote,
      );

      totalSalvo += quantidade;
      lote.clear();

      aoSalvar?.call(totalSalvo);
    }

    return totalSalvo;
  }

  /// Libera somente os recursos criados por esta classe.
  Future<void> dispose() async {
    if (_carregadorProprio) {
      _carregador.dispose();
    }

    if (_bancoProprio) {
      await _banco.fechar();
    }
  }
}
