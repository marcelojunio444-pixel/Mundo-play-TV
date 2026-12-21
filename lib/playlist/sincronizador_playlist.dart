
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

  Future<void>? _encerramento;

  ImportacaoPlaylist({
    required this.catalogoId,
    required this.conclusao,
    required Future<void> Function() liberarRecursos,
  }) : _liberarRecursos = liberarRecursos;

  /// Aguarda a conclusão antes de liberar os recursos.
  /// Chamadas simultâneas compartilham o mesmo encerramento.
  Future<void> dispose() {
    return _encerramento ??= _encerrar();
  }

  Future<void> _encerrar() async {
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

  // Bloco experimental: 50 mil registros por transação no SQLite.
  // O acumulador permanece limitado; a playlist inteira não vai para a RAM.
  static const int tamanhoLotePadrao = 50000;

  /// Bloqueio compartilhado entre todas as instâncias.
  static final Map<String, Future<void>> _travasPorProvedor = {};

  /// Importações que ainda estão em execução nesta instância.
  final Set<Future<int>> _importacoesAtivas = {};

  bool _encerrado = false;
  Future<void>? _encerramento;

  SincronizadorPlaylist({
    CarregadorPlaylist? carregador,
    BancoDados? banco,
  })  : _carregador = carregador ?? CarregadorPlaylist(),
        _banco = banco ?? BancoDados(),
        _carregadorProprio = carregador == null,
        _bancoProprio = banco == null;

  void _verificarAtivo() {
    if (_encerrado) {
      throw StateError('O sincronizador já foi encerrado.');
    }
  }

  /// Registra uma importação para impedir que os recursos
  /// sejam liberados enquanto ela ainda estiver executando.
  Future<int> _registrarImportacao(Future<int> importacao) {
    _importacoesAtivas.add(importacao);

    importacao.then<void>(
      (_) {
        _importacoesAtivas.remove(importacao);
      },
      onError: (Object erro, StackTrace pilha) {
        _importacoesAtivas.remove(importacao);
      },
    );

    return importacao;
  }

  /// Reserva o bloqueio exclusivo de um provedor.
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

    Future<void> liberar() async {
      if (liberada) return;

      liberada = true;

      if (identical(_travasPorProvedor[provedorId], atual)) {
        _travasPorProvedor.remove(provedorId);
      }

      if (!liberacao.isCompleted) {
        liberacao.complete();
      }
    }

    return liberar;
  }

  /// Importação tradicional.
  Future<int> sincronizar(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    _validarParametros(endereco, provedorId, tamanhoLote);

    final liberarTrava = await _reservarTrava(provedorId);

    try {
      // Impede que uma operação que estava esperando a trava
      // continue depois que o sincronizador foi encerrado.
      _verificarAtivo();

      final catalogoId = await _banco.iniciarCatalogo(
        provedorId: provedorId,
      );

      if (_encerrado) {
        try {
          await _banco.descartarCatalogo(
            provedorId: provedorId,
            catalogoId: catalogoId,
          );
        } catch (_) {
          // Preserva o encerramento.
        }

        _verificarAtivo();
      }

      final importacao = _registrarImportacao(
        _executarImportacao(
          endereco: endereco,
          provedorId: provedorId,
          tamanhoLote: tamanhoLote,
          catalogoId: catalogoId,
          aoSalvar: aoSalvar,
        ),
      );

      return await importacao;
    } finally {
      await liberarTrava();
    }
  }

  /// Inicia a importação e retorna após o primeiro lote gravado.
  Future<ImportacaoPlaylist> iniciarImportacaoProgressiva(
    String endereco, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    void Function(int totalSalvo)? aoSalvar,
  }) async {
    _validarParametros(endereco, provedorId, tamanhoLote);

    final liberarTrava = await _reservarTrava(provedorId);

    late final int catalogoId;

    try {
      // A operação pode ter sido encerrada enquanto aguardava
      // outra importação do mesmo provedor.
      _verificarAtivo();

      catalogoId = await _banco.iniciarCatalogo(
        provedorId: provedorId,
      );

      // Não inicia o carregador se o sincronizador foi encerrado
      // durante a criação do catálogo.
      if (_encerrado) {
        try {
          await _banco.descartarCatalogo(
            provedorId: provedorId,
            catalogoId: catalogoId,
          );
        } catch (_) {
          // Preserva o encerramento.
        }

        _verificarAtivo();
      }
    } catch (_) {
      await liberarTrava();
      rethrow;
    }

    final primeiroLote = Completer<void>();

    final conclusao = _registrarImportacao(
      _executarImportacao(
        endereco: endereco,
        provedorId: provedorId,
        tamanhoLote: tamanhoLote,
        catalogoId: catalogoId,
        aoSalvar: aoSalvar,
        primeiroLote: primeiroLote,
      ),
    );

    // Mantém a trava até a importação terminar.
    conclusao.then<void>(
      (_) async {
        await liberarTrava();
      },
      onError: (Object erro, StackTrace pilha) async {
        await liberarTrava();
      },
    );

    try {
      await primeiroLote.future;
    } catch (_) {
      try {
        await conclusao;
      } catch (_) {
        // Preserva o erro original.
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
    _verificarAtivo();

    if (endereco.trim().isEmpty) {
      throw ArgumentError('O endereço da playlist é obrigatório.');
    }

    if (provedorId.trim().isEmpty) {
      throw ArgumentError('O identificador do provedor é obrigatório.');
    }

    if (tamanhoLote <= 0) {
      throw ArgumentError('O tamanho do lote deve ser maior que zero.');
    }
  }

  /// Erros de interface não devem interromper a importação.
  void _notificarProgresso(
    void Function(int totalSalvo)? callback,
    int totalSalvo,
  ) {
    if (callback == null) return;

    try {
      callback(totalSalvo);
    } catch (_) {
      // Preserva a importação mesmo se a interface falhar.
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
      final cronometroImportacao = Stopwatch()..start();
      var tempoGravacaoSqlite = Duration.zero;

      // Busca os conteúdos diretamente pelo carregador HTTP.
      await for (final item in _carregador.carregar(endereco)) {
        lote.add(item);

        if (lote.length >= tamanhoLote) {
          final cronometroGravacao = Stopwatch()..start();
          final quantidade = await _banco.salvarLote(
            lote,
            provedorId: provedorId,
            tamanhoLote: tamanhoLote,
            catalogoId: catalogoId,
          );
          cronometroGravacao.stop();
          tempoGravacaoSqlite += cronometroGravacao.elapsed;

          totalSalvo += quantidade;
          lote.clear();

          _notificarProgresso(aoSalvar, totalSalvo);

          if (primeiroLote != null && !primeiroLote.isCompleted) {
            primeiroLote.complete();
          }
        }
      }

      // Grava os conteúdos restantes, mesmo que sejam menos de 500.
      if (lote.isNotEmpty) {
        final cronometroGravacao = Stopwatch()..start();
        final quantidade = await _banco.salvarLote(
          lote,
          provedorId: provedorId,
          tamanhoLote: tamanhoLote,
          catalogoId: catalogoId,
        );
        cronometroGravacao.stop();
        tempoGravacaoSqlite += cronometroGravacao.elapsed;

        totalSalvo += quantidade;
        lote.clear();

        _notificarProgresso(aoSalvar, totalSalvo);

        if (primeiroLote != null && !primeiroLote.isCompleted) {
          primeiroLote.complete();
        }
      }

      cronometroImportacao.stop();

      if (totalSalvo == 0) {
        throw StateError('A playlist não possui conteúdos válidos.');
      }

      // A confirmação usa a contagem real do SQLite, descontando URLs
      // duplicadas que podem aparecer em grupos diferentes do provedor.
      final totalInseridos = totalSalvo;
      totalSalvo = await _banco.contarItensCatalogo(
        catalogoId: catalogoId,
        provedorId: provedorId,
      );

      if (totalSalvo == 0) {
        throw StateError('A playlist não possui conteúdos únicos válidos.');
      }

      final porTipo = <String, int>{};
      for (final tipo in [
        'canal',
        'radio',
        'filme',
        'serie',
        'naoClassificado',
      ]) {
        porTipo[tipo] = await _banco.contarItensCatalogo(
          catalogoId: catalogoId,
          provedorId: provedorId,
          tipo: tipo,
        );
      }

      final totalValidos = _carregador.totalRegistrosValidos;
      final tempoAnalise = Duration(microseconds: _carregador.tempoAnaliseMicros);
      final tempoTotal = cronometroImportacao.elapsed;
      final diagnostico = <String, Object?>{
        'extinf_encontrados': _carregador.totalExtinf,
        'registros_validos': totalValidos,
        'registros_invalidos_ou_incompletos':
            _carregador.registrosIgnorados,
        'urls_duplicadas': totalValidos > totalInseridos
            ? totalValidos - totalInseridos
            : 0,
        'novos_registros_sqlite': totalInseridos,
        'total_sqlite': totalSalvo,
        'bytes_recebidos': _carregador.bytesRecebidos,
        'tempo_total_importacao_ms': tempoTotal.inMilliseconds,
        'tempo_analise_classificacao_ms': tempoAnalise.inMilliseconds,
        'tempo_gravacao_sqlite_ms': tempoGravacaoSqlite.inMilliseconds,
        'tempo_recepcao_rede_e_processamento_restante_ms':
            (tempoTotal - tempoAnalise - tempoGravacaoSqlite).inMilliseconds < 0
                ? 0
                : (tempoTotal - tempoAnalise - tempoGravacaoSqlite).inMilliseconds,
        'por_tipo': porTipo,
        'concluido_em': DateTime.now().toIso8601String(),
      };

      await _banco.salvarDiagnosticoCatalogo(
        catalogoId: catalogoId,
        provedorId: provedorId,
        diagnostico: diagnostico,
      );

      await _banco.ativarCatalogo(
        provedorId: provedorId,
        catalogoId: catalogoId,
      );

      return totalSalvo;
    } catch (erro, pilha) {
      if (primeiroLote != null && !primeiroLote.isCompleted) {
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

  /// Encerra somente depois que todas as importações
  /// registradas nesta instância terminarem.
  Future<void> dispose() {
    return _encerramento ??= _encerrar();
  }

  Future<void> _encerrar() async {
    _encerrado = true;

    final importacoes = _importacoesAtivas.toList();

    if (importacoes.isNotEmpty) {
      await Future.wait(
        importacoes.map((importacao) async {
          try {
            await importacao;
          } catch (_) {
            // A importação já trata e propaga seu próprio erro.
          }
        }),
      );
    }

    if (_carregadorProprio) {
      _carregador.dispose();
    }

    if (_bancoProprio) {
      await _banco.fechar();
    }
  }
}
