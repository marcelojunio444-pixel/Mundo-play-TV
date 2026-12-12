
import 'dart:async';

import 'package:mundo_play_tv/banco_dados.dart';
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/carregador_playlist.dart';

/// Representa uma importação que já disponibilizou
/// seu primeiro lote e continua em segundo plano.
class ImportacaoPlaylist {
  final int catalogoId;
  final Future<int> conclusao;
  final Future<void> Function() _liberarRecursos;

  bool _encerrada = false;

  ImportacaoPlaylist({
    required this.catalogoId,
    required this.conclusao,
    required Future<void> Function() liberarRecursos,
  }) : _liberarRecursos = liberarRecursos;

  /// Aguarda a conclusão antes de liberar os recursos.
  Future<void> dispose() async {
    if (_encerrada) return;

    _encerrada = true;

    try {
      await conclusao;
    } catch (_) {
      // A falha da importação já é disponibilizada em conclusao.
    } finally {
      await _liberarRecursos();
    }
  }
}

/// Coordena o carregamento e o armazenamento da playlist.
class SincronizadorPlaylist {
  final CarregadorPlaylist _carregador;
  final BancoDados _banco;

  final bool _carregadorProprio;
  final bool _bancoProprio;

  static const int tamanhoLotePadrao = 500;

  bool _encerrado = false;

  SincronizadorPlaylist({
    CarregadorPlaylist? carregador,
    BancoDados? banco,
  })  : _carregador = carregador ?? CarregadorPlaylist(),
        _banco = banco ?? BancoDados(),
        _carregadorProprio = carregador == null,
        _bancoProprio = banco == null;

  /// Importação tradicional.
  ///
  /// Aguarda todos os conteúdos e ativa o catálogo
  /// somente quando a importação termina com sucesso.
  Future<int> sincronizar(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    _validarParametros(
      endereco,
      provedorId,
      tamanhoLote,
    );

    final catalogoId = await _banco.iniciarCatalogo(
      provedorId: provedorId,
    );

    return _executarImportacao(
      endereco: endereco,
      provedorId: provedorId,
      tamanhoLote: tamanhoLote,
      catalogoId: catalogoId,
      aoSalvar: aoSalvar,
    );
  }

  /// Inicia a importação e retorna assim que o primeiro
  /// lote estiver gravado no SQLite.
  ///
  /// A Future conclusao continua executando em segundo plano.
  Future<ImportacaoPlaylist> iniciarImportacaoProgressiva(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    _validarParametros(
      endereco,
      provedorId,
      tamanhoLote,
    );

    final catalogoId = await _banco.iniciarCatalogo(
      provedorId: provedorId,
    );

    final primeiroLote = Completer<void>();

    final conclusao = _executarImportacao(
      endereco: endereco,
      provedorId: provedorId,
      tamanhoLote: tamanhoLote,
      catalogoId: catalogoId,
      aoSalvar: aoSalvar,
      primeiroLote: primeiroLote,
    );

    // Registra um tratador imediatamente para evitar
    // erro não tratado enquanto aguardamos o primeiro lote.
    conclusao.then<void>(
      (_) {},
      onError: (Object erro, StackTrace pilha) {},
    );

    try {
      await primeiroLote.future;
    } catch (_) {
      // Aguarda a limpeza do catálogo temporário.
      try {
        await conclusao;
      } catch (_) {
        // Preserva o erro original do primeiro lote.
      }
      rethrow;
    }

    return ImportacaoPlaylist(
      catalogoId: catalogoId,
      conclusao: conclusao,
      liberarRecursos: dispose,
    );
  }

  void _validarParametros(
    String endereco,
    String provedorId,
    int tamanhoLote,
  ) {
    if (_encerrado) {
      throw StateError(
        'O sincronizador já foi encerrado.',
      );
    }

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
  }

  Future<int> _executarImportacao({
    required String endereco,
    required String provedorId,
    required int tamanhoLote,
    required int catalogoId,
    void Function(int totalSalvo)? aoSalvar,
    Completer<void>? primeiroLote,
  }) async {
    try {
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

          if (primeiroLote != null &&
              !primeiroLote.isCompleted) {
            primeiroLote.complete();
          }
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

        if (primeiroLote != null &&
            !primeiroLote.isCompleted) {
          primeiroLote.complete();
        }
      }

      if (totalSalvo == 0) {
        throw StateError(
          'A playlist não possui conteúdos válidos.',
        );
      }

      // O catálogo só é ativado depois que a lista inteira
      // foi recebida e gravada com sucesso.
      await _banco.ativarCatalogo(
        provedorId: provedorId,
        catalogoId: catalogoId,
      );

      return totalSalvo;
    } catch (erro, pilha) {
      if (primeiroLote != null &&
          !primeiroLote.isCompleted) {
        primeiroLote.completeError(erro, pilha);
      }

      try {
        await _banco.descartarCatalogo(
          provedorId: provedorId,
          catalogoId: catalogoId,
        );
      } catch (_) {
        // Preserva o erro original.
      }

      Error.throwWithStackTrace(erro, pilha);
    }
  }

  /// Libera somente os recursos criados por esta classe.
  Future<void> dispose() async {
    if (_encerrado) return;

    _encerrado = true;

    if (_carregadorProprio) {
      _carregador.dispose();
    }

    if (_bancoProprio) {
      await _banco.fechar();
    }
  }
}
