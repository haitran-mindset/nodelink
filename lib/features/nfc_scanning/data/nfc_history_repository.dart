import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../../core/database/app_database.dart';
import '../../../core/services/nfc/nfc.dart';
import 'nfc_history_dao.dart';

enum NfcHistoryOrigin { scan, imported }

enum NfcCardCategory {
  general('General'),
  access('Access / Door'),
  parking('Parking'),
  elevator('Elevator'),
  businessCard('Business Card'),
  wifi('Wi-Fi');

  const NfcCardCategory(this.label);
  final String label;
}

class NfcHistoryEntry {
  const NfcHistoryEntry({
    required this.id,
    required this.name,
    required this.notes,
    required this.createdAt,
    required this.origin,
    required this.scan,
    this.category = NfcCardCategory.general,
    this.customerName = '',
    this.customerPhone = '',
    this.copiesMade = 0,
  });

  final String id;
  final String name;
  final String notes;
  final DateTime createdAt;
  final NfcHistoryOrigin origin;
  final NfcSessionResult scan;
  final NfcCardCategory category;
  final String customerName;
  final String customerPhone;
  final int copiesMade;

  String get originLabel =>
      origin == NfcHistoryOrigin.scan ? 'Scan' : 'Imported';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'origin': origin.name,
    'category': category.name,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'copiesMade': copiesMade,
    'dump': jsonDecode(NfcDataTools.dumpJson(scan)),
  };

  factory NfcHistoryEntry.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(value['id'] as String) ||
        value['name'] is! String ||
        value['notes'] is! String ||
        value['createdAt'] is! String) {
      throw const FormatException('Invalid NFC history entry.');
    }
    final customerName = value['customerName'] is String
        ? (value['customerName'] as String).trim()
        : '';
    final customerPhone = value['customerPhone'] is String
        ? (value['customerPhone'] as String).trim()
        : '';
    validateText(
      value['name'] as String,
      value['notes'] as String,
      customerName: customerName,
      customerPhone: customerPhone,
    );
    final date = DateTime.tryParse(value['createdAt'] as String);
    final origins = NfcHistoryOrigin.values.where(
      (origin) => origin.name == value['origin'],
    );
    if (date == null || origins.isEmpty) {
      throw const FormatException('Invalid history metadata.');
    }
    final category = NfcCardCategory.values.firstWhere(
      (c) => c.name == value['category'],
      orElse: () => NfcCardCategory.general,
    );
    final rawCopies = value['copiesMade'];
    final copiesMade = rawCopies is int && rawCopies >= 0 ? rawCopies : 0;
    return NfcHistoryEntry(
      id: value['id'] as String,
      name: value['name'] as String,
      notes: value['notes'] as String,
      createdAt: date,
      origin: origins.single,
      scan: NfcDumpImporter.parse(jsonEncode(value['dump'])),
      category: category,
      customerName: customerName,
      customerPhone: customerPhone,
      copiesMade: copiesMade,
    );
  }

  static void validateText(
    String name,
    String notes, {
    String customerName = '',
    String customerPhone = '',
  }) {
    if (name.trim().isEmpty ||
        name.length > 80 ||
        notes.length > 2000 ||
        customerName.length > 80 ||
        customerPhone.length > 32) {
      throw const FormatException(
        'Use a name of 1–80 characters, customer up to 80 characters, phone up to 32 characters, and notes up to 2000 characters.',
      );
    }
  }
}

/// Business-logic repository for saved NFC cards, customer metadata, and
/// JSON backups. Delegates all SQLite operations to [NfcHistoryDao].
class NfcHistoryRepository {
  NfcHistoryRepository({
    Future<Directory> Function()? directory,
    NfcHistoryDao? dao,
    this.maxEntries = defaultMaxEntries,
  }) : _dao = dao ?? NfcHistoryDao(AppDatabase(directory: directory));

  static const defaultMaxEntries = 1000;
  static const maxStorageBytes = 16 * 1024 * 1024;

  final NfcHistoryDao _dao;
  final int maxEntries;
  Future<void> _pending = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  NfcHistoryEntry _fromRow(Map<String, Object?> row) {
    final origin = NfcHistoryOrigin.values.firstWhere(
      (o) => o.name == row['origin'],
      orElse: () => NfcHistoryOrigin.scan,
    );
    final category = NfcCardCategory.values.firstWhere(
      (c) => c.name == row['category'],
      orElse: () => NfcCardCategory.general,
    );
    final date = DateTime.tryParse((row['created_at'] as String?) ?? '');
    if (date == null) {
      throw const FormatException('Invalid timestamp in NFC history database.');
    }
    final dumpJson = row['dump_json'] as String? ?? '';
    return NfcHistoryEntry(
      id: row['id'] as String,
      name: row['name'] as String,
      notes: (row['notes'] as String?) ?? '',
      createdAt: date,
      origin: origin,
      scan: NfcDumpImporter.parse(dumpJson),
      category: category,
      customerName: (row['customer_name'] as String?) ?? '',
      customerPhone: (row['customer_phone'] as String?) ?? '',
      copiesMade: (row['copies_made'] as int?) ?? 0,
    );
  }

