import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';

void main() {
  test('money parser keeps sign, grouping, symbols and precision', () {
    final parts = MoneyAmountParts.parse('\u2248 -\u20b984,977.62')!;
    expect(parts.sign, '\u2248 -');
    expect(parts.prefix, '\u20b9');
    expect(parts.whole, '84,977');
    expect(parts.fraction, '.62');
    expect(MoneyAmountParts.parse('KWD 10.123')?.fraction, '.123');
    expect(MoneyAmountParts.parse('\u00a51,200')?.fraction, '');
    expect(MoneyAmountParts.parse('17.5%'), isNull);
    expect(MoneyAmountParts.parse('4.5'), isNull);
    expect(MoneyAmountParts.parse('4.5', allowBare: true)?.fraction, '.5');
    expect(MoneyAmountParts.group('SAR 20 + USD 30'), hasLength(2));
    expect(MoneyAmountParts.group(r'$25.42 (8.1%)'), hasLength(1));
    expect(MoneyAmountParts.group(r'$12.99/mo'), hasLength(1));
    expect(
      MoneyAmountParts.group('\$154.96 in USD \u2248 \u20b914,389.60'),
      hasLength(2),
    );
    expect(MoneyAmountParts.group('Paid \u20b9100 yesterday'), isNull);
  });

  Iterable<InlineSpan> spansOf(InlineSpan span) sync* {
    yield span;
    if (span is TextSpan) {
      for (final child in span.children ?? const <InlineSpan>[]) {
        yield* spansOf(child);
      }
    }
  }

  RichText amountParagraph(WidgetTester tester) => tester
      .widgetList<RichText>(find.byType(RichText))
      .firstWhere((w) => spansOf(w.text).any((s) => s is WidgetSpan));

  testWidgets('raised symbol and smaller decimal match the hierarchy', (
    tester,
  ) async {
    const value = '\u20b984,977.62';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MoneyAmountText(
            value,
            style: TextStyle(fontSize: 40, color: Colors.black),
          ),
        ),
      ),
    );
    final paragraph = amountParagraph(tester);
    final spans = spansOf(paragraph.text).toList();
    final symbol = spans.whereType<WidgetSpan>().single;
    expect(symbol.alignment, PlaceholderAlignment.top);
    final decimal = spans.whereType<TextSpan>().singleWhere(
      (s) => s.text == '.62',
    );
    expect(decimal.style!.fontSize, closeTo(24.8, .001));
    expect(decimal.style!.color!.a, lessThan(1));
    expect(find.text(value), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(value), findsOneWidget);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unsymbolled single currency hides code, multi currency keeps it',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final client = MockClient((_) async => throw StateError('No network'));
      final controller = MainCurrencyController(
        accounts,
        ExchangeRates(db, client),
      );
      addTearDown(() async {
        controller.dispose();
        accounts.dispose();
        client.close();
        await db.close();
      });
      await accounts.load();
      await accounts.save(
        name: 'Demo SAR',
        currency: 'SAR',
        digits: 2,
        openingBalance: 10000,
      );
      Widget home(Key key) => MainCurrencyScope(
        controller: controller,
        child: MaterialApp(
          key: key,
          home: const Scaffold(
            body: MoneyAmountText('SAR 100.25', style: TextStyle(fontSize: 36)),
          ),
        ),
      );
      await tester.pumpWidget(home(const ValueKey(1)));
      expect(find.byType(MoneyAmountText), findsOneWidget);
      expect(
        tester
            .widgetList<RichText>(find.byType(RichText))
            .any(
              (w) =>
                  w.text is TextSpan &&
                  ((w.text as TextSpan).children ?? []).any(
                    (s) => s is WidgetSpan,
                  ),
            ),
        isFalse,
      );
      await accounts.save(
        name: 'Demo INR',
        currency: 'INR',
        digits: 2,
        openingBalance: 10000,
      );
      await tester.pumpWidget(home(const ValueKey(2)));
      expect(amountParagraph(tester), isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
