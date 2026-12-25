import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/domain/currency_converter.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/ui/more/tools/currency_converter_screen.dart';

ExchangeRateTable table(
  String base,
  Map<String, double> rates,
  DateTime date,
) => ExchangeRateTable(base: base, date: date, fetchedOn: date, rates: rates);

class _FakeRates extends ExchangeRates {
  _FakeRates(super.database, super.client, this.tables);
  final Map<String, ExchangeRateTable> tables;
  int calls = 0;
  ExchangeRateTable? downloaded;
  @override
  Future<ExchangeRateTable?> cached(String base) async => tables[base];
  @override
  Future<ExchangeRateTable?> refresh(String base, {bool force = false}) async {
    calls++;
    return downloaded ?? tables[base];
  }
}

void main() {
  test('uses newest complete table and never mixes dates', () {
    final old = DateTime.utc(2020, 1, 1);
    final next = DateTime.utc(2020, 1, 2);
    final quote = ConverterQuote.best('INR', 'USD', [
      table('INR', {'USD': 0.02}, old),
      table('EUR', {'INR': 100, 'USD': 1.5}, next),
      table('USD', {'EUR': 2}, DateTime.utc(2020, 1, 3)),
    ])!;
    expect(quote.date, next);
    expect(quote.rate, 0.015);
    expect(quote.convert(10000, 2, 2), 150);
    expect(
      ConverterQuote.best('INR', 'USD', [
        table('EUR', {'INR': 100}, next),
        table('GBP', {'USD': 2}, next),
      ]),
      isNull,
    );
  });

  test('manual rate must be finite and positive and rounds currency units', () {
    expect(converterManualRate('0.0125'), 0.0125);
    expect(converterManualRate('NaN'), isNull);
    expect(converterManualRate('-1'), isNull);
    expect(converterManualRate('0'), isNull);
    expect(converterAmount(100, 2, 0, 1.5), 2);
    expect(converterAmount(125, 2, 3, 2), 2500);
    expect(converterAmount(100, 2, 2, 0.015), 2);
  });

  Future<_FakeRates> setup(
    WidgetTester tester,
    Map<String, ExchangeRateTable> tables, {
    bool online = false,
    ExchangeRateTable? downloaded,
  }) async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final client = MockClient(
      (_) async => throw StateError('Unexpected network'),
    );
    final rates = _FakeRates(db, client, tables)..downloaded = downloaded;
    final controller = MainCurrencyController(
      accounts,
      rates,
      isOnline: () async => online,
    );
    addTearDown(() async {
      controller.dispose();
      accounts.dispose();
      client.close();
      await db.close();
    });
    await tester.pumpWidget(
      MainCurrencyScope(
        controller: controller,
        child: const MaterialApp(home: CurrencyConverterScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return rates;
  }

  testWidgets(
    'cached old rate displays date, offline refresh does not call service, swap works',
    (tester) async {
      final rates = await setup(tester, {
        'INR': table('INR', {'USD': 0.02}, DateTime.utc(2020, 1, 1)),
      });
      expect(find.byType(TextField), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpad0);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(find.text(r'$2'), findsOneWidget);
      expect(find.textContaining('Old rate'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Refresh rate'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh rate'));
      await tester.pumpAndSettle();
      expect(rates.calls, 0);
      expect(find.textContaining('Offline.'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Swap currencies'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Swap currencies'));
      await tester.pumpAndSettle();
      expect(find.text('₹5,000'), findsOneWidget);
    },
  );

  testWidgets(
    'first online quote loads automatically when nothing was cached',
    (tester) async {
      final rates = await setup(
        tester,
        {},
        online: true,
        downloaded: table('INR', {'USD': 0.02}, DateTime.utc(2026, 12, 25)),
      );
      expect(rates.calls, 1);
      expect(find.textContaining('1 INR = 0.02 USD'), findsOneWidget);
      expect(find.text(r'$0.02'), findsOneWidget);
    },
  );

  testWidgets('missing rate supports manual input in a narrow view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rates = await setup(tester, {});
    expect(find.textContaining('No downloaded rate.'), findsOneWidget);
    await tester.tap(find.text('Manual rate'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField).last);
    await tester.enterText(find.byType(TextField).last, '0.02');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('2'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('00'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('00'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('currency-result-amount')),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(r'$4'), findsOneWidget);
    expect(rates.calls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'calculator buttons clear and edit typed amounts without an OS keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await setup(tester, {
        'INR': table('INR', {'USD': 0.02}, DateTime.utc(2020, 1, 1)),
      });
      expect(find.byType(TextField), findsNothing);
      for (final digit in ['5', '00', '.', '5']) {
        final key = find.text(digit);
        await tester.ensureVisible(key);
        await tester.tap(key);
        await tester.pumpAndSettle();
      }
      expect(find.text('₹500.5'), findsOneWidget);
      expect(find.text(r'$10.01'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pumpAndSettle();
      expect(find.text(r'$10'), findsOneWidget);
      await tester.tap(find.text('AC'));
      await tester.pumpAndSettle();
      expect(find.text(r'$0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