  Map<String, Object?> _toRow(NfcHistoryEntry entry) => {
    'id': entry.id,
    'name': entry.name,
    'notes': entry.notes,
    'created_at': entry.createdAt.toUtc().toIso8601String(),
    'origin': entry.origin.name,
    'category': entry.category.name,
    'customer_name': entry.customerName,
    'customer_phone': entry.customerPhone,
    'copies_made': entry.copiesMade,
    'uid': (entry.scan.tag.uid ?? '').trim().toUpperCase(),
    'dump_json': NfcDataTools.dumpJson(entry.scan),
  };

  Future<void> close() => _serial(_dao.close);

  Future<List<NfcHistoryEntry>> list() => _serial(() async {
    final rows = await _dao.queryAll();
    return List.unmodifiable(rows.map(_fromRow).toList());
  });

  /// Finds existing saved cards that match the given [uid] (case-insensitive).
  Future<List<NfcHistoryEntry>> findByUid(String uid) => _serial(() async {
    final normalized = uid.trim().toUpperCase();
    if (normalized.isEmpty) return const [];
    final rows = await _dao.queryByUid(normalized);
    return List.unmodifiable(rows.map(_fromRow).toList());
  });

  Future<NfcHistoryEntry> add(
    NfcSessionResult scan, {
    required String name,
    String notes = '',
    required NfcHistoryOrigin origin,
    NfcCardCategory category = NfcCardCategory.general,
    String customerName = '',
    String customerPhone = '',
  }) => _serial(() async {
    NfcHistoryEntry.validateText(
      name,
      notes,
      customerName: customerName,
      customerPhone: customerPhone,
    );
    final snapshot = NfcDumpImporter.parse(NfcDataTools.dumpJson(scan));
    if (await _dao.count() >= maxEntries) {
      throw FormatException(
        'History contains $maxEntries entries. Delete one before saving.',
      );
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final entry = NfcHistoryEntry(
      id: id,
      name: name.trim(),
      notes: notes,
      createdAt: DateTime.now().toUtc(),
      origin: origin,
      scan: snapshot,
      category: category,
      customerName: customerName.trim(),
      customerPhone: customerPhone.trim(),
    );
    await _dao.insert(_toRow(entry));
    return entry;
  });

  Future<void> update(
    String id, {
    required String name,
    required String notes,
    NfcCardCategory? category,
    String? customerName,
    String? customerPhone,
    NfcSessionResult? scan,
  }) => _serial(() async {
    final existingRow = await _dao.queryById(id);
    if (existingRow == null) {
      throw const FormatException('History entry no longer exists.');
    }
    final old = _fromRow(existingRow);
    final nextCustomer = (customerName ?? old.customerName).trim();
    final nextPhone = (customerPhone ?? old.customerPhone).trim();
    NfcHistoryEntry.validateText(
      name,
      notes,
      customerName: nextCustomer,
      customerPhone: nextPhone,
    );
    final nextScan = scan == null
        ? old.scan
        : NfcDumpImporter.parse(NfcDataTools.dumpJson(scan));
    final updated = NfcHistoryEntry(
      id: old.id,
      name: name.trim(),
      notes: notes,
      createdAt: old.createdAt,
      origin: old.origin,
      scan: nextScan,
      category: category ?? old.category,
      customerName: nextCustomer,
      customerPhone: nextPhone,
      copiesMade: old.copiesMade,
    );
    await _dao.update(id, _toRow(updated));
  });

  Future<void> incrementCopies(String id, {int delta = 1}) => _serial(() async {
    if (delta < 1) return;
    await _dao.incrementCopies(id, delta);
  });

  Future<void> remove(String id) => _serial(() => _dao.delete(id));

  Future<void> removeMany(Iterable<String> ids) => _serial(() async {
    final uniqueIds = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (uniqueIds.isEmpty) return;
    await _dao.deleteMany(uniqueIds);
  });

  Future<String> exportBackupJson() => _serial(() async {
    final rows = await _dao.queryAll();
    final entries = rows.map(_fromRow).toList();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'entries': entries.map((entry) => entry.toJson()).toList(),
    });
  });

  /// Validates and imports an exported `nfc-history-backup.json` file.
  /// Merges new entries (deduplicating by ID) unless [replace] is true.
  /// Returns the number of newly added/restored entries.
  Future<int> importBackupJson(
    String rawJson, {
    bool replace = false,
  }) => _serial(() async {
    if (utf8.encode(rawJson).length > maxStorageBytes) {
      throw const FormatException('Backup file exceeds storage limit.');
    }
    final value = jsonDecode(rawJson);
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['entries'] is! List) {
      throw const FormatException(
        'Invalid NFC history backup file. Existing data was not changed.',
      );
    }
    final incoming = (value['entries'] as List)
        .map(NfcHistoryEntry.fromJson)
        .toList();
    if (incoming.map((e) => e.id).toSet().length != incoming.length) {
      throw const FormatException('Backup contains duplicate entry IDs.');
    }
    return _dao.importRows(
      incoming.map(_toRow).toList(growable: false),
      replace: replace,
      maxEntries: maxEntries,
    );
  });
}
