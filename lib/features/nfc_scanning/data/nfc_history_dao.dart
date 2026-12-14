import 'package:sqflite/sqflite.dart' as sqflite;

import '../../../core/database/app_database.dart';

/// Pure SQLite Data Access Object for the `nfc_history` table.
class NfcHistoryDao {
  NfcHistoryDao(this._database);

  final AppDatabase _database;
  static const _table = AppDatabase.nfcHistoryTable;

  Future<List<Map<String, Object?>>> queryAll() async {
    final db = await _database.open();
    return db.query(_table, orderBy: 'created_at DESC');
  }

  Future<List<Map<String, Object?>>> queryByUid(String normalizedUid) async {
    final db = await _database.open();
    return db.query(
      _table,
      where: 'uid = ?',
      whereArgs: [normalizedUid],
      orderBy: 'created_at DESC',
    );
  }

  Future<Map<String, Object?>?> queryById(String id) async {
    final db = await _database.open();
    final rows = await db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<int> count() async {
    final db = await _database.open();
    return sqflite.Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM $_table'),
        ) ??
        0;
  }

  Future<void> insert(Map<String, Object?> row) async {
    final db = await _database.open();
    await db.insert(
      _table,
      row,
      conflictAlgorithm: sqflite.ConflictAlgorithm.abort,
    );
  }

  Future<void> update(String id, Map<String, Object?> row) async {
    final db = await _database.open();
    await db.update(_table, row, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> incrementCopies(String id, int delta) async {
    final db = await _database.open();
    await db.rawUpdate(
      'UPDATE $_table SET copies_made = copies_made + ? WHERE id = ?',
      [delta, id],
    );
  }

  Future<void> delete(String id) async {
    final db = await _database.open();
    await db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteMany(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await _database.open();
    await db.transaction((txn) async {
      final placeholders = List.filled(ids.length, '?').join(', ');
      await txn.delete(_table, where: 'id IN ($placeholders)', whereArgs: ids);
    });
  }

  /// Atomically imports backup rows, merging new IDs or replacing all rows.
  /// Returns the number of newly inserted rows.
  Future<int> importRows(
    List<Map<String, Object?>> rows, {
    required bool replace,
    required int maxEntries,
  }) async {
    final db = await _database.open();
    return db.transaction((txn) async {
      if (replace) {
        if (rows.length > maxEntries) {
          throw const FormatException(
            'Backup exceeds the maximum number of history entries.',
          );
        }
        await txn.delete(_table);
        for (final row in rows) {
          await txn.insert(_table, row);
        }
        return rows.length;
      }
      final existingRows = await txn.query(_table, columns: ['id']);
      final existingIds = existingRows.map((r) => r['id'] as String).toSet();
      final toAdd = rows
          .where((row) => !existingIds.contains(row['id'] as String))
          .toList();
      if (existingIds.length + toAdd.length > maxEntries) {
        throw FormatException(
          'Importing ${toAdd.length} entries would exceed the $maxEntries-entry limit.',
        );
      }
      for (final row in toAdd) {
        await txn.insert(_table, row);
      }
      return toAdd.length;
    });
  }

  Future<void> close() => _database.close();
}
