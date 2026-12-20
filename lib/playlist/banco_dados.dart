
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:mundo_play_tv/playlist/analisador_playlist.dart';

class BancoDados {
  static const String _nomeBanco = 'mundo_play_tv.db';
  static const int _versaoBanco = 5;

  static const String _tabela = 'itens_playlist';
  static const String _tabelaCatalogos = 'catalogos_playlist';

  static const String statusImportando = 'importando';
  static const String statusAtivo = 'ativo';

  static const int tamanhoLotePadrao = 500;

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

  // Conexão compartilhada por todas as instâncias.
  static Database? _database;
  static Future<Database>? _abertura;

  /// Abre o banco local ou reutiliza a conexão compartilhada.
  Future<Database> get database async {
    final existente = _database;

    if (existente != null && existente.isOpen) {
      return existente;
    }

    _abertura ??= _abrirBanco();

    try {
      final db = await _abertura!;

      if (!db.isOpen) {
        throw StateError(
          'A conexão SQLite foi fechada durante a abertura.',
        );
      }

      _database = db;
      return db;
    } finally {
      _abertura = null;
    }
  }

  Future<Database> _abrirBanco() async {
    final diretorio = await getDatabasesPath();
    final caminho = p.join(diretorio, _nomeBanco);

    return openDatabase(
      caminho,
      version: _versaoBanco,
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
      },
    );
  }

  Future<void> _criarEstrutura(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $_tabelaCatalogos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        provedor_id TEXT NOT NULL,
        versao INTEGER NOT NULL,
        ativo INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT '$statusImportando',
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
  }

  Future<void> _criarIndices(DatabaseExecutor db) async {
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

  Future<void> _criarIndiceStatus(DatabaseExecutor db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS indice_catalogos_status
      ON $_tabelaCatalogos (provedor_id, status)
    ''');
  }

  Future<void> _migrarParaVersao2(Database db) async {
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

  Future<void> _migrarParaVersao3(Database db) async {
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

  Future<void> _migrarParaVersao4(Database db) async {
    await db.execute('''
      ALTER TABLE $_tabela
      ADD COLUMN metadados_alternativos TEXT NOT NULL
      DEFAULT '[]'
    ''');
  }

  Future<void> _migrarParaVersao5(Database db) async {
    await _criarIndices(db);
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

    for (
      int inicio = 0;
      inicio < itens.length;
      inicio += tamanhoLote
    ) {
      final fim = (inicio + tamanhoLote < itens.length)
          ? inicio + tamanhoLote
          : itens.length;

      final lote = itens.sublist(inicio, fim);

      await db.transaction((txn) async {
        final urls = lote
            .map((item) => item.url)
            .toSet()
            .toList();

        final registrosPorUrl = <String, Map<String, Object?>>{};

        if (urls.isNotEmpty) {
          final marcadores =
              List.filled(urls.length, '?').join(', ');

          final existentes = await txn.rawQuery(
            '''
            SELECT *
            FROM $_tabela
            WHERE catalogo_id = ?
              AND provedor_id = ?
              AND url IN ($marcadores)
            ''',
            [
              idCatalogo,
              provedorId,
              ...urls,
            ],
          );

          for (final registro in existentes) {
            registrosPorUrl[registro['url'] as String] =
                Map<String, Object?>.from(registro);
          }
        }

        for (final item in lote) {
          final recebido = _converterItem(
            item,
            provedorId,
            idCatalogo,
          );

          final url = item.url;
          final existente = registrosPorUrl[url];

          if (existente == null) {
            final id = await txn.insert(
              _tabela,
              recebido,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );

            if (id != 0) {
              registrosPorUrl[url] = {
                ...recebido,
                'id': id,
              };
            } else {
              final encontrados = await txn.query(
                _tabela,
                where: '''
                  catalogo_id = ?
                  AND provedor_id = ?
                  AND url = ?
                ''',
                whereArgs: [
                  idCatalogo,
                  provedorId,
                  url,
                ],
                limit: 1,
              );

              if (encontrados.isNotEmpty) {
                registrosPorUrl[url] =
                    Map<String, Object?>.from(encontrados.first);
              }
            }
          } else {
            await _mesclarRegistroExistente(
              txn,
              existente,
              recebido,
            );
          }
        }
      });
    }

    // Retorna a quantidade de URLs únicas realmente presentes no catálogo,
    // não o número bruto de linhas recebidas (a mesma URL pode se repetir).
    return contarItensCatalogo(
      catalogoId: idCatalogo,
      provedorId: provedorId,
    );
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

  /// Paginação por chave (keyset): mantém o custo estável mesmo
  /// quando o usuário avança milhares de páginas em catálogos grandes.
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

  /// Busca apenas episódios relacionados a uma série específica.
  /// A ordenação converte temporada e episódio para números.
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

  /// Não fecha a conexão compartilhada.
  /// Ela permanece disponível durante a execução do aplicativo.
  Future<void> fechar() async {
    // Intencionalmente vazio.
    // Nenhuma tela ou serviço é proprietária da conexão global.
  }
}
