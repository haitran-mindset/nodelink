import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/ble_pairing/presentation/device_screen.dart';
import '../features/ble_pairing/presentation/scan_screen.dart';
import '../features/dashboard/presentation/home_screen.dart';
import '../features/device_management/presentation/devices_screen.dart';
import '../features/device_onboarding/domain/device_identity.dart';
import '../features/nfc_scanning/presentation/nfc_screen.dart';
import '../features/qr_studio/presentation/qr_studio_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../shared/widgets/page_frame.dart';
import 'providers.dart';
import 'theme/app_theme.dart';

GoRouter createAppRouter() => GoRouter(
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, navigationShell) =>
          _AppNavigationShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/', builder: (_, _) => const HomeScreen())],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/devices', builder: (_, _) => const DevicesScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const SettingsScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/scan',
      builder: (_, state) => ScanScreen(
        service: state.uri.queryParameters['service'] ?? '',
        hint: state.extra as DeviceIdentity?,
      ),
    ),
    GoRoute(path: '/qr', builder: (_, _) => const QrStudioScreen()),
    GoRoute(path: '/nfc', builder: (_, _) => const NfcScreen()),
    GoRoute(
      path: '/device',
      builder: (_, state) => DeviceScreen(
        id: state.uri.queryParameters['id'] ?? '',
        name: state.uri.queryParameters['name'] ?? 'BLE device',
        hint: state.extra as DeviceIdentity?,
      ),
    ),
  ],
);

class _AppNavigationShell extends StatelessWidget {
  const _AppNavigationShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AppShellScope(
      child: Scaffold(
        body: navigationShell,
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.outlineVariant)),
          ),
          child: NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: (index) {
              navigationShell.goBranch(
                index,
                initialLocation: index == navigationShell.currentIndex,
              );
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.grid_view_outlined),
                selectedIcon: Icon(Icons.grid_view_rounded),
                label: 'Overview',
              ),
              NavigationDestination(
                icon: Icon(Icons.devices_other_outlined),
                selectedIcon: Icon(Icons.devices_other_rounded),
                label: 'Devices',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune_rounded),
                label: 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NodeLinkApp extends ConsumerStatefulWidget {
  const NodeLinkApp({super.key});

  @override
  ConsumerState<NodeLinkApp> createState() => _NodeLinkAppState();
}

class _NodeLinkAppState extends ConsumerState<NodeLinkApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Stop active discovery/NFC sessions when backgrounded without tearing
      // down active BLE connections (e.g. during OS permission dialogs).
      unawaited(ref.read(scannerProvider.notifier).stop());
      unawaited(ref.read(nfcProvider).cancel());
    } else if (state == AppLifecycleState.detached) {
      unawaited(ref.read(scannerProvider.notifier).stop());
      unawaited(ref.read(nfcProvider).cancel());
      ref.invalidate(bleProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'NodeLink',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.create(Brightness.light),
    darkTheme: AppTheme.create(Brightness.dark),
    themeMode: ref.watch(themeProvider),
    routerConfig: _router,
  );
}
