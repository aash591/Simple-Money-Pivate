import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/content_end_float_location.dart';
import 'package:simple_money/ui/components/liquid_glass_nav_bar.dart';
import 'package:simple_money/ui/components/nav_icon_motion.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

const _destinations = [
  LiquidGlassDestination(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
    motion: NavIconMotion.home,
  ),
  LiquidGlassDestination(
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long,
    label: 'Transactions',
    motion: NavIconMotion.transactions,
  ),
  LiquidGlassDestination(
    icon: Icons.pie_chart_outline,
    selectedIcon: Icons.pie_chart,
    label: 'Budgets',
    motion: NavIconMotion.budgets,
  ),
  LiquidGlassDestination(
    icon: Icons.more_horiz,
    selectedIcon: Icons.more_horiz,
    label: 'More',
    motion: NavIconMotion.more,
  ),
];

final _capsule = find.byKey(const Key('liquid-nav-capsule'));
Finder _tab(int i) => find.byKey(ValueKey('nav-destination-$i'));

void main() {
  testWidgets(
    'phone margins unchanged; tablets and desktop center a compact capsule',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var selected = 0;
      final calls = <int>[];
      Widget app() => MaterialApp(
        theme: appTheme(Brightness.dark),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            bottomNavigationBar: LiquidGlassNavBar(
              selectedIndex: selected,
              onDestinationSelected: (i) => setState(() {
                selected = i;
                calls.add(i);
              }),
              destinations: _destinations,
            ),
          ),
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(tester.getSize(_capsule), const Size(358, 53));
      expect(tester.getCenter(_capsule).dx, 195);
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(selected, 1);
      for (final width in [500.0, 719.0, 720.0, 1024.0, 1920.0, 390.0]) {
        tester.view.physicalSize = Size(width, 844);
        await tester.pumpAndSettle();
        final targetWidth = width >= 720
            ? 420.0
            : (width - 32).clamp(0, 520).toDouble();
        expect(tester.getSize(_capsule), Size(targetWidth, 53));
        expect(tester.getCenter(_capsule).dx, width / 2);
        expect(
          tester
              .widget<LiquidGlassNavBar>(find.byType(LiquidGlassNavBar))
              .selectedIndex,
          1,
        );
      }
      await tester.dragFrom(
        tester.getCenter(_tab(0)),
        tester.getCenter(_tab(3)) - tester.getCenter(_tab(0)),
      );
      await tester.pumpAndSettle();
      expect(selected, 3);
      expect(calls, [1, 3]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'desktop Tab, Enter, Space and mouse use one semantic target per tab',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final strategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
      final semantics = tester.ensureSemantics();
      int selected = 0;
      final calls = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              bottomNavigationBar: LiquidGlassNavBar(
                selectedIndex: selected,
                onDestinationSelected: (i) => setState(() {
                  selected = i;
                  calls.add(i);
                }),
                destinations: _destinations,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final dest in _destinations) {
        expect(find.bySemanticsLabel(dest.label), findsOneWidget);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(find.byKey(const ValueKey('nav-focus-0')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(find.byKey(const ValueKey('nav-focus-1')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selected, 1);
      expect(find.byKey(const ValueKey('nav-focus-1')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(find.byKey(const ValueKey('nav-focus-2')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(selected, 2);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(_tab(3)));
      await mouse.moveTo(tester.getCenter(_tab(3)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-hover-3')), findsOneWidget);
      await mouse.down(tester.getCenter(_tab(3)));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(selected, 3);
      expect(calls, [1, 2, 3]);
      // Resizing doesn't remount the tab focus or reset selection.
      tester.view.physicalSize = const Size(800, 900);
      await tester.pumpAndSettle();
      expect(selected, 3);
      expect(find.byKey(const ValueKey('nav-focus-3')), findsNothing);
      // Keyboard activation after mouse focus makes the visible keyboard
      // indicator return without changing the selected destination.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-focus-3')), findsOneWidget);
      expect(calls, [1, 2, 3]);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  for (final style in AppStyle.values) {
    testWidgets(
      '${style.name}: web press frost and shared jelly follow mouse drag',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        var selected = 0;
        final calls = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(Brightness.dark, style: style),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                extendBody: true,
                body: const ColoredBox(color: Colors.deepPurple),
                bottomNavigationBar: LiquidGlassNavBar(
                  selectedIndex: selected,
                  onDestinationSelected: (i) => setState(() {
                    selected = i;
                    calls.add(i);
                  }),
                  destinations: _destinations,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final pill = find.byKey(const Key('liquid-nav-pill'));
        final frost = find.byKey(const Key('liquid-nav-frosted-press'));
        double position() => tester.widget<Positioned>(pill).left!;
        double stretch() => tester
            .widget<Transform>(
              find.descendant(of: pill, matching: find.byType(Transform)).first,
            )
            .transform
            .storage[0];
        final resting = position();
        expect(stretch(), closeTo(1, .001));
        expect(frost, findsNothing);
        if (kIsWeb && style != AppStyle.simple) {
          final surface = tester.widget<DecoratedBox>(
            find.byKey(const Key('liquid-nav-frosted-surface')),
          );
          final wash = (surface.decoration as ShapeDecoration).color!;
          expect(wash.a, closeTo(.10, .001));
        }
        final strategy = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nav-focus-0')), findsOneWidget);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.down(tester.getCenter(_tab(0)));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 160));
        expect(
          frost,
          kIsWeb && style != AppStyle.simple ? findsOneWidget : findsNothing,
        );
        if (style == AppStyle.simple)
          expect(find.byType(BackdropFilter), findsNothing);
        expect(stretch(), greaterThan(1.05));
        expect(find.byKey(const Key('nav-focus-0')), findsNothing);
        await mouse.moveTo(tester.getCenter(_tab(1)));
        await tester.pump(const Duration(milliseconds: 16));
        await mouse.moveTo(tester.getCenter(_tab(2)));
        await tester.pump(const Duration(milliseconds: 16));
        expect(position(), greaterThan(resting + 150));
        // Moving the pill is a preview; the page changes only when released.
        expect(calls, isEmpty);
        await mouse.moveTo(tester.getCenter(_tab(3)));
        await tester.pump(const Duration(milliseconds: 16));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(selected, 3);
        expect(calls, [3]);
        expect(frost, findsNothing);
        expect(position(), closeTo(resting + 312, .01));
        expect(stretch(), closeTo(1, .001));
        // A cancelled mouse drag returns to the same selected tab.
        await mouse.down(tester.getCenter(_tab(3)));
        await mouse.moveTo(tester.getCenter(_tab(1)));
        await tester.pump(const Duration(milliseconds: 16));
        await mouse.cancel();
        await tester.pumpAndSettle();
        expect(calls, [3]);
        expect(position(), closeTo(resting + 312, .01));
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('end FAB follows content gutter while preserving vertical offset and safe insets', () {
    ScaffoldPrelayoutGeometry geometry(
      double width, {
      TextDirection direction = TextDirection.ltr,
      EdgeInsets insets = EdgeInsets.zero,
    }) => ScaffoldPrelayoutGeometry(
      bottomSheetSize: Size.zero,
      contentBottom: 740,
      contentTop: 0,
      floatingActionButtonSize: const Size(56, 56),
      minInsets: insets,
      minViewPadding: insets,
      scaffoldSize: Size(width, 800),
      snackBarSize: Size.zero,
      materialBannerSize: Size.zero,
      textDirection: direction,
    );
    const location = ContentEndFloatLocation(maxContentWidth: 620);
    for (final width in [390.0, 620.0]) {
      final g = geometry(width);
      expect(
        location.getOffset(g),
        FloatingActionButtonLocation.endFloat.getOffset(g),
      );
    }
    final desktop = geometry(1440);
    final base = FloatingActionButtonLocation.endFloat.getOffset(desktop);
    expect(location.getOffset(desktop), Offset(base.dx - 410, base.dy));
    final rtl = geometry(1440, direction: TextDirection.rtl);
    final rtlBase = FloatingActionButtonLocation.endFloat.getOffset(rtl);
    expect(location.getOffset(rtl), Offset(rtlBase.dx + 410, rtlBase.dy));
    final landscape = geometry(640, insets: const EdgeInsets.only(right: 30));
    expect(
      location.getOffset(landscape),
      FloatingActionButtonLocation.endFloat.getOffset(landscape),
    );
    const homeWide = ContentEndFloatLocation(maxContentWidth: 1480);
    expect(homeWide.getOffset(desktop), base);
  });
}
