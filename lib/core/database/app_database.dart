import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

/// Central SQLite database manager for NodeLink local persistence.
///
/// Owns connection lifecycle, schema creation, indexes, and future migrations
/// (`onUpgrade`) so feature repositories stay free of raw SQLite plumbing.
class AppDatabase {
  AppDatabase({
    Future<Directory> Function()? directory,
    sqflite.DatabaseFactory? databaseFactory,
  }) : _directory = directory ?? getApplicationSupportDirectory,
       _databaseFactory = databaseFactory ?? sqflite.databaseFactory;

  static const fileName = 'nodelink.db';
  static const version = 1;
  static const nfcHistoryTable = 'nfc_history';

  final Future<Directory> Function() _directory;
  final sqflite.DatabaseFactory _databaseFactory;
  sqflite.Database? _db;

  Future<sqflite.Database> open() async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;
    final dir = await _directory();
    await dir.create(recursive: true);
    final dbPath = p.join(dir.path, fileName);
    final db = await _databaseFactory.openDatabase(
      dbPath,
      options: sqflite.OpenDatabaseOptions(
        version: version,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    _db = db;
    return db;
  }

  Future<void> _onCreate(sqflite.Database db, int version) async {
    await db.execute('''
      CREATE TABLE $nfcHistoryTable (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        notes TEXT NOT NULL,
        created_at TEXT NOT NULL,
        origin TEXT NOT NULL,
        category TEXT NOT NULL,
        customer_name TEXT NOT NULL DEFAULT '',
        customer_phone TEXT NOT NULL DEFAULT '',
        copies_made INTEGER NOT NULL DEFAULT 0,
        uid TEXT NOT NULL DEFAULT '',
        dump_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_nfc_history_created_at ON $nfcHistoryTable(created_at DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_nfc_history_uid ON $nfcHistoryTable(uid)',
    );
    await db.execute(
      'CREATE INDEX idx_nfc_history_phone ON $nfcHistoryTable(customer_phone)',
    );
    await db.execute(
      'CREATE INDEX idx_nfc_history_category ON $nfcHistoryTable(category)',
    );
  }

  Future<void> _onUpgrade(
    sqflite.Database db,
    int oldVersion,
    int newVersion,
  ) async {
    // Reserved for future schema migrations.
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
