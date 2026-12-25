import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/components/app_form_controls.dart';
import 'package:simple_money/domain/salary_calculator.dart';
import 'package:simple_money/ui/more/tools/savings_planner_screen.dart';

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

Future<void> _fill(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextField, label);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Finder _money(int amount) => find.byWidgetPredicate(
  (w) =>
      w is MoneyAmountText &&
      w.data == formatAccountMoney(amount, digits: 2, currency: 'INR'),
);

void main() {
  testWidgets(
    'Save by a date directly estimates daily, weekly, monthly amounts',
    (tester) async {
      await _launch(tester, SavingsPlannerScreen(today: DateTime(2026, 1, 1)));
      expect(find.text('Save by a date'), findsOneWidget);
      expect(find.text('Save rate'), findsNothing);
      expect(find.text('Work time'), findsNothing);
      expect(find.text('Target date'), findsOneWidget);
      await _fill(tester, 'Savings goal', '6000');
      await _fill(tester, 'Saved already (optional)', '1000');
      await _reveal(tester, find.text('30 days left'));
      expect(_money(500000), findsWidgets);
      await _reveal(tester, find.text('Weekly'));
      expect(find.text('5 deposits'), findsOneWidget);
      expect(_money(100000), findsOneWidget);
      await _reveal(tester, find.text('Saved already (optional)'), delta: -180);
      await _fill(tester, 'Saved already (optional)', '6000');
      await _reveal(tester, find.text('Goal reached'));
      expect(find.text('Goal reached'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Savings timeline directly estimates completion from a contribution',
    (tester) async {
      await _launch(tester, SavingsTimelineScreen(today: DateTime(2026, 1, 1)));
      expect(find.text('Savings timeline'), findsOneWidget);
      expect(find.text('Target date'), findsNothing);
      await _fill(tester, 'Savings goal', '6000');
      await _fill(tester, 'Saved already (optional)', '1000');
      await _fill(tester, 'Planned contribution', '1000');
      await _reveal(tester, find.text('Estimated completion'));
      expect(find.text('1 Jun 2026'), findsOneWidget);
      expect(_money(500000), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Work time to afford shows work hours directly, no deadline choices',
    (tester) async {
      await _launch(tester, const WorkTimeToAffordScreen());
      expect(find.text('Work time to afford'), findsOneWidget);
      expect(find.text('Target date'), findsNothing);
      expect(find.text('Planned contribution'), findsNothing);
      await _fill(tester, 'Purchase price', '6000');
      final period = find.byType(AppChoiceField<SalaryBasis>);
      expect(find.text('Monthly'), findsOneWidget);
      await _fill(tester, 'Take-home monthly salary', '30000');
      await _fill(tester, 'Already set aside (optional)', '1000');
      await _reveal(tester, find.text('Paid work for this purchase'));
      expect(find.text('34 h 40 min'), findsOneWidget);
      expect(find.text('28 h 54 min'), findsOneWidget);
      expect(find.text('Equivalent hourly pay'), findsOneWidget);
      await _reveal(tester, period, delta: -220);
      await tester.tap(period);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hourly'));
      await tester.pumpAndSettle();
      expect(find.text('Paid hours/day'), findsNothing);
      expect(find.text('Days/week'), findsNothing);
      await _fill(tester, 'Take-home hourly pay', '500');
      await _reveal(tester, find.text('Paid work for this purchase'));
      expect(find.text('12 h'), findsOneWidget);
      expect(find.text('Work still needed'), findsOneWidget);
      expect(find.text('10 h'), findsOneWidget);
      await _reveal(
        tester,
        find.text('Already set aside (optional)'),
        delta: -180,
      );
      await _fill(tester, 'Already set aside (optional)', '6000');
      await _reveal(tester, find.text('Work still needed'));
      expect(find.text('0 min'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
