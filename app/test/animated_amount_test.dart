import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/animated_amount.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/components/private_amount.dart';

Widget host(int value, {bool reduced = false, bool private = false}) {
  Widget amount = AnimatedAmount(value: value, format: (n) => 'INR $n');
  if (private) amount = PrivateAmount(label: 'Savings', child: amount);
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Scaffold(body: amount),
    ),
  );
}

void main() {
  String displayed(WidgetTester tester) {
    final staticAmount = find.byType(MoneyAmountText);
    if (staticAmount.evaluate().isNotEmpty) {
      return tester.widget<MoneyAmountText>(staticAmount).data!;
    }
    return tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AnimatedAmount),
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data ?? '')
        .join();
  }

  testWidgets('A newly shown or changed amount does not roll', (tester) async {
    await tester.pumpWidget(host(1500));
    expect(tester.hasRunningAnimations, isFalse);
    expect(displayed(tester), 'INR 1500');
    await tester.pumpWidget(host(-725));
    expect(tester.hasRunningAnimations, isFalse);
    expect(displayed(tester), 'INR -725');
  });

  testWidgets(
    'Revealed digits roll vertically while the currency stays still',
    (tester) async {
      await tester.pumpWidget(host(1500, private: true));
      await tester.tap(find.byTooltip('Show savings'));
      await tester.pump();
      await tester.pump();
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('INR 1500')), findsOneWidget);
      semantics.dispose();
      final currency = find.descendant(
        of: find.byType(AnimatedAmount),
        matching: find.text('INR '),
      );
      final currencyPosition = tester.getTopLeft(currency);
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.getTopLeft(currency), currencyPosition);
      expect(
        tester
            .widgetList<Positioned>(find.byType(Positioned))
            .any((position) => (position.top ?? 0) < 0),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(displayed(tester), 'INR 1500');
    },
  );

  testWidgets(
    'Rapid updates settle exactly and unchanged values do not roll again',
    (tester) async {
      await tester.pumpWidget(host(999));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(host(1001));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(host(42));
      await tester.pumpAndSettle();
      expect(displayed(tester), 'INR 42');
      await tester.pumpWidget(host(42));
      await tester.pump(const Duration(milliseconds: 100));
      expect(displayed(tester), 'INR 42');
    },
  );

  testWidgets('Reduced motion shows the final value immediately', (
    tester,
  ) async {
    await tester.pumpWidget(host(1500, reduced: true));
    expect(find.text('INR 1500'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AnimatedAmount),
        matching: find.byType(AnimatedBuilder),
      ),
      findsNothing,
    );
  });

  testWidgets('Hidden balances do not build or announce their counter', (
    tester,
  ) async {
    await tester.pumpWidget(host(1500, private: true));
    expect(find.byType(AnimatedAmount), findsNothing);
    await tester.tap(find.byTooltip('Show savings'));
    await tester.pumpAndSettle();
    expect(displayed(tester), 'INR 1500');
    await tester.tap(find.byTooltip('Hide savings'));
    await tester.pumpAndSettle();
    expect(find.byType(AnimatedAmount), findsNothing);
  });
}
