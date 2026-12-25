import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/loan_calculator.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/components/app_form_controls.dart';
import 'package:simple_money/ui/more/tools/loan_calculator_screen.dart';

Future<void> _launch(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(320, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: home,
    ),
  );
}

Future<void> _fill(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextField, label);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder finder, {
  double delta = 180,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Finder _money(int amount) => find.byWidgetPredicate(
  (w) =>
      w is MoneyAmountText &&
      w.data == formatAccountMoney(amount, digits: 2, currency: 'INR'),
);

void main() {
  testWidgets('EMI calculator is direct and has no comparison selector', (
    tester,
  ) async {
    await _launch(tester, const LoanCalculatorScreen());
    expect(find.text('EMI calculator'), findsOneWidget);
    expect(find.text('Compare options'), findsNothing);
    expect(find.text('Extra principal payment'), findsNothing);
    await _fill(tester, 'Loan amount', '100000');
    await tester.tap(find.text('Years'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '2'), findsOneWidget);
    await tester.tap(find.text('Months'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '24'), findsOneWidget);
    final expected = calculateLoan(
      principalMinor: 10000000,
      annualRate: 10,
      months: 24,
    );
    await _reveal(tester, find.text('Estimated monthly EMI'));
    expect(_money(expected.monthlyMinor), findsOneWidget);
    await _reveal(tester, find.text('Total repayment'));
    expect(_money(expected.totalMinor), findsOneWidget);
    expect(_money(expected.interestMinor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'interest selector comes first and placeholders become real results',
    (tester) async {
      await _launch(tester, const LoanCalculatorScreen());
      final selector = find.byType(AppChoiceField<LoanInterestMethod>);
      final amount = find.widgetWithText(TextField, 'Loan amount');
      expect(
        tester.getTopLeft(selector).dy,
        lessThan(tester.getTopLeft(amount).dy),
      );
      await _reveal(tester, find.text('Estimated monthly EMI'));
      final pending = find.byWidgetPredicate(
        (w) =>
            w is MoneyAmountText &&
            w.data == '00' &&
            w.semanticsLabel == 'Not calculated',
      );
      expect(pending, findsAtLeastNWidgets(3));
      expect(
        tester.widget<MoneyAmountText>(pending.first).style!.color!.a,
        closeTo(.30, .01),
      );
      await _reveal(tester, selector, delta: -200);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      expect(find.text('Interest on remaining principal'), findsOneWidget);
      await tester.tap(find.text('Flat rate'));
      await tester.pumpAndSettle();
      await _fill(tester, 'Loan amount', '20000');
      await _fill(tester, 'Annual interest rate', '18');
      await _reveal(tester, find.text('Estimated monthly EMI'));
      expect(_money(113333), findsOneWidget);
      expect(_money(720000), findsOneWidget);
      expect(_money(2720000), findsOneWidget);
      await _reveal(tester, selector, delta: -200);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reducing balance'));
      await tester.pumpAndSettle();
      await _reveal(tester, find.text('Estimated monthly EMI'));
      expect(_money(99848), findsOneWidget);
      await _reveal(tester, amount, delta: -200);
      await _fill(tester, 'Loan amount', '');
      await _reveal(tester, find.text('Estimated monthly EMI'));
      expect(pending, findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('loan prepayment directly estimates saved interest and months', (
    tester,
  ) async {
    await _launch(tester, const LoanPrepaymentScreen());
    expect(find.text('Loan prepayment'), findsOneWidget);
    expect(find.text('Compare options'), findsNothing);
    await _fill(tester, 'Loan amount', '100000');
    await _reveal(
      tester,
      find.widgetWithText(TextField, 'Extra principal payment'),
    );
    await _fill(tester, 'Extra principal payment', '10000');
    await _fill(tester, 'After EMI number', '6');
    final base = calculateLoan(
      principalMinor: 10000000,
      annualRate: 10,
      months: 24,
    );
    final revised = calculateLoan(
      principalMinor: 10000000,
      annualRate: 10,
      months: 24,
      extraMinor: 1000000,
      afterPayment: 6,
    );
    final saved = base.paymentCount - revised.paymentCount;
    await _reveal(tester, find.text('Interest saved'));
    expect(_money(base.interestMinor - revised.interestMinor), findsOneWidget);
    expect(
      find.text('Pay off $saved ${saved == 1 ? 'month' : 'months'} sooner'),
      findsOneWidget,
    );
    await _reveal(tester, find.text('Interest after prepayment'));
    expect(_money(revised.interestMinor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
