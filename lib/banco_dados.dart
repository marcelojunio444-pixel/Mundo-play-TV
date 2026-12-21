
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/classificador_conteudo.dart';

class BancoDados {
  static const String _nomeBanco = 'mundo_play_tv.db';
  static const int _versaoBanco = 8;
  static const int versaoClassificador = 9;

  static const String _tabela = 'itens_playlist';
  static const String _tabelaCatalogos = 'catalogos_playlist';

  static const String statusImportando = 'importando';
  static const String statusAtivo = 'ativo';

  static const int tamanhoLotePadrao = 500;
  static final ClassificadorConteudo _classificador =
      ClassificadorConteudo();

  static const List<String> _camposMetadados = [
    'nome',
    'grupo',
    'tvg_id',
    'tvg_name',
    'atributos',
    'tipo',
    'confianca',
    'evidencias',
    'alertas',
    'temporada',
    'episodio',
  ];

  // Todas as instâncias de BancoDados compartilham
  // a mesma conexão e a mesma operação de abertura.
  static Database? _database;
  static Future<Database>? _abertura;

  /// Abre o banco local ou reutiliza a conexão compartilhada.
  Future<Database> get database async {
    final existente = _database;

    if (existente != null && existente.isOpen) {
      return existente;
    }

    final abertura = _abertura ??= _abrirBanco();

    try {
      final db = await abertura;

      _database = db;

      if (identical(_abertura, abertura)) {
        _abertura = null;
      }

      return db;
    } catch (_) {
      if (identical(_abertura, abertura)) {
        _abertura = null;
      }

      rethrow;
    }
  }

  static Future<Database> _abrirBanco() async {
    final diretorio = await getDatabasesPath();
    final caminho = p.join(diretorio, _nomeBanco);

    return openDatabase(
      caminho,
      version: _versaoBanco,
      onConfigure: (db) async {
        // WAL permite leitura do catálogo enquanto a importação grava lotes.
        await db.execute('PRAGMA journal_mode = WAL');
        await db.execute('PRAGMA synchronous = NORMAL');
        await db.execute('PRAGMA busy_timeout = 5000');
      },
      onCreate: (db, version) async {
        await _criarEstrutura(db);
      },
      onUpgrade: (db, versaoAntiga, versaoNova) async {
        if (versaoAntiga < 2) {
          await _migrarParaVersao2(db);
        }

        if (versaoAntiga < 3) {
          await _migrarParaVersao3(db);
        }

        if (versaoAntiga < 4) {
          await _migrarParaVersao4(db);
        }

        if (versaoAntiga < 5) {
          await _migrarParaVersao5(db);
        }

        if (versaoAntiga < 6) {
          await _migrarParaVersao6(db);
        }

        if (versaoAntiga < 7) {
          await _migrarParaVersao7(db);
        }

        if (versaoAntiga < 8) {
          await _migrarParaVersao8(db);
        }
      },
    );
  }

