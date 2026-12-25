import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/shopping_calculator.dart';
import 'package:simple_money/ui/more/tools/shopping_calculator_screen.dart';

void main() {
  test('parses exact decimal minor units and rejects excess precision', () {
    expect(shoppingDecimal('10.05', 2), 1005);
    expect(shoppingDecimal('.05', 2), 5);
    expect(shoppingDecimal('1.005', 2), isNull);
    expect(shoppingDecimal('-1', 2), isNull);
    expect(shoppingDecimal('125', 0), 125);
  });
  test('discount, added tax, included tax and rounding', () {
    final added = ShoppingPrice.calculate(
      price: 10000,
      discount: 2000,
      taxRate: 1800,
      mode: ShoppingTax.added,
    )!;
    expect(
      [added.savings, added.net, added.tax, added.total],
      [2000, 8000, 1440, 9440],
    );
    final included = ShoppingPrice.calculate(
      price: 11800,
      discount: 2000,
      taxRate: 1800,
      mode: ShoppingTax.included,
    )!;
    expect(
      [included.savings, included.net, included.tax, included.total],
      [2360, 8000, 1440, 9440],
    );
    final rounded = ShoppingPrice.calculate(
      price: 101,
      discount: 5000,
      taxRate: 0,
      mode: ShoppingTax.none,
    )!;
    expect([rounded.savings, rounded.total], [51, 50]);
    expect(
      ShoppingPrice.calculate(
        price: 100,
        discount: 10001,
        taxRate: 0,
        mode: ShoppingTax.none,
      ),
      isNull,
    );
  });
  test('compares weight, exact ties and incompatible units', () {
    ShoppingComparison? compare(ShoppingUnit unit, int price) =>
        ShoppingComparison.calculate(
          priceA: 10000,
          quantityA: 500000,
          unitA: ShoppingUnit.gram,
          priceB: price,
          quantityB: 1000,
          unitB: unit,
        );
    final weight = compare(ShoppingUnit.kilogram, 18000)!;
    expect(
      [weight.first, weight.second, weight.winner, weight.unit],
      [20000, 18000, 2, 'kg'],
    );
    expect(compare(ShoppingUnit.kilogram, 20000)!.winner, 0);
    expect(compare(ShoppingUnit.litre, 18000), isNull);
  });
  testWidgets('shopping screen calculates amount and shows validation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: ShoppingCalculatorScreen()),
    );
    await tester.enterText(find.byType(TextField).at(0), '100');
    await tester.enterText(find.byType(TextField).at(1), '25');
    await tester.pumpAndSettle();
    expect(find.text('₹75'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '120');
    await tester.pumpAndSettle();
    expect(find.text('Use 0–100%'), findsOneWidget);
    await tester.tap(find.text('Unit price'));
    await tester.pumpAndSettle();
    expect(find.text('Option A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unit comparison works on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: ShoppingCalculatorScreen()),
    );
    await tester.tap(find.text('Unit price'));
    await tester.pumpAndSettle();
    for (final entry in ['100', '2', '90', '3'].indexed) {
      final field = find.byType(TextField).at(entry.$1);
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.$2);
      await tester.pumpAndSettle();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Option B is cheaper'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Option B is cheaper'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
