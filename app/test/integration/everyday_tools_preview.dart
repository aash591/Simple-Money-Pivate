import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/debt_store.dart';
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
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('actual Android everyday tools open from More', (tester) async {
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    final debts = DebtStore(
      DebtRepository(db),
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    final rateClient = http.Client();
    final rates = ExchangeRates(db, rateClient);
    final currency =
        MainCurrencyController(accounts, rates, isOnline: () async => false)
          ..code = 'INR'
          ..digits = 2
          ..loading = false
          ..table = ExchangeRateTable(
            base: 'INR',
            date: DateTime.utc(2026, 12, 24),
            fetchedOn: DateTime.utc(2026, 12, 25),
            rates: {'INR': 1, 'USD': 0.012},
          );
    await accounts.load();
    await categories.load();
    await transactions.load();
    await debts.load();
    final capture = GlobalKey();
    final report = <String, Object>{};
    await tester.pumpWidget(
      RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: const bool.fromEnvironment('TOOLS_PREVIEW_LIGHT')
              ? appTheme(Brightness.light, style: AppStyle.simple)
              : appTheme(Brightness.dark, style: AppStyle.aurora),
          builder: (context, child) =>
              MainCurrencyScope(controller: currency, child: child!),
          home: Scaffold(
            body: MoreScreen(
              store: accounts,
              categoryStore: categories,
              transactionStore: transactions,
              debtStore: debts,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> shot(String name) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final render =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      report[name] = base64Encode(data!.buffer.asUint8List());
      image.dispose();
    }

    final toolsRow = find.text('Tools');
    await tester.ensureVisible(toolsRow);
    await tester.pumpAndSettle();
    await tester.tap(toolsRow);
    await tester.pumpAndSettle();
    expect(find.byType(ToolsScreen), findsOneWidget);
    await shot('tools_menu');
    for (final (label, type, key) in [
      ('Split bill', SplitBillScreen, 'split_bill'),
      ('Cash counter', CashCounterScreen, 'cash_counter'),
      ('Currency converter', CurrencyConverterScreen, 'currency_converter'),
      ('Trip cost', TripCalculatorScreen, 'trip_calculator'),
      ('Discount calculator', DiscountCalculatorScreen, 'discount_calculator'),
      ('Compare unit prices', UnitPriceCalculatorScreen, 'unit_prices'),
      ('EMI calculator', LoanCalculatorScreen, 'loan_calculator'),
      ('Loan prepayment', LoanPrepaymentScreen, 'loan_prepayment'),
      ('Save by a date', SavingsPlannerScreen, 'savings_planner'),
      ('Savings timeline', SavingsTimelineScreen, 'savings_rate'),
      ('Work time to afford', WorkTimeToAffordScreen, 'affordability'),
      ('Salary calculator', SalaryCalculatorScreen, 'salary_calculator'),
    ]) {
      final row = find.text(label);
      if (row.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          240,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget);
      await shot('empty_$key');
      Future<void> enter(String label, String value, {int index = 0}) async {
        final field = find
            .byWidgetPredicate(
              (w) => w is TextField && w.decoration?.labelText == label,
            )
            .at(index);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, value);
      }

      if (type == SplitBillScreen) {
        await enter('Bill total', '1240');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final add = find.byTooltip('Add person');
        await tester.ensureVisible(add);
        await tester.tap(add);
        await tester.pumpAndSettle();
      } else if (type == DiscountCalculatorScreen) {
        await enter('Original price', '2499');
        await enter('Discount', '15');
      } else if (type == UnitPriceCalculatorScreen) {
        await enter('Total price', '120');
        await enter('Quantity', '6');
        await enter('Total price', '180', index: 1);
        await enter('Quantity', '10', index: 1);
      } else if (type == LoanCalculatorScreen) {
        await shot('loan_empty');
        await tester.tap(find.text('Reducing balance'));
        await tester.pumpAndSettle();
        await shot('loan_interest_selector');
        await tester.tap(find.text('Flat rate'));
        await tester.pumpAndSettle();
        await enter('Loan amount', '20000');
        await enter('Annual interest rate', '18');
        await shot('loan_flat_rate');
        await tester.ensureVisible(find.text('Flat rate'));
        await tester.tap(find.text('Flat rate'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reducing balance'));
        await tester.pumpAndSettle();
      } else if (type == LoanPrepaymentScreen) {
        await enter('Loan amount', '150000');
        await enter('Extra principal payment', '20000');
      } else if (type == CurrencyConverterScreen) {
        for (final key in ['5', '00', '0']) {
          final button = find.text(key);
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        expect(
          find.byKey(const ValueKey('currency-source-amount')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('currency-result-amount')),
          findsOneWidget,
        );
      } else if (type == TripCalculatorScreen) {
        await shot('trip_empty');
        await tester.tap(find.text('km/L').first);
        await tester.pumpAndSettle();
        expect(find.text('US MPG'), findsOneWidget);
        await shot('trip_selector');
        await tester.tap(find.text('US MPG'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('US MPG').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('km/L').last);
        await tester.pumpAndSettle();
        await enter('Distance', '120');
        await enter('Vehicle mileage', '20');
        await enter('Fuel price', '105');
      } else if (type == CashCounterScreen) {
        final cash = find.byKey(const Key('cash-count-50000'));
        await tester.ensureVisible(cash);
        await tester.enterText(cash, '5');
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final total = find.byKey(const Key('cash-total'));
        await tester.scrollUntilVisible(
          total,
          -260,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(total);
        await tester.pumpAndSettle();
        expect(total, findsOneWidget);
      } else if (type == SavingsPlannerScreen) {
        await enter('Savings goal', '25000');
        await enter('Saved already (optional)', '5000');
      } else if (type == SavingsTimelineScreen) {
        await enter('Savings goal', '25000');
        await enter('Saved already (optional)', '5000');
        await enter('Planned contribution', '2000');
      } else if (type == WorkTimeToAffordScreen) {
        await enter('Purchase price', '25000');
        await enter('Already set aside (optional)', '5000');
        await tester.ensureVisible(find.text('Monthly').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Monthly').first);
        await tester.pumpAndSettle();
        // A real choice sheet distinguishes two-week and twice-monthly pay.
        expect(find.text('Every 2 weeks'), findsOneWidget);
        expect(find.text('Twice a month'), findsOneWidget);
        await shot('work_pay_period_selector');
        await tester.tap(find.text('Monthly').last);
        await tester.pumpAndSettle();
        await enter('Take-home monthly salary', '30000');
        await enter('Days/week', '6');
        await enter('Paid hours/day', '8');
      } else if (type == SalaryCalculatorScreen) {
        await enter('Gross pay', '50000');
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await shot(key);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(MoreScreen), findsOneWidget);
    expect(await TransactionRepository(db).load(), isEmpty);
    expect(await DebtRepository(db).load(), isEmpty);
    report['verified'] = true;
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    currency.dispose();
    rateClient.close();
    debts.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
}
