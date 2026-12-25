import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/ui/components/adaptive_sheet.dart';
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
    'phone sheet stays bottom-docked, wide sheet centers with max width',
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
      expect(wide.center.dy, closeTo(400, 1));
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