  static Future<void> _criarEstrutura(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $_tabelaCatalogos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        provedor_id TEXT NOT NULL,
        versao INTEGER NOT NULL,
        ativo INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT '$statusImportando',
        classificador_versao INTEGER NOT NULL DEFAULT 5,
        diagnostico_json TEXT NOT NULL DEFAULT '{}',
        criado_em INTEGER NOT NULL,
        UNIQUE (provedor_id, versao)
      )
    ''');

    await db.execute('''
      CREATE TABLE $_tabela (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        catalogo_id INTEGER NOT NULL,
        provedor_id TEXT NOT NULL,
        nome TEXT NOT NULL,
        url TEXT NOT NULL,
        grupo TEXT,
        tvg_id TEXT,
        tvg_name TEXT,
        atributos TEXT,
        tipo TEXT,
        confianca REAL,
        evidencias TEXT,
        alertas TEXT,
        temporada TEXT,
        episodio TEXT,
        metadados_alternativos TEXT NOT NULL DEFAULT '[]',
        atualizado_em INTEGER NOT NULL,
        UNIQUE (catalogo_id, url)
      )
    ''');

    await _criarIndices(db);
    await _criarIndiceStatus(db);
    await _criarTabelaInteracoes(db);
  }

  static Future<void> _criarIndices(DatabaseExecutor db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_playlist_tipo
      ON $_tabela (catalogo_id, tipo)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_playlist_grupo
      ON $_tabela (catalogo_id, grupo)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_playlist_nome
      ON $_tabela (catalogo_id, nome)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_catalogos_provedor
      ON $_tabelaCatalogos (provedor_id, ativo)
    ''');
  }

  static Future<void> _criarIndiceStatus(DatabaseExecutor db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_catalogos_status
      ON $_tabelaCatalogos (provedor_id, status)
    ''');
  }

  static Future<void> _migrarParaVersao2(Database db) async {
    await db.transaction((txn) async {
      await txn.execute('''
        ALTER TABLE $_tabela
        RENAME TO itens_playlist_antiga
      ''');

      await txn.execute(
        'DROP INDEX IF EXISTS indice_playlist_tipo',
      );
      await txn.execute(
        'DROP INDEX IF EXISTS indice_playlist_grupo',
      );
      await txn.execute(
        'DROP INDEX IF EXISTS indice_playlist_nome',
      );

      await txn.execute('''
        CREATE TABLE $_tabelaCatalogos (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          provedor_id TEXT NOT NULL,
          versao INTEGER NOT NULL,
          ativo INTEGER NOT NULL DEFAULT 0,
          criado_em INTEGER NOT NULL,
          UNIQUE (provedor_id, versao)
        )
      ''');

      await txn.execute('''
        INSERT INTO $_tabelaCatalogos (
          provedor_id,
          versao,
          ativo,
          criado_em
        )
        SELECT
          provedor_id,
          1,
          1,
          MIN(atualizado_em)
        FROM itens_playlist_antiga
        GROUP BY provedor_id
      ''');

      await txn.execute('''
        CREATE TABLE $_tabela (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          catalogo_id INTEGER NOT NULL,
          provedor_id TEXT NOT NULL,
          nome TEXT NOT NULL,
          url TEXT NOT NULL,
          grupo TEXT,
          tvg_id TEXT,
          tvg_name TEXT,
          atributos TEXT,
          tipo TEXT,
          confianca REAL,
          evidencias TEXT,
          alertas TEXT,
          temporada TEXT,
          episodio TEXT,
          atualizado_em INTEGER NOT NULL,
          UNIQUE (catalogo_id, url)
        )
      ''');

      await txn.execute('''
        INSERT INTO $_tabela (
          catalogo_id,
          provedor_id,
          nome,
          url,
          grupo,
          tvg_id,
          tvg_name,
          atributos,
          tipo,
          confianca,
          evidencias,
          alertas,
          temporada,
          episodio,
          atualizado_em
        )
        SELECT
          c.id,
          i.provedor_id,
          i.nome,
          i.url,
          i.grupo,
          i.tvg_id,
          i.tvg_name,
          i.atributos,
          CASE i.tipo
            WHEN 'TipoConteudo.canal' THEN 'canal'
            WHEN 'TipoConteudo.filme' THEN 'filme'
            WHEN 'TipoConteudo.serie' THEN 'serie'
            WHEN 'TipoConteudo.naoClassificado'
              THEN 'naoClassificado'
            ELSE i.tipo
          END,
          i.confianca,
          i.evidencias,
          i.alertas,
          i.temporada,
          i.episodio,
          i.atualizado_em
        FROM itens_playlist_antiga i
        INNER JOIN $_tabelaCatalogos c
          ON c.provedor_id = i.provedor_id
      ''');

      await txn.execute('DROP TABLE itens_playlist_antiga');

      await _criarIndices(txn);
    });
  }

  static Future<void> _migrarParaVersao3(Database db) async {
    await db.execute('''
      ALTER TABLE $_tabelaCatalogos
      ADD COLUMN status TEXT NOT NULL
      DEFAULT '$statusImportando'
    ''');

    await db.execute('''
      UPDATE $_tabelaCatalogos
      SET status = CASE
        WHEN ativo = 1 THEN '$statusAtivo'
        ELSE '$statusImportando'
      END
    ''');

    await _criarIndiceStatus(db);
  }

  static Future<void> _migrarParaVersao4(Database db) async {
    await db.execute('''
      ALTER TABLE $_tabela
      ADD COLUMN metadados_alternativos TEXT NOT NULL
      DEFAULT '[]'
    ''');
  }

  static Future<void> _migrarParaVersao5(Database db) async {
    await _criarIndices(db);
  }

  static Future<void> _migrarParaVersao7(Database db) async {
    await db.execute('''
      ALTER TABLE $_tabelaCatalogos
      ADD COLUMN classificador_versao INTEGER NOT NULL DEFAULT 1
    ''');
  }

  static Future<void> _migrarParaVersao8(Database db) async {
    await db.execute('''
      ALTER TABLE $_tabelaCatalogos
      ADD COLUMN diagnostico_json TEXT NOT NULL DEFAULT '{}'
    ''');
  }

  static Future<void> _migrarParaVersao6(Database db) async {
    await _criarTabelaInteracoes(db);
  }

  static Future<void> _criarTabelaInteracoes(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS itens_usuario (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        provedor_id TEXT NOT NULL,
        url TEXT NOT NULL,
        nome TEXT NOT NULL,
        tipo TEXT NOT NULL,
        favorito INTEGER NOT NULL DEFAULT 0,
        reproduzido_em INTEGER,
        reproducoes INTEGER NOT NULL DEFAULT 0,
        UNIQUE (provedor_id, url)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_itens_usuario_favoritos
      ON itens_usuario (provedor_id, favorito, nome)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_itens_usuario_historico
      ON itens_usuario (provedor_id, reproduzido_em)
    ''');
  }

  Future<int> iniciarCatalogo({
    String provedorId = 'padrao',
  }) async {
    if (provedorId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do provedor é obrigatório.',
      );
    }

    final db = await database;

    return db.transaction((txn) async {
      final resultado = await txn.rawQuery(
        '''
        SELECT COALESCE(MAX(versao), 0) + 1 AS proxima
        FROM $_tabelaCatalogos
        WHERE provedor_id = ?
        ''',
        [provedorId],
      );

      final proximaVersao =
          (resultado.first['proxima'] as num).toInt();

      return txn.insert(
        _tabelaCatalogos,
        {
          'provedor_id': provedorId,
          'versao': proximaVersao,
          'ativo': 0,
          'status': statusImportando,
          'classificador_versao': versaoClassificador,
          'criado_em': DateTime.now().millisecondsSinceEpoch,
        },
      );
    });
  }

  Map<String, Object?> _converterItem(
    ItemPlaylist item,
    String provedorId,
    int catalogoId,
  ) {
    return {
      'catalogo_id': catalogoId,
      'provedor_id': provedorId,
      'nome': item.nome,
      'url': item.url,
      'grupo': item.grupo,
      'tvg_id': item.tvgId,
      'tvg_name': item.tvgName,
      'atributos': jsonEncode(item.atributos),
      'tipo': item.tipo.name,
      'confianca': item.confianca,
      'evidencias': jsonEncode(item.evidencias),
      'alertas': jsonEncode(item.alertas),
      'temporada': item.temporada?.toString(),
      'episodio': item.episodio?.toString(),
      'metadados_alternativos': '[]',
      'atualizado_em': DateTime.now().millisecondsSinceEpoch,
    };
  }

  bool _estaVazio(Object? valor) {
    if (valor == null) return true;
    if (valor is String) return valor.trim().isEmpty;
    return false;
  }

  Map<String, Object?> _extrairMetadados(
    Map<String, Object?> registro,
  ) {
    final resultado = <String, Object?>{};

    for (final campo in _camposMetadados) {
      resultado[campo] = registro[campo];
    }

    return resultado;
  }

  List<Map<String, Object?>> _lerMetadadosAlternativos(
    Object? valor,
  ) {
    if (valor == null) return [];

    try {
      final decodificado = jsonDecode(valor.toString());

      if (decodificado is! List) return [];

      return decodificado
          .whereType<Map>()
          .map(
            (item) => Map<String, Object?>.from(item),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _codificarMetadados(
    Map<String, Object?> metadados,
  ) {
    return jsonEncode(metadados);
  }

  Future<void> _mesclarRegistroExistente(
    DatabaseExecutor txn,
    Map<String, Object?> existente,
    Map<String, Object?> recebido,
  ) async {
    final id = existente['id'] as int;

    final atualizacao = <String, Object?>{};
    final metadadosRecebidos = _extrairMetadados(recebido);
    final metadadosAtuais = _extrairMetadados(existente);

    bool encontrouConflito = false;

    for (final campo in _camposMetadados) {
      final valorAtual = existente[campo];
      final valorRecebido = recebido[campo];

      if (_estaVazio(valorAtual) && !_estaVazio(valorRecebido)) {
        atualizacao[campo] = valorRecebido;
        metadadosAtuais[campo] = valorRecebido;
      } else if (!_estaVazio(valorAtual) &&
          !_estaVazio(valorRecebido) &&
          valorAtual.toString() != valorRecebido.toString()) {
        encontrouConflito = true;
      }
    }

    final alternativas = _lerMetadadosAlternativos(
      existente['metadados_alternativos'],
    );

    if (encontrouConflito) {
      final recebidoJson = _codificarMetadados(
        metadadosRecebidos,
      );

      final atualJson = _codificarMetadados(
        metadadosAtuais,
      );

      final jaExiste = alternativas.any(
        (alternativa) =>
            _codificarMetadados(alternativa) == recebidoJson,
      );

      if (recebidoJson != atualJson && !jaExiste) {
        alternativas.add(metadadosRecebidos);
      }
    }

    // A mesma URL pode aparecer mais de uma vez na playlist,
    // com metadados melhores em um registro posterior. Não mantenha
    // a primeira classificação "não classificada" por causa da ordem.
    final tipoAtual = existente['tipo']?.toString() ?? 'naoClassificado';
    final tipoRecebido = recebido['tipo']?.toString() ?? 'naoClassificado';
    final confiancaAtual =
        (existente['confianca'] as num?)?.toDouble() ?? 0;
    final confiancaRecebida =
        (recebido['confianca'] as num?)?.toDouble() ?? 0;

    if (tipoAtual == 'naoClassificado' &&
        tipoRecebido != 'naoClassificado') {
      atualizacao.addAll({
        'tipo': tipoRecebido,
        'confianca': confiancaRecebida,
        'evidencias': recebido['evidencias'],
        'alertas': recebido['alertas'],
        'temporada': recebido['temporada'],
        'episodio': recebido['episodio'],
      });
    } else if (tipoAtual != 'naoClassificado' &&
        tipoRecebido != 'naoClassificado' &&
        tipoAtual != tipoRecebido) {
      // Uma URL duplicada pode aparecer em mais de um grupo do provedor.
      // Não descarte automaticamente a classificação já obtida: preserve
      // a decisão com maior confiança. Só marque como ambígua quando as
      // duas classificações conflitantes tiverem a mesma confiança.
      if (confiancaRecebida > confiancaAtual) {
        atualizacao.addAll({
          'tipo': tipoRecebido,
          'confianca': confiancaRecebida,
          'evidencias': recebido['evidencias'],
          'alertas': recebido['alertas'],
          'temporada': recebido['temporada'],
          'episodio': recebido['episodio'],
        });
      } else if (confiancaRecebida == confiancaAtual) {
        atualizacao.addAll({
          'tipo': 'naoClassificado',
          'confianca': 0.0,
          'temporada': null,
          'episodio': null,
          'alertas': jsonEncode([
            'A mesma URL foi declarada em categorias diferentes com a mesma confiança.',
            'Registro mantido em Não classificados por ambiguidade real.',
          ]),
        });
      }
    } else if (tipoAtual == tipoRecebido &&
        confiancaRecebida > confiancaAtual) {
      atualizacao.addAll({
        'confianca': confiancaRecebida,
        'evidencias': recebido['evidencias'],
        'alertas': recebido['alertas'],
        'temporada': recebido['temporada'],
        'episodio': recebido['episodio'],
      });
    }

    // Resolve novamente a classificação usando o registro principal e
    // todos os conjuntos alternativos recebidos para a mesma URL. Isso
    // também acontece durante a importação atual, não apenas na próxima
    // reclassificação de versão do catálogo.
    if (encontrouConflito) {
      final candidatos = <Map<String, Object?>>[
        metadadosAtuais,
        ...alternativas,
      ];
      final resultado = _resolverClassificacoes(
        candidatos.map(_classificarMetadados).toList(),
      );
      atualizacao.addAll({
        'tipo': resultado.categoria.name,
        'confianca': resultado.confianca,
        'evidencias': jsonEncode(resultado.evidencias),
        'alertas': jsonEncode(resultado.alertas),
        'temporada': resultado.temporada?.toString(),
        'episodio': resultado.episodio?.toString(),
      });
    }

    if (atualizacao.isEmpty && !encontrouConflito) {
      return;
    }

    atualizacao['metadados_alternativos'] =
        jsonEncode(alternativas);

    atualizacao['atualizado_em'] =
        DateTime.now().millisecondsSinceEpoch;

    await txn.update(
      _tabela,
      atualizacao,
      where: 'id = ?',
      whereArgs: [id],
    );

    existente.addAll(atualizacao);
  }

  Future<int> _obterOuCriarCatalogoAtivo(
    DatabaseExecutor db,
    String provedorId,
  ) async {
    final existentes = await db.query(
      _tabelaCatalogos,
      columns: ['id'],
      where: 'provedor_id = ? AND ativo = 1',
      whereArgs: [provedorId],
      limit: 1,
    );

    if (existentes.isNotEmpty) {
      return existentes.first['id'] as int;
    }

    final resultado = await db.rawQuery(
      '''
      SELECT COALESCE(MAX(versao), 0) + 1 AS proxima
      FROM $_tabelaCatalogos
      WHERE provedor_id = ?
      ''',
      [provedorId],
    );

    final proximaVersao =
        (resultado.first['proxima'] as num).toInt();

    final agora = DateTime.now().millisecondsSinceEpoch;

    return db.insert(
      _tabelaCatalogos,
      {
        'provedor_id': provedorId,
        'versao': proximaVersao,
        'ativo': 1,
        'status': statusAtivo,
        'criado_em': agora,
      },
    );
  }

  Future<int> salvarLote(
    List<ItemPlaylist> itens, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
    int? catalogoId,
  }) async {
    if (itens.isEmpty) return 0;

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

    final db = await database;
    var novosRegistros = 0;

    final idCatalogo = catalogoId ??
        await _obterOuCriarCatalogoAtivo(db, provedorId);

    final catalogos = await db.query(
      _tabelaCatalogos,
      columns: ['id', 'status'],
      where: 'id = ? AND provedor_id = ?',
      whereArgs: [idCatalogo, provedorId],
      limit: 1,
    );

    if (catalogos.isEmpty) {
      throw StateError(
        'Catálogo não encontrado para o provedor informado.',
      );
    }

    if (catalogos.first['status'] != statusImportando &&
        catalogos.first['status'] != statusAtivo) {
      throw StateError(
        'O catálogo não está disponível para receber conteúdos.',
      );
    }

    // Cada bloco configurado é persistido em uma única transação.
    // As consultas de URLs existentes usam grupos de 400 parâmetros,
    // compatíveis com limites conservadores do SQLite no Android.
    for (var blocoInicio = 0; blocoInicio < itens.length; blocoInicio += tamanhoLote) {
      final blocoFim = (blocoInicio + tamanhoLote < itens.length)
          ? blocoInicio + tamanhoLote
          : itens.length;
      final lote = itens.sublist(blocoInicio, blocoFim);

      await db.transaction((txn) async {
        final urls = lote.map((item) => item.url).toSet().toList();
        final registrosPorUrl = <String, Map<String, Object?>>{};

        const limiteParametrosSqlite = 400;
        for (var inicio = 0; inicio < urls.length; inicio += limiteParametrosSqlite) {
          final fim = (inicio + limiteParametrosSqlite < urls.length)
              ? inicio + limiteParametrosSqlite
              : urls.length;
          final urlsConsulta = urls.sublist(inicio, fim);
          if (urlsConsulta.isEmpty) continue;

          final marcadores = List.filled(urlsConsulta.length, '?').join(', ');
          final existentes = await txn.rawQuery(
            '''
            SELECT *
            FROM $_tabela
            WHERE catalogo_id = ?
              AND provedor_id = ?
              AND url IN ($marcadores)
            ''',
            [idCatalogo, provedorId, ...urlsConsulta],
          );

          for (final registro in existentes) {
            registrosPorUrl[registro['url'] as String] =
                Map<String, Object?>.from(registro);
          }
        }

        for (final item in lote) {
          final recebido = _converterItem(item, provedorId, idCatalogo);
          final url = item.url;
          final existente = registrosPorUrl[url];

          if (existente == null) {
            final id = await txn.insert(
              _tabela,
              recebido,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );

            if (id != 0) {
              novosRegistros++;
              registrosPorUrl[url] = {...recebido, 'id': id};
            } else {
              // Protege contra colisão inesperada sem descartar metadados.
              final encontrados = await txn.query(
                _tabela,
                where: 'catalogo_id = ? AND provedor_id = ? AND url = ?',
                whereArgs: [idCatalogo, provedorId, url],
                limit: 1,
              );
              if (encontrados.isNotEmpty) {
                registrosPorUrl[url] =
                    Map<String, Object?>.from(encontrados.first);
              }
            }
          } else {
            await _mesclarRegistroExistente(txn, existente, recebido);
          }
        }
      });
    }

    // Retorna somente os registros novos deste lote.
    // A contagem total do catálogo é feita uma única vez ao concluir
    // a importação; recalculá-la em cada lote degrada listas grandes.
    return novosRegistros;
  }

  /// Persiste as métricas da importação para auditoria posterior.
  Future<void> salvarDiagnosticoCatalogo({
    required int catalogoId,
    required String provedorId,
    required Map<String, Object?> diagnostico,
  }) async {
    final db = await database;
    await db.update(
      _tabelaCatalogos,
      {'diagnostico_json': jsonEncode(diagnostico)},
      where: 'id = ? AND provedor_id = ?',
      whereArgs: [catalogoId, provedorId],
    );
  }

  /// Retorna o diagnóstico do catálogo ativo sem carregar os itens.
  Future<Map<String, Object?>> obterDiagnosticoCatalogoAtivo({
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    final linhas = await db.query(
      _tabelaCatalogos,
      columns: ['diagnostico_json'],
      where: 'provedor_id = ? AND ativo = 1',
      whereArgs: [provedorId],
      limit: 1,
    );
    if (linhas.isEmpty) return {};
    try {
      final valor = jsonDecode(
        linhas.first['diagnostico_json']?.toString() ?? '{}',
      );
      if (valor is Map) {
        return Map<String, Object?>.from(valor);
      }
    } catch (_) {
      // Um diagnóstico antigo ou inválido não bloqueia o catálogo.
    }
    return {};
  }

  Future<int?> obterCatalogoAtivoId({
    String provedorId = 'padrao',
  }) async {
    final db = await database;

    final resultado = await db.query(
      _tabelaCatalogos,
      columns: ['id'],
      where: 'provedor_id = ? AND ativo = 1',
      whereArgs: [provedorId],
      limit: 1,
    );

    if (resultado.isEmpty) return null;

    return resultado.first['id'] as int;
  }

  /// Reclassifica um catálogo antigo usando somente os metadados já
  /// persistidos. A leitura e a escrita são paginadas para não carregar
  /// centenas de milhares de registros na memória.
  ResultadoClassificacao _classificarMetadados(
    Map<String, Object?> registro,
  ) {
    final atributos = <String, String>{};
    try {
      final bruto = jsonDecode(registro['atributos']?.toString() ?? '{}');
      if (bruto is Map) {
        for (final entrada in bruto.entries) {
          if (entrada.value != null) {
            atributos[entrada.key.toString()] = entrada.value.toString();
          }
        }
      }
    } catch (_) {
      // Metadados inválidos não impedem a análise dos demais campos.
    }

    return _classificador.classificar(
      nome: registro['nome']?.toString() ?? '',
      url: registro['url']?.toString() ?? '',
      grupo: registro['grupo']?.toString() ?? '',
      tvgId: registro['tvg_id']?.toString() ??
          registro['tvg-id']?.toString() ?? '',
      tvgName: registro['tvg_name']?.toString() ??
          registro['tvg-name']?.toString() ?? '',
      atributos: atributos,
    );
  }

  ResultadoClassificacao _resolverClassificacoes(
    List<ResultadoClassificacao> resultados,
  ) {
    if (resultados.isEmpty) {
      return const ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: [],
        alertas: ['Não existem metadados suficientes para classificar.'],
      );
    }

    final validos = resultados
        .where((resultado) =>
            resultado.categoria != CategoriaClassificada.naoClassificado)
        .toList();

    if (validos.isEmpty) {
      return resultados.reduce(
        (a, b) => b.confianca > a.confianca ? b : a,
      );
    }

    var maiorConfianca = 0.0;
    for (final resultado in validos) {
      if (resultado.confianca > maiorConfianca) {
        maiorConfianca = resultado.confianca;
      }
    }

    final vencedores = validos
        .where((resultado) =>
            (resultado.confianca - maiorConfianca).abs() < 0.000001)
        .toList();
    final categorias = vencedores
        .map((resultado) => resultado.categoria)
        .toSet();

    if (categorias.length > 1) {
      final evidencias = <String>{
        for (final resultado in vencedores) ...resultado.evidencias,
      }.toList();
      return ResultadoClassificacao(
        categoria: CategoriaClassificada.naoClassificado,
        confianca: 0,
        evidencias: List.unmodifiable(evidencias),
        alertas: const [
          'Metadados alternativos apresentam classificações conflitantes com a mesma confiança.',
          'O registro foi preservado para revisão, sem escolher uma categoria arbitrariamente.',
        ],
      );
    }

    return vencedores.first;
  }

  Future<int> reclassificarCatalogoSeNecessario({
    required int catalogoId,
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
  }) async {
    if (tamanhoLote <= 0) {
      throw ArgumentError('O tamanho do lote deve ser maior que zero.');
    }

    final db = await database;
    final catalogos = await db.query(
      _tabelaCatalogos,
      columns: ['classificador_versao'],
      where: 'id = ? AND provedor_id = ?',
      whereArgs: [catalogoId, provedorId],
      limit: 1,
    );
    if (catalogos.isEmpty) return 0;

    final versaoAtual = (catalogos.first['classificador_versao'] as num?)?.toInt() ?? 1;
    if (versaoAtual >= versaoClassificador) return 0;

    var cursor = 0;
    var totalAtualizado = 0;

    while (true) {
      final registros = await db.rawQuery(
        '''
        SELECT id, nome, url, grupo, tvg_id, tvg_name, atributos,
               metadados_alternativos
        FROM $_tabela
        WHERE catalogo_id = ? AND provedor_id = ? AND id > ?
        ORDER BY id ASC
        LIMIT ?
        ''',
        [catalogoId, provedorId, cursor, tamanhoLote],
      );
      if (registros.isEmpty) break;

      await db.transaction((txn) async {
        final lote = txn.batch();
        for (final registro in registros) {
          final metadados = <Map<String, Object?>>[
            {
              'nome': registro['nome'],
              'url': registro['url'],
              'grupo': registro['grupo'],
              'tvg_id': registro['tvg_id'],
              'tvg_name': registro['tvg_name'],
              'atributos': registro['atributos'],
            },
            ..._lerMetadadosAlternativos(
              registro['metadados_alternativos'],
            ),
          ];
          final resultado = _resolverClassificacoes(
            metadados.map(_classificarMetadados).toList(),
          );

          lote.update(
            _tabela,
            {
              'tipo': resultado.categoria.name,
              'confianca': resultado.confianca,
              'evidencias': jsonEncode(resultado.evidencias),
              'alertas': jsonEncode(resultado.alertas),
              'temporada': resultado.temporada?.toString(),
              'episodio': resultado.episodio?.toString(),
              'atualizado_em': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'id = ? AND catalogo_id = ? AND provedor_id = ?',
            whereArgs: [registro['id'], catalogoId, provedorId],
          );
          cursor = (registro['id'] as num).toInt();
          totalAtualizado++;
        }
        await lote.commit(noResult: true);
      });

      if (registros.length < tamanhoLote) break;
    }

    await db.update(
      _tabelaCatalogos,
      {'classificador_versao': versaoClassificador},
      where: 'id = ? AND provedor_id = ?',
      whereArgs: [catalogoId, provedorId],
    );

    // A classificação pode mudar após uma atualização do app.
    // Atualiza os totais persistidos para que o painel nunca mostre
    // contagens antigas depois da reclassificação em segundo plano.
    final diagnosticos = await db.query(
      _tabelaCatalogos,
      columns: ['diagnostico_json'],
      where: 'id = ? AND provedor_id = ?',
      whereArgs: [catalogoId, provedorId],
      limit: 1,
    );
    if (diagnosticos.isNotEmpty) {
      Map<String, Object?> resumo = {};
      try {
        final decodificado = jsonDecode(
          diagnosticos.first['diagnostico_json']?.toString() ?? '{}',
        );
        if (decodificado is Map) {
          resumo = Map<String, Object?>.from(decodificado);
        }
      } catch (_) {
        resumo = {};
      }

      final porTipo = <String, int>{};
      for (final tipo in [
        'canal',
        'radio',
        'filme',
        'serie',
        'naoClassificado',
      ]) {
        final contagem = await db.rawQuery(
          '''
          SELECT COUNT(*) AS total
          FROM $_tabela
          WHERE catalogo_id = ? AND provedor_id = ? AND tipo = ?
          ''',
          [catalogoId, provedorId, tipo],
        );
        porTipo[tipo] = Sqflite.firstIntValue(contagem) ?? 0;
      }
      resumo['por_tipo'] = porTipo;
      final total = await db.rawQuery(
        '''
        SELECT COUNT(*) AS total
        FROM $_tabela
        WHERE catalogo_id = ? AND provedor_id = ?
        ''',
        [catalogoId, provedorId],
      );
      resumo['total_sqlite'] = Sqflite.firstIntValue(total) ?? 0;

      await db.update(
        _tabelaCatalogos,
        {'diagnostico_json': jsonEncode(resumo)},
        where: 'id = ? AND provedor_id = ?',
        whereArgs: [catalogoId, provedorId],
      );
    }

    return totalAtualizado;
  }

  Future<void> ativarCatalogo({
    required String provedorId,
    required int catalogoId,
  }) async {
    final db = await database;

    await db.transaction((txn) async {
      final catalogo = await txn.query(
        _tabelaCatalogos,
        columns: ['id', 'status'],
        where: 'id = ? AND provedor_id = ?',
        whereArgs: [catalogoId, provedorId],
        limit: 1,
      );

      if (catalogo.isEmpty) {
        throw StateError(
          'Não foi encontrada a versão de catálogo informada.',
        );
      }

      final quantidade = Sqflite.firstIntValue(
            await txn.rawQuery(
              '''
              SELECT COUNT(*) AS total
              FROM $_tabela
              WHERE catalogo_id = ?
              ''',
              [catalogoId],
            ),
          ) ??
          0;

      if (quantidade == 0) {
        throw StateError(
          'Não é possível ativar um catálogo vazio.',
        );
      }

      await txn.update(
        _tabelaCatalogos,
        {
          'ativo': 0,
          'status': statusImportando,
        },
        where: 'provedor_id = ?',
        whereArgs: [provedorId],
      );

      await txn.update(
        _tabelaCatalogos,
        {
          'ativo': 1,
          'status': statusAtivo,
        },
        where: 'id = ? AND provedor_id = ?',
        whereArgs: [catalogoId, provedorId],
      );

      final antigos = await txn.query(
        _tabelaCatalogos,
        columns: ['id'],
        where: 'provedor_id = ? AND id != ?',
        whereArgs: [provedorId, catalogoId],
      );

      for (final antigo in antigos) {
        final idAntigo = antigo['id'] as int;

        await txn.delete(
          _tabela,
          where: 'catalogo_id = ?',
          whereArgs: [idAntigo],
        );

        await txn.delete(
          _tabelaCatalogos,
          where: 'id = ?',
          whereArgs: [idAntigo],
        );
      }
    });
  }

  Future<void> descartarCatalogo({
    required String provedorId,
    required int catalogoId,
  }) async {
    final db = await database;

    await db.transaction((txn) async {
      final catalogo = await txn.query(
        _tabelaCatalogos,
        columns: ['ativo'],
        where: 'id = ? AND provedor_id = ?',
        whereArgs: [catalogoId, provedorId],
        limit: 1,
      );

      if (catalogo.isEmpty) return;

      if (catalogo.first['ativo'] == 1) {
        throw StateError(
          'Não é permitido descartar o catálogo ativo.',
        );
      }

      await txn.delete(
        _tabela,
        where: 'catalogo_id = ?',
        whereArgs: [catalogoId],
      );

      await txn.delete(
        _tabelaCatalogos,
        where: 'id = ?',
        whereArgs: [catalogoId],
      );
    });
  }

  Future<List<Map<String, Object?>>> buscarPagina({
    String provedorId = 'padrao',
    String? tipo,
    String? grupo,
    String? pesquisa,
    int limite = 50,
    int pagina = 0,
  }) async {
    final catalogoId = await obterCatalogoAtivoId(
      provedorId: provedorId,
    );

    if (catalogoId == null) return [];

    return buscarPaginaCatalogo(
      catalogoId: catalogoId,
      provedorId: provedorId,
      tipo: tipo,
      grupo: grupo,
      pesquisa: pesquisa,
      limite: limite,
      pagina: pagina,
    );
  }

  Future<List<Map<String, Object?>>> buscarPaginaCatalogo({
    required int catalogoId,
    String provedorId = 'padrao',
    String? tipo,
    String? grupo,
    String? pesquisa,
    int limite = 50,
    int pagina = 0,
  }) async {
    if (limite <= 0 || pagina < 0) {
      throw ArgumentError('Limite ou página inválidos.');
    }

    final db = await database;

    final condicoes = <String>[
      'catalogo_id = ?',
      'provedor_id = ?',
    ];

    final argumentos = <Object?>[
      catalogoId,
      provedorId,
    ];

    if (tipo != null && tipo.isNotEmpty) {
      condicoes.add('tipo = ?');
      argumentos.add(tipo);
    }

    if (grupo != null && grupo.isNotEmpty) {
      condicoes.add('grupo = ?');
      argumentos.add(grupo);
    }

    if (pesquisa != null && pesquisa.trim().isNotEmpty) {
      condicoes.add('nome LIKE ?');
      argumentos.add('%${pesquisa.trim()}%');
    }

    return db.query(
      _tabela,
      where: condicoes.join(' AND '),
      whereArgs: argumentos,
      orderBy: 'nome COLLATE NOCASE ASC',
      limit: limite,
      offset: pagina * limite,
    );
  }

  /// Paginação por chave: evita OFFSET crescente em catálogos extensos.
  Future<List<Map<String, Object?>>> buscarProximaPaginaCatalogo({
    required int catalogoId,
    required int ultimoId,
    String provedorId = 'padrao',
    String? tipo,
    String? grupo,
    String? pesquisa,
    int limite = 50,
  }) async {
    if (limite <= 0 || ultimoId < 0) {
      throw ArgumentError('Cursor ou limite inválidos.');
    }
    final db = await database;
    final condicoes = <String>[
      'catalogo_id = ?',
      'provedor_id = ?',
      'id > ?',
    ];
    final argumentos = <Object?>[catalogoId, provedorId, ultimoId];

    if (tipo != null && tipo.isNotEmpty) {
      condicoes.add('tipo = ?');
      argumentos.add(tipo);
    }
    if (grupo != null && grupo.isNotEmpty) {
      condicoes.add('grupo = ?');
      argumentos.add(grupo);
    }
    if (pesquisa != null && pesquisa.trim().isNotEmpty) {
      condicoes.add('nome LIKE ?');
      argumentos.add('%${pesquisa.trim()}%');
    }

    return db.query(
      _tabela,
      where: condicoes.join(' AND '),
      whereArgs: argumentos,
      orderBy: 'id ASC',
      limit: limite,
    );
  }

  /// Consulta limitada a uma série; não carrega outros conteúdos do catálogo.
  Future<List<Map<String, Object?>>> buscarEpisodiosSerie({
    required int catalogoId,
    required String tituloBase,
    String provedorId = 'padrao',
    String? grupo,
    int limite = 1000,
  }) async {
    if (tituloBase.trim().isEmpty || limite <= 0) {
      throw ArgumentError('Identificação da série ou limite inválido.');
    }
    final db = await database;
    final condicoes = <String>[
      'catalogo_id = ?',
      'provedor_id = ?',
      'tipo = ?',
      'nome LIKE ?',
    ];
    final argumentos = <Object?>[
      catalogoId,
      provedorId,
      'serie',
      '${tituloBase.trim()}%',
    ];
    if (grupo != null && grupo.isNotEmpty) {
      condicoes.add('grupo = ?');
      argumentos.add(grupo);
    }
    return db.rawQuery(
      '''
      SELECT *
      FROM $_tabela
      WHERE ${condicoes.join(' AND ')}
      ORDER BY
        CAST(COALESCE(temporada, '0') AS INTEGER) ASC,
        CAST(COALESCE(episodio, '0') AS INTEGER) ASC,
        id ASC
      LIMIT ?
      ''',
      [...argumentos, limite],
    );
  }

  Future<int> contarItensCatalogoFiltrado({
    required int catalogoId,
    String provedorId = 'padrao',
    String? tipo,
    String? pesquisa,
  }) async {
    final db = await database;
    final condicoes = <String>[
      'catalogo_id = ?',
      'provedor_id = ?',
    ];
    final argumentos = <Object?>[catalogoId, provedorId];
    if (tipo != null && tipo.isNotEmpty) {
      condicoes.add('tipo = ?');
      argumentos.add(tipo);
    }
    if (pesquisa != null && pesquisa.trim().isNotEmpty) {
      condicoes.add('nome LIKE ?');
      argumentos.add('%${pesquisa.trim()}%');
    }
    final resultado = await db.rawQuery(
      '''
      SELECT COUNT(*) AS total
      FROM $_tabela
      WHERE ${condicoes.join(' AND ')}
      ''',
      argumentos,
    );
    return Sqflite.firstIntValue(resultado) ?? 0;
  }

  Future<int> contarItens({
    String provedorId = 'padrao',
    String? tipo,
  }) async {
    final catalogoId = await obterCatalogoAtivoId(
      provedorId: provedorId,
    );

    if (catalogoId == null) return 0;

    return contarItensCatalogo(
      catalogoId: catalogoId,
      provedorId: provedorId,
      tipo: tipo,
    );
  }

  Future<int> contarItensCatalogo({
    required int catalogoId,
    String provedorId = 'padrao',
    String? tipo,
  }) async {
    final db = await database;

    final condicoes = <String>[
      'catalogo_id = ?',
      'provedor_id = ?',
    ];

    final argumentos = <Object?>[
      catalogoId,
      provedorId,
    ];

    if (tipo != null && tipo.isNotEmpty) {
      condicoes.add('tipo = ?');
      argumentos.add(tipo);
    }

    final resultado = await db.rawQuery(
      '''
      SELECT COUNT(*) AS total
      FROM $_tabela
      WHERE ${condicoes.join(' AND ')}
      ''',
      argumentos,
    );

    return Sqflite.firstIntValue(resultado) ?? 0;
  }

  Future<bool> alternarFavorito({
    required String url,
    required String nome,
    required String tipo,
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final encontrados = await txn.query(
        'itens_usuario',
        columns: ['favorito'],
        where: 'provedor_id = ? AND url = ?',
        whereArgs: [provedorId, url],
        limit: 1,
      );
      final novoEstado = encontrados.isEmpty ||
              encontrados.first['favorito'] != 1
          ? 1
          : 0;
      await txn.rawInsert(
        '''
        INSERT INTO itens_usuario (
          provedor_id, url, nome, tipo, favorito
        ) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(provedor_id, url) DO UPDATE SET
          nome = excluded.nome,
          tipo = excluded.tipo,
          favorito = excluded.favorito
        ''',
        [provedorId, url, nome, tipo, novoEstado],
      );
      return novoEstado == 1;
    });
  }

  Future<void> registrarReproducao({
    required String url,
    required String nome,
    required String tipo,
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    final agora = DateTime.now().millisecondsSinceEpoch;
    await db.rawInsert(
      '''
      INSERT INTO itens_usuario (
        provedor_id, url, nome, tipo, reproduzido_em, reproducoes
      ) VALUES (?, ?, ?, ?, ?, 1)
      ON CONFLICT(provedor_id, url) DO UPDATE SET
        nome = excluded.nome,
        tipo = excluded.tipo,
        reproduzido_em = excluded.reproduzido_em,
        reproducoes = itens_usuario.reproducoes + 1
      ''',
      [provedorId, url, nome, tipo, agora],
    );
  }

  Future<List<Map<String, Object?>>> listarFavoritos({
    String provedorId = 'padrao',
    int limite = 200,
  }) async {
    final db = await database;
    return db.rawQuery(
      '''
      SELECT i.*
      FROM itens_usuario u
      INNER JOIN catalogos_playlist c
        ON c.provedor_id = u.provedor_id AND c.ativo = 1
      INNER JOIN itens_playlist i
        ON i.catalogo_id = c.id AND i.provedor_id = u.provedor_id
        AND i.url = u.url
      WHERE u.provedor_id = ? AND u.favorito = 1
      ORDER BY u.nome COLLATE NOCASE ASC
      LIMIT ?
      ''',
      [provedorId, limite],
    );
  }

  Future<List<Map<String, Object?>>> listarHistorico({
    String provedorId = 'padrao',
    int limite = 100,
  }) async {
    final db = await database;
    return db.rawQuery(
      '''
      SELECT i.*, u.reproduzido_em, u.reproducoes
      FROM itens_usuario u
      INNER JOIN catalogos_playlist c
        ON c.provedor_id = u.provedor_id AND c.ativo = 1
      INNER JOIN itens_playlist i
        ON i.catalogo_id = c.id AND i.provedor_id = u.provedor_id
        AND i.url = u.url
      WHERE u.provedor_id = ? AND u.reproduzido_em IS NOT NULL
      ORDER BY u.reproduzido_em DESC
      LIMIT ?
      ''',
      [provedorId, limite],
    );
  }

  Future<Set<String>> obterUrlsFavoritas({
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    final linhas = await db.query(
      'itens_usuario',
      columns: ['url'],
      where: 'provedor_id = ? AND favorito = 1',
      whereArgs: [provedorId],
    );
    return linhas.map((linha) => linha['url'] as String).toSet();
  }

  Future<bool> verificarFavorito({
    required String url,
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    final resultado = await db.query(
      'itens_usuario',
      columns: ['favorito'],
      where: 'provedor_id = ? AND url = ?',
      whereArgs: [provedorId, url],
      limit: 1,
    );
    return resultado.isNotEmpty && resultado.first['favorito'] == 1;
  }

  /// Remove somente os favoritos de uma categoria, preservando o histórico.
  Future<int> limparFavoritosTipo({
    required String tipo,
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final removidos = await txn.update(
        'itens_usuario',
        {'favorito': 0},
        where: 'provedor_id = ? AND favorito = 1 AND tipo = ?',
        whereArgs: [provedorId, tipo],
      );
      await txn.delete(
        'itens_usuario',
        where: 'provedor_id = ? AND favorito = 0 AND reproduzido_em IS NULL',
        whereArgs: [provedorId],
      );
      return removidos;
    });
  }

  /// Remove somente o histórico de reprodução de uma categoria.
  Future<int> limparHistoricoTipo({
    required String tipo,
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final removidos = await txn.update(
        'itens_usuario',
        {'reproduzido_em': null, 'reproducoes': 0},
        where: 'provedor_id = ? AND reproduzido_em IS NOT NULL AND tipo = ?',
        whereArgs: [provedorId, tipo],
      );
      await txn.delete(
        'itens_usuario',
        where: 'provedor_id = ? AND favorito = 0 AND reproduzido_em IS NULL',
        whereArgs: [provedorId],
      );
      return removidos;
    });
  }

  /// Limpa favoritos e histórico do usuário, sem apagar a playlist importada.
  Future<int> limparDadosUsuario({
    String provedorId = 'padrao',
  }) async {
    final db = await database;
    return db.delete(
      'itens_usuario',
      where: 'provedor_id = ?',
      whereArgs: [provedorId],
    );
  }

  Future<int> limparCatalogo({
    String provedorId = 'padrao',
  }) async {
    final db = await database;

    return db.transaction((txn) async {
      final resultado = await txn.query(
        _tabelaCatalogos,
        columns: ['id'],
        where: 'provedor_id = ?',
        whereArgs: [provedorId],
      );

      int removidos = 0;

      for (final catalogo in resultado) {
        final id = catalogo['id'] as int;

        removidos += await txn.delete(
          _tabela,
          where: 'catalogo_id = ?',
          whereArgs: [id],
        );
      }

      await txn.delete(
        _tabelaCatalogos,
        where: 'provedor_id = ?',
        whereArgs: [provedorId],
      );

      return removidos;
    });
  }

  /// A conexão é compartilhada pelo aplicativo.
  /// Uma tela não pode fechá-la ao ser descartada.
  Future<void> fechar() async {
    // Intencionalmente vazio.
    // Não fechar a conexão compartilhada aqui.
  }
}
