
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:mundo_play_tv/playlist/analisador_playlist.dart';

class BancoDados {
  static const String _nomeBanco = 'mundo_play_tv.db';
  static const int _versaoBanco = 1;
  static const String _tabela = 'itens_playlist';

  static const int tamanhoLotePadrao = 500;

  Database? _database;
  Future<Database>? _abertura;

  /// Abre o banco local ou reutiliza a conexão existente.
  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }

    _abertura ??= _abrirBanco();

    try {
      _database = await _abertura!;
      return _database!;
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
        await db.execute('''
          CREATE TABLE $_tabela (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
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
            UNIQUE (provedor_id, url)
          )
        ''');

        await db.execute('''
          CREATE INDEX indice_playlist_tipo
          ON $_tabela (provedor_id, tipo)
        ''');

        await db.execute('''
          CREATE INDEX indice_playlist_grupo
          ON $_tabela (provedor_id, grupo)
        ''');

        await db.execute('''
          CREATE INDEX indice_playlist_nome
          ON $_tabela (provedor_id, nome)
        ''');
      },
    );
  }

  /// Converte um item do analisador em registro SQLite.
  Map<String, Object?> _converterItem(
    ItemPlaylist item,
    String provedorId,
  ) {
    return {
      'provedor_id': provedorId,
      'nome': item.nome,
      'url': item.url,
      'grupo': item.grupo,
      'tvg_id': item.tvgId,
      'tvg_name': item.tvgName,
      'atributos': item.atributos.toString(),
      'tipo': item.tipo.toString(),
      'confianca': item.confianca,
      'evidencias': item.evidencias.toString(),
      'alertas': item.alertas.toString(),
      'temporada': item.temporada?.toString(),
      'episodio': item.episodio?.toString(),
      'atualizado_em': DateTime.now().millisecondsSinceEpoch,
    };
  }

  /// Salva os conteúdos em lotes para evitar operações enormes.
  Future<int> salvarLote(
    List<ItemPlaylist> itens, {
    String provedorId = 'padrao',
    int tamanhoLote = tamanhoLotePadrao,
  }) async {
    if (itens.isEmpty) return 0;

    if (provedorId.trim().isEmpty) {
      throw ArgumentError('O identificador do provedor é obrigatório.');
    }

    if (tamanhoLote <= 0) {
      throw ArgumentError('O tamanho do lote deve ser maior que zero.');
    }

    final db = await database;
    int totalSalvo = 0;

    for (int inicio = 0; inicio < itens.length; inicio += tamanhoLote) {
      final fim = (inicio + tamanhoLote < itens.length)
          ? inicio + tamanhoLote
          : itens.length;

      final lote = itens.sublist(inicio, fim);

      await db.transaction((transacao) async {
        final batch = transacao.batch();

        for (final item in lote) {
          batch.insert(
            _tabela,
            _converterItem(item, provedorId),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        await batch.commit(noResult: true);
      });

      totalSalvo += lote.length;
    }

    return totalSalvo;
  }

  /// Consulta uma página do catálogo.
  Future<List<Map<String, Object?>>> buscarPagina({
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

    final condicoes = <String>['provedor_id = ?'];
    final argumentos = <Object?>[provedorId];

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

  /// Retorna a quantidade de registros do provedor.
  Future<int> contarItens({
    String provedorId = 'padrao',
    String? tipo,
  }) async {
    final db = await database;

    final resultado = await db.rawQuery(
      tipo == null
          ? 'SELECT COUNT(*) AS total FROM $_tabela WHERE provedor_id = ?'
          : 'SELECT COUNT(*) AS total FROM $_tabela WHERE provedor_id = ? AND tipo = ?',
      tipo == null ? [provedorId] : [provedorId, tipo],
    );

    return Sqflite.firstIntValue(resultado) ?? 0;
  }

  /// Remove somente o catálogo do provedor informado.
  Future<int> limparCatalogo({
    String provedorId = 'padrao',
  }) async {
    final db = await database;

    return db.delete(
      _tabela,
      where: 'provedor_id = ?',
      whereArgs: [provedorId],
    );
  }

  /// Fecha a conexão com o banco.
  Future<void> fechar() async {
    final db = _database;

    _database = null;

    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
