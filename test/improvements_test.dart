import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nodelink/app/app.dart';
import 'package:nodelink/app/preferences/app_preferences.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/errors/error_message.dart';
import 'package:nodelink/core/networking/api_client.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/mqtt/mqtt_service.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_data_tools_controller.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_history_provider.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_dump_exporter.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_history_repository.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_history_screen.dart';

import 'support/mock_ble_adapter.dart';

class _InMemoryCredentialStore extends CredentialStore {
  _InMemoryCredentialStore({this.access}) : super(const FlutterSecureStorage());

  String? access;
  int clearCalls = 0;

  @override
  Future<String?> accessToken() async => access;

  @override
  Future<void> save(String access, String refresh) async {
    this.access = access;
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    access = null;
  }
}

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _CapturingBackupExporter extends NfcDumpExporter {
  String? savedContents;
  String? savedFileName;

  @override
  Future<bool> save(
    String contents, {
    required String fileName,
    required bool json,
  }) async {
    savedContents = contents;
    savedFileName = fileName;
    return true;
  }
}

void main() {
  group('formatUserError', () {
    test('strips technical prefixes and formats structured errors', () {
      expect(
        formatUserError(StateError('Bluetooth is off')),
        'Bluetooth is off',
      );
      expect(formatUserError(const FormatException('Bad hex')), 'Bad hex');
      expect(
        formatUserError(TimeoutException(null)),
        'The operation timed out. Try again.',
      );
      expect(
        formatUserError(PlatformException(code: 'ERR', message: 'NFC busy')),
        'NFC busy',
      );
      expect(
        formatUserError(
          DioException(
            requestOptions: RequestOptions(path: '/devices'),
            type: DioExceptionType.connectionTimeout,
          ),
        ),
        'The network request timed out. Try again.',
      );
    });
  });

  group('ApiClient QueuedInterceptor refresh', () {
    test('concurrent 401 requests trigger only one refresh call', () async {
      final creds = _InMemoryCredentialStore(access: 'expired-token');
      var refreshCount = 0;
      final client = ApiClient(
        Uri.parse('https://api.example.com'),
        creds,
        refresh: () async {
          refreshCount++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await creds.save('fresh-token', 'refresh-token');
        },
      );
      client.dio.httpClientAdapter = _StubHttpAdapter((options) async {
        if (options.headers['Authorization'] == 'Bearer fresh-token') {
          return ResponseBody.fromString('{"ok":true}', 200);
        }
        return ResponseBody.fromString('{"error":"unauthorized"}', 401);
      });

      final responses = await Future.wait([
        client.dio.get<String>('/a'),
        client.dio.get<String>('/b'),
      ]);

      expect(refreshCount, 1);
      expect(creds.clearCalls, 0);
      expect(responses.map((r) => r.statusCode), [200, 200]);
      client.dispose();
    });
  });

  group('AppPreferencesStore & Theme persistence', () {
    test('persists theme mode across container restarts', () async {
      final tempDir = await Directory.systemTemp.createTemp('nodelink_prefs_');
      addTearDown(() => tempDir.delete(recursive: true));
      final store = AppPreferencesStore(directory: () async => tempDir);

      final first = ProviderContainer(
        overrides: [appPreferencesStoreProvider.overrideWithValue(store)],
      );
      first.read(themeProvider.notifier).set(ThemeMode.dark);
      await store.load();
      first.dispose();

      final second = ProviderContainer(
        overrides: [appPreferencesStoreProvider.overrideWithValue(store)],
      );
      second.read(themeProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(second.read(themeProvider), ThemeMode.dark);
      second.dispose();
    });
  });

  group('NodeLinkApp lifecycle & StatefulShellRoute', () {
    testWidgets(
      'paused stops scan without tearing down BLE; detached invalidates BLE',
      (tester) async {
        final adapter = MockBleAdapter();
        var bleCreations = 0;
        late BleService activeService;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleProvider.overrideWith((ref) {
                bleCreations++;
                activeService = BleService(adapter);
                ref.onDispose(() => unawaited(activeService.dispose()));
                return activeService;
              }),
              adapterProvider.overrideWith(
                (ref) => Stream.value(BluetoothAdapterState.on),
              ),
            ],
            child: const NodeLinkApp(),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(NodeLinkApp)),
        );
        container.read(bleProvider);
        expect(bleCreations, 1);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(bleCreations, 1);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.detached,
        );
        await tester.pump();
        container.read(bleProvider);
        expect(bleCreations, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await adapter.dispose();
      },
    );

    testWidgets('Settings displays live backend and MQTT diagnostics', (
      tester,
    ) async {
      final api = ApiClient(
        Uri.parse('https://iot.example.com'),
        _InMemoryCredentialStore(),
      );
      final mqtt = MqttService();
      addTearDown(() async {
        api.dispose();
        await mqtt.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adapterProvider.overrideWith(
              (ref) => Stream.value(BluetoothAdapterState.on),
            ),
            apiClientProvider.overrideWithValue(api),
            mqttServiceProvider.overrideWithValue(mqtt),
          ],
          child: const NodeLinkApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Connection diagnostics'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Connection diagnostics'));
      await tester.pumpAndSettle();
      expect(
        find.text('Configured (https://iot.example.com)'),
        findsOneWidget,
      );
      expect(find.text('Configured'), findsOneWidget);
    });
  });

  group('NfcDataToolsController', () {
    test('converts hex bytes and reports malformed input', () {
      final controller = NfcDataToolsController();
      addTearDown(controller.dispose);

      controller.convert('48 69');
      expect(controller.error, isNull);
      expect(controller.bytes, [0x48, 0x69]);

      controller.convert('ZZ');
      expect(controller.bytes, isNull);
      expect(controller.error, isNotNull);
    });
  });

  group('NfcHistory origin filters and backup export', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    testWidgets('filters by Scan/Imported and exports JSON backup', (
      tester,
    ) async {
      final tempDir = Directory.systemTemp.createTempSync('nodelink_hist_');
      final repo = NfcHistoryRepository(directory: () async => tempDir);
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'NTAG215',
          uid: 'AA:BB',
          technologies: ['Ndef'],
          ndefAvailable: true,
        ),
      );
      await tester.runAsync(() async {
        await repo.add(scan, name: 'Front Door', origin: NfcHistoryOrigin.scan);
        await repo.add(
          scan,
          name: 'Lab Dump',
          origin: NfcHistoryOrigin.imported,
        );
      });
      final exporter = _CapturingBackupExporter();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcHistoryRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(home: NfcHistoryScreen(exporter: exporter)),
        ),
      );
      for (var attempt = 0; attempt < 50; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pumpAndSettle();
        if (find.text('Updating history…').evaluate().isEmpty &&
            find.text('Front Door').evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.text('Front Door'), findsOneWidget);
      expect(find.text('Lab Dump'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Front Door'), findsOneWidget);
      expect(find.text('Lab Dump'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Imported'));
      await tester.pumpAndSettle();
      expect(find.text('Front Door'), findsNothing);
      expect(find.text('Lab Dump'), findsOneWidget);

      await tester.tap(find.byTooltip('Export history backup'));
      for (var attempt = 0; attempt < 50; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pumpAndSettle();
        if (exporter.savedFileName != null) break;
      }
      expect(exporter.savedFileName, 'nfc-history-backup.json');
      final decoded =
          jsonDecode(exporter.savedContents!) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      expect((decoded['entries'] as List), hasLength(2));
      await tester.runAsync(() => repo.close());
    });
  });
}
