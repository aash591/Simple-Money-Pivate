import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/more/tools/loan_calculator_screen.dart';

void main() {
  testWidgets('calculator estimates and compares on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: LoanCalculatorScreen()));
    expect(find.text('Loan calculator'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Loan amount'),
      '100000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Estimated monthly EMI'), findsOneWidget);
    await tester.tap(find.text('Years'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '2'), findsOneWidget);
    await tester.tap(find.text('Months'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '24'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tenure').last,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Tenure').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Alternative'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Alternative'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Extra interest'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Extra interest'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Prepay'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Prepay'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Extra principal payment'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Extra principal payment'),
      '10000',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Interest saved'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Interest saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
