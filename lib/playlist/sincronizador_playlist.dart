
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
      // A falha já está disponível em conclusao.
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

  /// Bloqueio compartilhado entre todas as instâncias.
  ///
  /// Impede que duas importações do mesmo provedor
  /// apaguem os catálogos temporários uma da outra.
  static final Map<String, Future<void>> _travasPorProvedor = {};

  bool _encerrado = false;

  SincronizadorPlaylist({
    CarregadorPlaylist? carregador,
    BancoDados? banco,
  })  : _carregador = carregador ?? CarregadorPlaylist(),
        _banco = banco ?? BancoDados(),
        _carregadorProprio = carregador == null,
        _bancoProprio = banco == null;

  /// Reserva o bloqueio exclusivo de um provedor.
  ///
  /// O bloqueio permanece reservado até a função de
  /// liberação ser chamada.
  Future<Future<void> Function()> _reservarTrava(
    String provedorId,
  ) async {
    final anterior =
        _travasPorProvedor[provedorId] ?? Future<void>.value();

    final liberacao = Completer<void>();
    final atual = liberacao.future;

    _travasPorProvedor[provedorId] = atual;

    await anterior;

    var liberada = false;

    return () {
      if (liberada) return;

      liberada = true;

      if (identical(_travasPorProvedor[provedorId], atual)) {
        _travasPorProvedor.remove(provedorId);
      }

      if (!liberacao.isCompleted) {
        liberacao.complete();
      }
    };
  }

  /// Importação tradicional.
  ///
  /// Ativa o catálogo somente quando toda a importação
  /// termina com sucesso.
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

    final liberarTrava = await _reservarTrava(provedorId);

    try {
      final catalogoId = await _banco.iniciarCatalogo(
        provedorId: provedorId,
      );

      return await _executarImportacao(
        endereco: endereco,
        provedorId: provedorId,
        tamanhoLote: tamanhoLote,
        catalogoId: catalogoId,
        aoSalvar: aoSalvar,
      );
    } finally {
      liberarTrava();
    }
  }

  /// Inicia a importação e retorna assim que o primeiro
  /// lote estiver gravado no SQLite.
  ///
  /// A conclusão continua em segundo plano.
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

    final liberarTrava = await _reservarTrava(provedorId);

    late final int catalogoId;

    try {
      catalogoId = await _banco.iniciarCatalogo(
        provedorId: provedorId,
      );
    } catch (_) {
      liberarTrava();
      rethrow;
    }

    final primeiroLote = Completer<void>();

    final conclusao = _executarImportacao(
      endereco: endereco,
      provedorId: provedorId,
      tamanhoLote: tamanhoLote,
      catalogoId: catalogoId,
      aoSalvar: aoSalvar,
      primeiroLote: primeiroLote,
    );

    // Registra os tratadores imediatamente.
    // A trava só é liberada quando a importação termina.
    conclusao.then<void>(
      (_) {
        liberarTrava();
      },
      onError: (Object erro, StackTrace pilha) {
        liberarTrava();
      },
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

  /// Notifica o progresso sem permitir que uma falha
  /// na interface interrompa a importação.
  void _notificarProgresso(
    void Function(int totalSalvo)? callback,
    int totalSalvo,
  ) {
    if (callback == null) return;

    try {
      callback(totalSalvo);
    } catch (_) {
      // Falhas de atualização da interface não invalidam
      // os dados já gravados no banco.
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

          _notificarProgresso(aoSalvar, totalSalvo);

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

        _notificarProgresso(aoSalvar, totalSalvo);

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

      // Ativa somente depois de receber e gravar
      // toda a playlist com sucesso.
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
