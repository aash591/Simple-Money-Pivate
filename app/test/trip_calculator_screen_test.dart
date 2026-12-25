import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/trip_calculator.dart';
import 'package:simple_money/ui/components/app_form_controls.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/more/tools/trip_calculator_screen.dart';

void main() {
  testWidgets(
    'trip calculator converts units and doubles round trip on narrow screens',
    (tester) async {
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
          home: const TripCalculatorScreen(),
        ),
      );
      expect(find.text('Trip cost'), findsOneWidget);
      Future<void> fill(String label, String text) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }

      await fill('Distance', '200');
      await fill('Vehicle mileage', '20');
      await fill('Fuel price', '100');
      expect(
        find.widgetWithText(TextField, 'Tolls & parking (optional)'),
        findsNothing,
      );
      await tester.ensureVisible(find.text('Add tolls or parking'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add tolls or parking'));
      await tester.pumpAndSettle();
      await fill('Tolls & parking (optional)', '200');
      Finder amount(int minor) => find.byWidgetPredicate(
        (w) =>
            w is MoneyAmountText &&
            w.data == formatAccountMoney(minor, digits: 2, currency: 'INR'),
      );
      final scroll = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(amount(120000), 200, scrollable: scroll);
      expect(amount(120000), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Round trip'),
        -200,
        scrollable: scroll,
      );
      await tester.ensureVisible(find.text('Round trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Round trip'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(amount(220000), 200, scrollable: scroll);
      expect(amount(220000), findsOneWidget);
      final units = find.byType(AppChoiceField<TripMileageUnit>);
      await tester.scrollUntilVisible(units, -200, scrollable: scroll);
      await tester.ensureVisible(units);
      await tester.pumpAndSettle();
      await tester.tap(units);
      await tester.pumpAndSettle();
      await tester.tap(find.text('US MPG').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(amount(220000), 200, scrollable: scroll);
      expect(amount(220000), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
