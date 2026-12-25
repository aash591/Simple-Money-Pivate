import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/domain/cash_counter.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/ui/components/money_text.dart';
import 'package:simple_money/ui/more/tools/cash_counter_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  test(
    'cash preset denominations are physical face values and respect digits',
    () {
      expect(cashDenominations('INR', 2), containsAll([50000, 20000, 100, 50]));
      expect(cashDenominations('JPY', 0).first, 10000);
      expect(cashDenominations('USD', 2).last, 1);
      expect(cashDenominations('KWD', 3), contains(250));
      expect(cashDenominations('INR', 0).last, 1);
      expect(cashDenominations('KES', 2), isEmpty);
      expect(cashCustomDenomination('2000', 2), 200000);
      expect(cashCustomDenomination('0.125', 3), 125);
      expect(cashCustomDenomination('0.125', 2), isNull);
      expect(cashCustomDenomination('0', 2), isNull);
      expect(cashCustomDenomination('-1', 2), isNull);
    },
  );

  test(
    'whole counts and exact totals reject invalid or overflowing values',
    () {
      expect(parseCashCount(''), 0);
      expect(parseCashCount('001'), 1);
      expect(parseCashCount('999999'), maxCashCount);
      for (final value in ['-2', '1.5', '1,000', '1000000', '1e2']) {
        expect(parseCashCount(value), isNull);
      }
      expect(cashTotalMinor({50000: 5, 20000: 2, 50: 3}), 290150);
      expect(cashTotalMinor({50000: null}), isNull);
      expect(cashLineMinor(maxCashMinor, 2), isNull);
      expect(cashTotalMinor({maxCashMinor: 1, 1: 1}), isNull);
      expect(cashLineMinor(25, -1), isNull);
    },
  );

  String total(WidgetTester tester) =>
      tester.widget<MoneyText>(find.byKey(const Key('cash-total'))).value;

  testWidgets(
    'narrow cash worksheet counts, flags invalid input, adds rare value and resets',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const CashCounterScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(total(tester), '\u20B90');
      final fiveHundred = find.byKey(const Key('cash-count-50000'));
      final twoHundred = find.byKey(const Key('cash-count-20000'));
      await tester.enterText(fiveHundred, '5');
      await tester.pumpAndSettle();
      await tester.enterText(twoHundred, '2');
      await tester.pumpAndSettle();
      expect(total(tester), '\u20B92,900');
      await tester.enterText(twoHundred, '-3');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cash-total-error')), findsOneWidget);
      await tester.enterText(twoHundred, '2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final add = find.text('Add denomination');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      final custom = find.byKey(const Key('cash-custom-value'));
      await tester.enterText(custom, '500');
      await tester.pumpAndSettle();
      expect(find.text('Already in the list'), findsOneWidget);
      await tester.enterText(custom, '2000');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      final rare = find.byKey(const Key('cash-count-200000'));
      await tester.ensureVisible(rare);
      await tester.pumpAndSettle();
      await tester.enterText(rare, '1');
      await tester.pumpAndSettle();
      final reset = find.byKey(const Key('cash-reset'));
      await tester.scrollUntilVisible(
        reset,
        -280,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      expect(total(tester), '\u20B94,900');
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(total(tester), '\u20B90');
      expect(find.byKey(const Key('cash-count-200000')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'honors configured main currency and accepts unsupported custom cash values',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final client = MockClient(
        (_) async => throw StateError('No network needed'),
      );
      final main =
          MainCurrencyController(
              accounts,
              ExchangeRates(db, client),
              isOnline: () async => false,
            )
            ..code = 'KES'
            ..digits = 2
            ..territory = 'KE';
      await tester.pumpWidget(
        MainCurrencyScope(
          controller: main,
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            home: const CashCounterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(total(tester), 'KES 0');
      expect(find.textContaining('No preset cash values'), findsOneWidget);
      await tester.ensureVisible(find.text('Add denomination'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add denomination'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cash-custom-value')), '100');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cash-count-10000')), '8');
      await tester.pumpAndSettle();
      expect(total(tester), 'KES 800');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      main.dispose();
      accounts.dispose();
      client.close();
      await tester.runAsync(db.close);
    },
  );
}
