import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/ui/components/adaptive_sheet.dart';
import 'package:simple_money/ui/components/confirmation_alert.dart';
import 'package:simple_money/ui/components/desktop_back_shortcut.dart';
import 'package:simple_money/ui/components/liquid_glass_nav_bar.dart';
import 'package:simple_money/ui/components/sheet_bottom_anchor.dart';
import 'package:simple_money/ui/components/frosted_modal_surface.dart';
import 'package:simple_money/ui/transactions/amount_typing.dart';
import 'package:simple_money/ui/transactions/transaction_pages.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget host(WidgetBuilder builder) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showAdaptiveSheet<void>(context, builder: builder),
            child: const Text('Open sheet'),
          ),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester, WidgetBuilder builder) async {
    await tester.pumpWidget(host(builder));
    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'phone and wide sheet stay bottom-docked with responsive max width',
    (tester) async {
      viewport(tester, const Size(390, 844));
      await open(
        tester,
        (_) => const SheetPage(
          header: SheetHeader('Test sheet'),
          body: SizedBox(height: 100),
        ),
      );
      final surface = find.byType(FrostedModalSurface);
      final phone = tester.getRect(surface);
      expect(phone.width, closeTo(374, 1));
      expect(phone.bottom, closeTo(840, 1));
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      final wide = tester.getRect(surface);
      expect(wide.width, closeTo(560, 1));
      expect(wide.center.dx, closeTo(600, 1));
      expect(wide.bottom, closeTo(796, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wide sheet fits short viewport and keyboard; keeps draft and actions reachable',
    (tester) async {
      viewport(tester, const Size(1024, 500));
      await open(
        tester,
        (_) => SheetPage(
          header: const SheetHeader('Form'),
          body: const TextField(key: ValueKey('draft-field')),
          actions: TextButton(onPressed: () {}, child: const Text('Done')),
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('draft-field')),
        'unsaved',
      );
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 350);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final surface = tester.getRect(find.byType(FrostedModalSurface));
      expect(surface.bottom, lessThanOrEqualTo(150));
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('unsaved'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('nested wide sheets only close the top route', (tester) async {
    viewport(tester, const Size(1024, 768));
    await open(
      tester,
      (context) => SheetPage(
        header: const SheetHeader('Outer'),
        body: TextButton(
          onPressed: () => showAdaptiveSheet<void>(
            context,
            builder: (_) => const SheetPage(
              header: SheetHeader('Inner'),
              body: SizedBox(height: 36),
            ),
          ),
          child: const Text('Open inner'),
        ),
      ),
    );
    await tester.tap(find.text('Open inner'));
    await tester.pumpAndSettle();
    expect(AdaptiveSheetRoute.open.value, 2);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(AdaptiveSheetRoute.open.value, 1);
    expect(find.text('Outer'), findsOneWidget);
  });

  testWidgets(
    'wide tab sheet and stacked alert share a fixed dock above the nav',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      viewport(tester, const Size(1440, 900));
      final navKey = GlobalKey<NavigatorState>();
      var confirmed = false;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          builder: (context, child) =>
              DesktopBackShortcut(navigatorKey: navKey, child: child!),
          home: Builder(
            builder: (context) {
              SheetBottomAnchor.markNavigation(ModalRoute.of(context));
              return Scaffold(
                extendBody: true,
                bottomNavigationBar: LiquidGlassNavBar(
                  selectedIndex: 0,
                  onDestinationSelected: (_) {},
                  destinations: const [
                    LiquidGlassDestination(
                      icon: Icons.home,
                      selectedIcon: Icons.home,
                      label: 'Home',
                    ),
                    LiquidGlassDestination(
                      icon: Icons.more_horiz,
                      selectedIcon: Icons.more_horiz,
                      label: 'More',
                    ),
                  ],
                ),
                body: Center(
                  child: TextButton(
                    onPressed: () => showAdaptiveSheet<void>(
                      context,
                      builder: (outer) => SheetPage(
                        header: const SheetHeader('Outer'),
                        body: TextButton(
                          onPressed: () => showAdaptiveSheet<void>(
                            outer,
                            builder: (inner) => SheetPage(
                              header: const SheetHeader('Inner'),
                              body: TextButton(
                                onPressed: () async {
                                  confirmed = await showConfirmationAlert(
                                    inner,
                                    title: 'Delete record?',
                                    message: 'Synthetic record.',
                                  );
                                },
                                child: const Text('Open confirm'),
                              ),
                            ),
                          ),
                          child: const Text('Open inner'),
                        ),
                      ),
                    ),
                    child: const Text('Open sheet'),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final nav = find.byKey(const Key('liquid-nav-capsule'));
      final navRect = tester.getRect(nav);
      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      final surfaces = find.byType(FrostedModalSurface);
      final base = tester.getRect(surfaces.last);
      expect(
        base.bottom,
        closeTo(
          900 - SheetBottomAnchor.navClearance - SheetBottomAnchor.margin,
          1,
        ),
      );
      expect(base.bottom, lessThan(navRect.top));
      expect(tester.getRect(nav), navRect);
      await tester.tap(find.text('Open inner'));
      await tester.pumpAndSettle();
      expect(surfaces, findsNWidgets(2));
      expect(tester.getRect(surfaces.last).bottom, closeTo(base.bottom, 1));
      await tester.tap(find.text('Open confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Delete record?'), findsOneWidget);
      expect(tester.getRect(surfaces.last).bottom, closeTo(base.bottom, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(confirmed, false);
      expect(find.text('Delete record?'), findsNothing);
      expect(tester.getRect(surfaces.last).bottom, closeTo(base.bottom, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(surfaces, findsOneWidget);
      expect(tester.getRect(surfaces.last).bottom, closeTo(base.bottom, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(surfaces, findsNothing);
      expect(tester.getRect(nav), navRect);
      // A feature page pushed above tabs does not inherit a phantom nav gap.
      navKey.currentState!.push<void>(
        MaterialPageRoute(
          builder: (feature) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showAdaptiveSheet<void>(
                  feature,
                  builder: (_) => const SheetPage(
                    header: SheetHeader('Feature sheet'),
                    body: SizedBox(height: 80),
                  ),
                ),
                child: const Text('Open feature sheet'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open feature sheet'));
      await tester.pumpAndSettle();
      expect(tester.getRect(surfaces).bottom, closeTo(896, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tall wide tab sheet scrolls and keeps draft through keyboard insets',
    (tester) async {
      viewport(tester, const Size(1440, 900));
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              SheetBottomAnchor.markNavigation(ModalRoute.of(context));
              return Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showAdaptiveSheet<void>(
                      context,
                      builder: (_) => SheetPage(
                        header: const SheetHeader('Draft'),
                        body: const Column(
                          children: [
                            TextField(key: Key('tall-draft')),
                            SizedBox(height: 1000),
                            Text('Last item'),
                          ],
                        ),
                        actions: TextButton(
                          onPressed: () {},
                          child: const Text('Save'),
                        ),
                      ),
                    ),
                    child: const Text('Open tall'),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open tall'));
      await tester.pumpAndSettle();
      final surface = find.byType(FrostedModalSurface);
      final draft = find.byKey(const Key('tall-draft'));
      expect(tester.getRect(surface).bottom, closeTo(827, 1));
      await tester.enterText(draft, 'unsaved draft');
      final state = tester.state(draft);
      tester.view.viewInsets = const FakeViewPadding(bottom: 350);
      await tester.pumpAndSettle();
      expect(tester.getRect(surface).bottom, closeTo(546, 1));
      expect(tester.state(draft), same(state));
      expect(find.text('unsaved draft'), findsOneWidget);
      expect(tester.getRect(find.text('Save')).bottom, lessThan(550));
      await tester.ensureVisible(find.text('Last item'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Last item')).bottom, lessThan(550));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getRect(surface).bottom, closeTo(827, 1));
      expect(tester.state(draft), same(state));
      expect(find.text('unsaved draft'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wide transaction amount accepts hardware digits, operations, backspace and Enter',
    (tester) async {
      viewport(tester, const Size(1024, 768));
      String amount = '';
      String? operation;
      int submits = 0;
      await open(
        tester,
        (_) => StatefulBuilder(
          builder: (context, setState) => AmountPage(
            type: TransactionType.expense,
            amountText: amount,
            digits: 2,
            currency: 'INR',
            onDigit: (d) =>
                setState(() => amount = AmountTyping.digit(amount, d, 2)),
            onDecimalPoint: () =>
                setState(() => amount = AmountTyping.point(amount, 2)),
            onBackspace: () =>
                setState(() => amount = AmountTyping.backspace(amount)),
            onClear: () => setState(() => amount = ''),
            onOperation: (value) => operation = value,
            onBack: () {},
            onCancel: () {},
            onContinue: amount.isEmpty ? null : () => submits++,
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(submits, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpad1);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadDecimal);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpad3);
      await tester.pumpAndSettle();
      expect(amount, '12.3');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(amount, '12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
      expect(operation, '+');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(submits, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(amount, '');
      expect(tester.takeException(), isNull);
    },
  );
}
