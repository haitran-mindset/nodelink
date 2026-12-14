import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'nfc_models.dart';

class MifareSectorKeyEntry {
  const MifareSectorKeyEntry({
    required this.sector,
    required this.keyHex,
    this.keyType = MifareKeyType.a,
  });

  final int sector;
  final String keyHex;
  final MifareKeyType keyType;

  Map<String, Object?> toJson() => {
    'sector': sector,
    'keyHex': keyHex.toUpperCase(),
    'keyType': keyType.name,
  };

  factory MifareSectorKeyEntry.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['sector'] is! int ||
        value['keyHex'] is! String) {
      throw const FormatException('Invalid sector key entry.');
    }
    final sector = value['sector'] as int;
    final keyHex = (value['keyHex'] as String).replaceAll(RegExp(r'\s'), '');
    if (sector < 0 ||
        sector >= 40 ||
        !RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(keyHex)) {
      throw const FormatException('Invalid sector key value.');
    }
    final keyType = value['keyType'] == 'b' ? MifareKeyType.b : MifareKeyType.a;
    return MifareSectorKeyEntry(
      sector: sector,
      keyHex: keyHex.toUpperCase(),
      keyType: keyType,
    );
  }
}

/// Authorized per-sector MIFARE Classic key profile supplied by card/system owner.
class MifareKeyProfile {
  MifareKeyProfile({
    required this.id,
    required this.name,
    this.defaultKeyHex = 'FFFFFFFFFFFF',
    this.defaultKeyType = MifareKeyType.a,
    List<MifareSectorKeyEntry> sectorKeys = const [],
  }) : sectorKeys = List.unmodifiable(sectorKeys);

  final String id;
  final String name;
  final String defaultKeyHex;
  final MifareKeyType defaultKeyType;
  final List<MifareSectorKeyEntry> sectorKeys;

  MifareReadRequest toReadRequest() => MifareReadRequest.withSectorKeys(
    sectorKeys: {
      for (final entry in sectorKeys)
        entry.sector: (keyHex: entry.keyHex, keyType: entry.keyType),
    },
    fallbackKeyHex: defaultKeyHex,
    fallbackKeyType: defaultKeyType,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'defaultKeyHex': defaultKeyHex.toUpperCase(),
    'defaultKeyType': defaultKeyType.name,
    'sectorKeys': sectorKeys.map((e) => e.toJson()).toList(),
  };

  factory MifareKeyProfile.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['name'] is! String ||
        value['defaultKeyHex'] is! String) {
      throw const FormatException('Invalid key profile.');
    }
    final defaultHex = (value['defaultKeyHex'] as String)
        .replaceAll(RegExp(r'\s'), '')
        .toUpperCase();
    if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(defaultHex)) {
      throw const FormatException('Invalid default key hex.');
    }
    final rawSectors = value['sectorKeys'];
    final sectors = rawSectors is List
        ? rawSectors.map(MifareSectorKeyEntry.fromJson).toList()
        : <MifareSectorKeyEntry>[];
    return MifareKeyProfile(
      id: value['id'] as String,
      name: (value['name'] as String).trim(),
      defaultKeyHex: defaultHex,
      defaultKeyType: value['defaultKeyType'] == 'b'
          ? MifareKeyType.b
          : MifareKeyType.a,
      sectorKeys: sectors,
    );
  }
}

/// Encrypted store for authorized MIFARE Classic key profiles.
class MifareKeyProfileStore {
  MifareKeyProfileStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _storageKey = 'nodelink_mifare_key_profiles_v1';
  static const maxProfiles = 30;

  final FlutterSecureStorage _storage;

  Future<List<MifareKeyProfile>> list() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return List.unmodifiable(decoded.map(MifareKeyProfile.fromJson));
    } on MissingPluginException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  Future<MifareKeyProfile> save({
    String? id,
    required String name,
    required String defaultKeyHex,
    MifareKeyType defaultKeyType = MifareKeyType.a,
    List<MifareSectorKeyEntry> sectorKeys = const [],
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 60) {
      throw const FormatException('Profile name must be 1–60 characters.');
    }
    final normalizedDefault = defaultKeyHex
        .replaceAll(RegExp(r'\s'), '')
        .toUpperCase();
    if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(normalizedDefault)) {
      throw const FormatException(
        'Default key must be 12 hexadecimal characters (6 bytes).',
      );
    }

    final existing = (await list()).toList();
    final profileId = id ?? _generateId();
    final profile = MifareKeyProfile(
      id: profileId,
      name: trimmedName,
      defaultKeyHex: normalizedDefault,
      defaultKeyType: defaultKeyType,
      sectorKeys: sectorKeys,
    );

    final index = existing.indexWhere((p) => p.id == profileId);
    if (index >= 0) {
      existing[index] = profile;
    } else {
      if (existing.length >= maxProfiles) {
        throw const FormatException(
          'Maximum of 30 key profiles reached. Delete one first.',
        );
      }
      existing.insert(0, profile);
    }
    await _persist(existing);
    return profile;
  }

  Future<void> remove(String id) async {
    final existing = (await list()).where((p) => p.id != id).toList();
    await _persist(existing);
  }

  Future<void> _persist(List<MifareKeyProfile> profiles) async {
    try {
      await _storage.write(
        key: _storageKey,
        value: jsonEncode(profiles.map((p) => p.toJson()).toList()),
      );
    } on MissingPluginException {
      // Ignore in widget tests without secure storage channel.
    }
  }

  static String _generateId() {
    final random = Random.secure();
    return List.generate(
      12,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
