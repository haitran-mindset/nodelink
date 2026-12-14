import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Marks subtrees hosted inside the persistent [StatefulNavigationShell] so
/// [PageFrame] does not render a duplicate [NavigationBar].
class AppShellScope extends InheritedWidget {
  const AppShellScope({super.key, required super.child});

  static bool isHosted(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppShellScope>() != null;

  @override
  bool updateShouldNotify(AppShellScope oldWidget) => false;
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.navigationIndex,
    this.titleIcon,
    this.titleLeading,
    this.scrollController,
  });

  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final int? navigationIndex;
  final IconData? titleIcon;
  final Widget? titleLeading;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final showOwnNavigation =
        navigationIndex != null && !AppShellScope.isHosted(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: Navigator.canPop(context) ? 0 : 22,
        title: Row(
          children: [
            if (titleLeading != null) ...[
              titleLeading!,
              const SizedBox(width: 10),
            ] else if (titleIcon != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(titleIcon, color: colors.onPrimary, size: 20),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ],
        ),
        actions: actions == null
            ? null
            : [...actions!, const SizedBox(width: 10)],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
              itemCount: children.length,
              separatorBuilder: (_, _) => const SizedBox(height: 20),
              itemBuilder: (_, index) => children[index],
            ),
          ),
        ),
      ),
      bottomNavigationBar: !showOwnNavigation
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.outlineVariant)),
              ),
              child: NavigationBar(
                selectedIndex: navigationIndex!,
                onDestinationSelected: (index) {
                  if (index == navigationIndex) return;
                  context.go(const ['/', '/devices', '/settings'][index]);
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
    );
  }
}
