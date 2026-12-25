import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/more/tools/savings_planner_screen.dart';

void main() {
  testWidgets('deadline, save-rate and work-time modes on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.3)),
          child: child!,
        ),
        home: SavingsPlannerScreen(today: DateTime(2026, 1, 1)),
      ),
    );
    expect(find.text('Savings planner'), findsOneWidget);
    final scroll = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    Future<void> fill(String label, String text) async {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Future<void> reveal(Finder finder, {double delta = 180}) async {
      await tester.scrollUntilVisible(finder, delta, scrollable: scroll);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }

    Finder amount(int minor) => find.byWidgetPredicate(
      (w) =>
          w is MoneyAmountText &&
          w.data == formatAccountMoney(minor, digits: 2, currency: 'INR'),
    );
    await fill('Savings goal', '6000');
    await fill('Saved already (optional)', '1000');
    await reveal(find.text('30 days left'));
    expect(find.text('30 days left'), findsOneWidget);
    expect(amount(500000), findsWidgets);
    await reveal(find.text('Weekly'));
    expect(find.text('5 deposits'), findsOneWidget);
    await reveal(find.text('Save rate'), delta: -180);
    await tester.tap(find.text('Save rate'));
    await tester.pumpAndSettle();
    await fill('Planned contribution', '1000');
    await reveal(find.text('Estimated completion'));
    expect(find.text('1 Jun 2026'), findsOneWidget);
    await reveal(find.text('Work time'), delta: -180);
    await tester.tap(find.text('Work time'));
    await tester.pumpAndSettle();
    await fill('Take-home hourly pay', '500');
    await reveal(find.text('Paid work for this purchase'));
    expect(find.text('12 h'), findsOneWidget);
    await reveal(find.text('Work still needed'));
    expect(find.text('10 h'), findsOneWidget);
    await reveal(find.text('Saved already (optional)'), delta: -180);
    await fill('Saved already (optional)', '6000');
    await reveal(find.text('Goal reached'));
    expect(find.text('Goal reached'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
