import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/split_bill.dart';
import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/tools/split_bill_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  test(
    'rounding assigns residual deterministically and never loses minor units',
    () {
      expect(equalBillShares(100, 3), [34, 33, 33]);
      expect(equalBillShares(2, 5), [1, 1, 0, 0, 0]);
      for (var amount = 1; amount < 130; amount++) {
        for (var count = 2; count <= 20; count++) {
          final shares = equalBillShares(amount, count);
          expect(shares.reduce((a, b) => a + b), amount);
          expect(shares.first - shares.last, lessThanOrEqualTo(1));
        }
      }
      expect(() => equalBillShares(0, 2), throwsArgumentError);
      expect(() => equalBillShares(10, 1), throwsArgumentError);
    },
  );
  test('custom amounts require exact non-negative shares', () {
    expect(validCustomBillShares(100, [12, 88]), true);
    expect(validCustomBillShares(100, [12, 87]), false);
    expect(validCustomBillShares(100, [null, 100]), false);
    expect(validCustomBillShares(100, [-1, 101]), false);
    expect(validCustomBillShares(100, [0, 100]), true);
  });
  testWidgets(
    'default split is concise, custom can be opened only after entering a bill',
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
          home: const SplitBillScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bill-custom-toggle')), findsNothing);
      expect(find.byKey(const Key('bill-paid')), findsNothing);
      await tester.enterText(find.byKey(const Key('bill-total')), '100');
      await tester.pumpAndSettle();
      expect(find.text('Per person'), findsOneWidget);
      expect(find.text('\u20B950'), findsOneWidget);
      expect(find.byKey(const Key('bill-custom-0')), findsNothing);
      await tester.tap(find.byKey(const Key('bill-custom-toggle')));
      await tester.pumpAndSettle();
      final first = find.byKey(const Key('bill-custom-0'));
      final second = find.byKey(const Key('bill-custom-1'));
      await tester.enterText(first, '40');
      await tester.pumpAndSettle();
      expect(find.textContaining('left to assign'), findsOneWidget);
      await tester.enterText(second, '60');
      await tester.pumpAndSettle();
      expect(find.text('Your share'), findsOneWidget);
      expect(find.textContaining('left to assign'), findsNothing);
      await tester.tap(find.byTooltip('Add person'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(first).controller!.text, '40');
      expect(tester.widget<TextField>(second).controller!.text, '60');
      expect(find.byKey(const Key('bill-custom-2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('bill-custom-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bill-custom-0')), findsNothing);
      expect(find.text('Your share'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('explicit record-only share never writes a ledger transaction', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(400, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final cats = CategoryStore(CategoryRepository(db));
    final txRepo = TransactionRepository(db);
    final tx = TransactionStore(txRepo, accounts);
    final repo = DebtRepository(db);
    final store = DebtStore(
      repo,
      accountStore: accounts,
      categoryStore: cats,
      transactionStore: tx,
    );
    await tester.runAsync(() async {
      await accounts.load();
      await cats.load();
      await tx.load();
      await store.load();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: SplitBillScreen(debtStore: store),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('bill-total')), '100.01');
    await tester.pumpAndSettle();
    expect(find.text('₹50.01'), findsOneWidget);
    expect(find.text('₹50'), findsOneWidget);
    expect(find.byKey(const Key('bill-record-1')), findsNothing);
    expect(find.text('No account money moves.'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('bill-paid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill-paid')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bill-record-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill-record-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New person'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('bill-person-name')),
      'Test Friend',
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Confirm debt'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-record-1')), findsNothing);
    expect(find.byKey(const Key('bill-saved-1')), findsOneWidget);
    await tester.runAsync(() async {
      final records = await repo.load();
      expect(records, hasLength(1));
      expect(records.single.person.name, 'Test Friend');
      final entry = records.single.entries.single;
      expect(entry.kind, DebtKind.lend);
      expect(entry.amountMinor, 5000);
      expect(entry.accountId, isNull);
      expect(entry.transactionId, isNull);
      expect(await txRepo.load(), isEmpty);
    });
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    store.dispose();
    tx.dispose();
    cats.dispose();
    accounts.dispose();
    await tester.runAsync(db.close);
  });
}
