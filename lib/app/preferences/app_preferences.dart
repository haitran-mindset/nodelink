import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AppPreferencesData {
  const AppPreferencesData({this.themeMode = ThemeMode.system});

  final ThemeMode themeMode;

  AppPreferencesData copyWith({ThemeMode? themeMode}) =>
      AppPreferencesData(themeMode: themeMode ?? this.themeMode);

  Map<String, Object?> toJson() => {'version': 1, 'themeMode': themeMode.name};

  factory AppPreferencesData.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return const AppPreferencesData();
    final modeName = value['themeMode'];
    final themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == modeName,
      orElse: () => ThemeMode.system,
    );
    return AppPreferencesData(themeMode: themeMode);
  }
}

/// Lightweight atomic file store for UI preferences (theme).
class AppPreferencesStore {
  AppPreferencesStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  Future<void> _pending = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<File> _file() async =>
      File('${(await _directory()).path}/app-preferences-v1.json');

  Future<AppPreferencesData> load() => _serial(() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const AppPreferencesData();
      final raw = await file.readAsString();
      return AppPreferencesData.fromJson(jsonDecode(raw));
    } on MissingPluginException {
      return const AppPreferencesData();
    } on FormatException {
      return const AppPreferencesData();
    } on FileSystemException {
      return const AppPreferencesData();
    }
  });

  Future<void> update(
    AppPreferencesData Function(AppPreferencesData current) transform,
  ) => _serial(() async {
    try {
      final file = await _file();
      var current = const AppPreferencesData();
      if (await file.exists()) {
        try {
          current = AppPreferencesData.fromJson(
            jsonDecode(await file.readAsString()),
          );
        } on FormatException {
          current = const AppPreferencesData();
        }
      }
      final next = transform(current);
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      try {
        await temporary.writeAsString(jsonEncode(next.toJson()), flush: true);
        await temporary.rename(file.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    } on MissingPluginException {
      // Ignore in widget tests where path_provider is not registered.
    } on FileSystemException {
      // Non-critical UI preference persistence failure should not crash the app.
    }
  });
}
