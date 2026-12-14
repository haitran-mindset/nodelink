import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/shared/widgets/app_select.dart';

Widget app(
  Widget child, {
  double scale = 1,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: AppTheme.create(brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(20), child: child),
  ),
);

void main() {
  testWidgets(
    'selection returns false and follows externally controlled values',
    (tester) async {
      var value = true;
      var changes = 0;
      late StateSetter update;
      await tester.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return AppSelect<bool>(
                label: 'Key source',
                value: value,
                items: const [
                  SelectOption(value: true, label: 'Factory default'),
                  SelectOption(value: false, label: 'Custom key'),
                ],
                onChanged: (next) {
                  changes++;
                  setState(() => value = next!);
                },
              );
            },
          ),
        ),
      );
      await tester.tap(find.byType(AppSelect<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom key'));
      await tester.pumpAndSettle();
      expect(value, isFalse);
      expect(changes, 1);
      expect(find.text('Custom key'), findsOneWidget);
      update(() => value = true);
      await tester.pumpAndSettle();
      expect(find.text('Factory default'), findsOneWidget);
    },
  );

  testWidgets('short choices have no search and cancellation keeps value', (
    tester,
  ) async {
    var changes = 0;
    await tester.pumpWidget(
      app(
        AppSelect<int>(
          label: 'Format',
          value: 0,
          items: const [
            SelectOption(value: 0, label: 'HEX'),
            SelectOption(value: 1, label: 'ASCII'),
          ],
          onChanged: (_) => changes++,
        ),
      ),
    );
    await tester.tap(find.byType(AppSelect<int>));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('select-search')), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Close selection'));
    await tester.pumpAndSettle();
    expect(changes, 0);
    expect(find.text('HEX'), findsOneWidget);
  });

  testWidgets('disabled and empty selects never open a sheet', (tester) async {
    await tester.pumpWidget(
      app(
        Column(
          children: [
            const AppSelect<int>(
              label: 'Disabled',
              value: 1,
              items: [SelectOption(value: 1, label: 'One')],
              onChanged: null,
            ),
            AppSelect<int>(
              label: 'Empty',
              value: null,
              items: const [],
              onChanged: (_) => fail('Empty select changed'),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Disabled'));
    await tester.tap(find.text('Empty'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('heading and search stay fixed while the options scroll', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        AppSelect<int>(
          label: 'Sector',
          value: 0,
          items: List.generate(
            40,
            (i) => SelectOption(value: i, label: 'Sector $i'),
          ),
          onChanged: (_) {},
        ),
      ),
    );
    await tester.tap(find.byType(AppSelect<int>));
    await tester.pumpAndSettle();
    final heading = find.byKey(const ValueKey('select-heading'));
    final search = find.byKey(const ValueKey('select-search'));
    final headingY = tester.getTopLeft(heading).dy;
    final searchY = tester.getTopLeft(search).dy;
    await tester.drag(
      find.byKey(const ValueKey('select-options')),
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dy, headingY);
    expect(tester.getTopLeft(search).dy, searchY);
    await tester.enterText(search, '39');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dy, headingY);
    expect(tester.getTopLeft(search).dy, searchY);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'long choices are bounded, searchable, clearable and select distant items',
    (tester) async {
      int? value;
      await tester.pumpWidget(
        app(
          AppSelect<int>(
            label: 'Sector',
            value: 0,
            items: List.generate(
              256,
              (i) => SelectOption(value: i, label: 'Sector $i'),
            ),
            onChanged: (next) => value = next,
          ),
        ),
      );
      await tester.tap(find.byType(AppSelect<int>));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(tester.getSize(sheet).height, lessThanOrEqualTo(600 * 0.6 + 1));
      await tester.enterText(
        find.byKey(const ValueKey('select-search')),
        'No such sector',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching options'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('No matching options'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('select-search')),
        'Sector 255',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Sector 255'));
      await tester.pumpAndSettle();
      expect(value, 255);
    },
  );

  testWidgets('keyboard activates selection', (tester) async {
    await tester.pumpWidget(
      app(
        AppSelect<int>(
          label: 'Format',
          value: 0,
          items: const [
            SelectOption(value: 0, label: 'HEX'),
            SelectOption(value: 1, label: 'ASCII'),
          ],
          onChanged: (_) {},
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets(
    'short viewport with keyboard keeps pinned controls and scrollable options',
    (
      tester,
    ) async {
      tester.view.physicalSize = const Size(740, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        app(
          AppSelect<int>(
            label: 'Sector',
            value: 0,
            items: List.generate(
              40,
              (i) => SelectOption(value: i, label: 'Sector $i'),
            ),
            onChanged: (_) {},
          ),
        ),
      );
      await tester.tap(find.byType(AppSelect<int>));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('select-search')), '39');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Sector 39'),
        60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Sector 39'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'very small keyboard viewport preserves query and offers keyboard dismissal',
    (tester) async {
      tester.view.physicalSize = const Size(740, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        app(
          SingleChildScrollView(
            child: AppSelect<int>(
              label: 'Sector',
              value: 0,
              items: List.generate(
                40,
                (i) => SelectOption(value: i, label: 'Sector $i'),
              ),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.tap(find.byType(AppSelect<int>));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('select-search')), '39');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Hide keyboard'), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('select-search')))
            .controller!
            .text,
        '39',
      );
      expect(find.text('Sector 39'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'bounded selector supports narrow large text and keyboard ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          app(
            AppSelect<int>(
              label: 'Scanned memory block',
              value: 0,
              items: List.generate(
                64,
                (i) => SelectOption(
                  value: i,
                  label: 'Sector ${i ~/ 4} · Block $i',
                ),
              ),
              onChanged: (_) {},
            ),
            scale: 1.6,
            brightness: brightness,
          ),
        );
        await tester.tap(find.byType(AppSelect<int>));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('select-search')),
          'Block 63',
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(find.text('Sector 15 · Block 63'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Sector 15 · Block 63'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
