
import 'package:mundo_play_tv/banco_dados.dart';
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

  /// Carrega a playlist em um catálogo temporário.
  ///
  /// O catálogo atual só é substituído depois que
  /// todo o carregamento termina com sucesso.
  ///
  /// Se ocorrer uma falha, o catálogo temporário
  /// é descartado e o catálogo anterior é preservado.
  Future<int> sincronizar(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    if (endereco.trim().isEmpty) {
      throw ArgumentError(
        'O endereço da playlist é obrigatório.',
      );
    }

    if (provedorId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do provedor é obrigatório.',
      );
    }

    if (tamanhoLote <= 0) {
      throw ArgumentError(
        'O tamanho do lote deve ser maior que zero.',
      );
    }

    int? catalogoId;

    try {
      catalogoId = await _banco.iniciarCatalogo(
        provedorId: provedorId,
      );

      final lote = <ItemPlaylist>[];
      int totalSalvo = 0;

      await for (final item in _carregador.carregar(endereco)) {
        lote.add(item);

        if (lote.length >= tamanhoLote) {
          final quantidade = await _banco.salvarLote(
            List<ItemPlaylist>.from(lote),
            provedorId: provedorId,
            tamanhoLote: tamanhoLote,
            catalogoId: catalogoId,
          );

          totalSalvo += quantidade;
          lote.clear();

          aoSalvar?.call(totalSalvo);
        }
      }

      if (lote.isNotEmpty) {
        final quantidade = await _banco.salvarLote(
          List<ItemPlaylist>.from(lote),
          provedorId: provedorId,
          tamanhoLote: tamanhoLote,
          catalogoId: catalogoId,
        );

        totalSalvo += quantidade;
        lote.clear();

        aoSalvar?.call(totalSalvo);
      }

      // Uma playlist vazia nunca substitui o catálogo atual.
      if (totalSalvo == 0) {
        await _banco.descartarCatalogo(
          provedorId: provedorId,
          catalogoId: catalogoId,
        );

        return 0;
      }

      // Só publica a nova versão depois do carregamento completo.
      await _banco.ativarCatalogo(
        provedorId: provedorId,
        catalogoId: catalogoId,
      );

      return totalSalvo;
    } catch (erro, pilha) {
      if (catalogoId != null) {
        try {
          await _banco.descartarCatalogo(
            provedorId: provedorId,
            catalogoId: catalogoId,
          );
        } catch (_) {
          // Preserva o erro original da sincronização.
        }
      }

      Error.throwWithStackTrace(erro, pilha);
    }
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
