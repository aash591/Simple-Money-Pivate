import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/more/tools/tools_screen.dart';
import 'package:simple_money/ui/more/tools/split_bill_screen.dart';
import 'package:simple_money/ui/more/tools/shopping_calculator_screen.dart';
import 'package:simple_money/ui/more/tools/loan_calculator_screen.dart';
import 'package:simple_money/ui/more/tools/currency_converter_screen.dart';
import 'package:simple_money/ui/more/tools/trip_calculator_screen.dart';
import 'package:simple_money/ui/more/tools/cash_counter_screen.dart';
import 'package:simple_money/ui/more/tools/savings_planner_screen.dart';
import 'package:simple_money/ui/more/tools/salary_calculator_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets('More groups the offline tools and opens each real screen', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    addTearDown(() async {
      transactions.dispose();
      categories.dispose();
      accounts.dispose();
      await db.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark, style: AppStyle.glassy),
        home: Scaffold(
          body: MoreScreen(
            store: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tools'), findsOneWidget);
    expect(find.text('TRACKING & AI'), findsOneWidget);
    expect(find.text('Split bill'), findsNothing);
    await tester.ensureVisible(find.text('Tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.byType(ToolsScreen), findsOneWidget);
    for (final (label, type) in [
      ('Split bill', SplitBillScreen),
      ('Cash counter', CashCounterScreen),
      ('Currency converter', CurrencyConverterScreen),
      ('Trip cost', TripCalculatorScreen),
      ('Discount calculator', DiscountCalculatorScreen),
      ('Compare unit prices', UnitPriceCalculatorScreen),
      ('EMI calculator', LoanCalculatorScreen),
      ('Loan prepayment', LoanPrepaymentScreen),
      ('Save by a date', SavingsPlannerScreen),
      ('Savings timeline', SavingsTimelineScreen),
      ('Work time to afford', WorkTimeToAffordScreen),
      ('Salary calculator', SalaryCalculatorScreen),
    ]) {
      final row = find.text(label);
      if (row.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          250,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget);
      final pending = find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == 'Not calculated',
      );
      if (pending.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          pending.first,
          220,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(pending, findsWidgets, reason: label);
      final placeholder = tester.widget<Text>(pending.first);
      expect(placeholder.style!.color!.a, closeTo(.30, .01), reason: label);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ToolsScreen), findsOneWidget);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(MoreScreen), findsOneWidget);
    expect(
      await tester.runAsync(() => TransactionRepository(db).load()),
      isEmpty,
    );
  });
}
