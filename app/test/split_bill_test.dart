import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/people_platform.dart';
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
import 'package:simple_money/ui/components/search_field.dart';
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

  test(
    'undo removes both exact split entries but keeps unrelated existing debt',
    () async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      addTearDown(db.close);
      final repo = DebtRepository(db);
      final date = DateTime(2026, 12, 25);
      final old = await repo.addEntry(
        newPersonName: 'Existing friend',
        kind: DebtKind.borrow,
        amountMinor: 3000,
        currency: 'INR',
        digits: 2,
        date: date,
      );
      final oldId = (await repo.load()).single.entries.single.id;
      final receipt = await repo.recordSplitBillShare(
        personId: old.personId,
        amountMinor: 5000,
        currency: 'INR',
        digits: 2,
        date: date,
      );
      expect(receipt.entryIds, hasLength(2));
      final after = (await repo.load()).single;
      final added = after.entries.where((e) => receipt.entryIds.contains(e.id));
      expect(
        added.map((e) => e.kind),
        containsAll([DebtKind.repay, DebtKind.lend]),
      );
      expect(
        added.every(
          (entry) => entry.accountId == null && entry.transactionId == null,
        ),
        true,
      );
      await repo.addEntry(
        personId: old.personId,
        kind: DebtKind.lend,
        amountMinor: 700,
        currency: 'INR',
        digits: 2,
        date: date,
      );
      final otherIds = (await repo.load()).single.entries
          .where((e) => !receipt.entryIds.contains(e.id))
          .map((e) => e.id)
          .toSet();
      expect(otherIds, contains(oldId));
      await repo.removeSplitBillShare(receipt);
      expect(
        (await repo.load()).single.entries.map((e) => e.id).toSet(),
        otherIds,
      );
      expect(await TransactionRepository(db).load(), isEmpty);
    },
  );

  test('changed or missing split part aborts the entire undo', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(db.close);
    final repo = DebtRepository(db);
    final date = DateTime(2026, 12, 25);
    final old = await repo.addEntry(
      newPersonName: 'Friend',
      kind: DebtKind.borrow,
      amountMinor: 3000,
      currency: 'INR',
      digits: 2,
      date: date,
    );
    final receipt = await repo.recordSplitBillShare(
      personId: old.personId,
      amountMinor: 5000,
      currency: 'INR',
      digits: 2,
      date: date,
    );
    await db.customUpdate(
      'UPDATE debt_entries SET note = ? WHERE id = ?',
      variables: [const Variable('Edited'), Variable(receipt.entryIds.first)],
    );
    await expectLater(repo.removeSplitBillShare(receipt), throwsStateError);
    expect(
      (await repo.load()).single.entries.map((e) => e.id),
      containsAll(receipt.entryIds),
    );
    await repo.deleteEntry(receipt.entryIds.first);
    await expectLater(repo.removeSplitBillShare(receipt), throwsStateError);
    expect(
      (await repo.load()).single.entries.map((e) => e.id),
      contains(receipt.entryIds.last),
    );
  });

  test('undoing newly created share preserves a person with later unrelated entries', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(db.close);
    final repo = DebtRepository(db);
    final date = DateTime(2026, 12, 25);
    final receipt = await repo.recordSplitBillShare(
      newPersonName: 'New friend',
      amountMinor: 5000,
      currency: 'INR',
      digits: 2,
      date: date,
    );
    await repo.addEntry(
      personId: receipt.personId,
      kind: DebtKind.lend,
      amountMinor: 123,
      currency: 'INR',
      digits: 2,
      date: date,
    );
    await repo.removeSplitBillShare(receipt);
    final after = (await repo.load()).single;
    expect(after.person.name, 'New friend');
    expect(after.entries.single.amountMinor, 123);
  });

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
      await repo.addEntry(
        newPersonName: 'Existing Friend',
        kind: DebtKind.lend,
        amountMinor: 1234,
        currency: 'INR',
        digits: 2,
        date: DateTime.now(),
      );
      await repo.addEntry(
        newPersonName: 'Other Friend',
        kind: DebtKind.borrow,
        amountMinor: 5678,
        currency: 'INR',
        digits: 2,
        date: DateTime.now(),
      );
      await store.load();
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PeoplePlatform.channel, (call) async {
      if (call.method == 'pickContact')
        return {'name': 'Test Friend', 'phone': '+910000000000'};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(PeoplePlatform.channel, null),
    );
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
    Future<void> tapRow(String key) async {
      final target = find.byKey(Key(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapRow('bill-choose-1');
    expect(find.text('Choose from contacts'), findsOneWidget);
    expect(find.text('New person'), findsOneWidget);
    final search = find.descendant(
      of: find.byType(SearchField),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'Existing');
    await tester.pumpAndSettle();
    expect(find.text('Existing Friend'), findsOneWidget);
    expect(find.text('Other Friend'), findsNothing);
    await tester.tap(find.text('Existing Friend'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to record'), findsOneWidget);
    await tapRow('bill-clear-1');
    expect(find.byKey(const Key('bill-record-1')), findsNothing);
    await tapRow('bill-choose-1');
    await tester.tap(find.text('New person'));
    await tester.pumpAndSettle();
    final nameField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Who is it?',
    );
    await tester.enterText(nameField, 'Typed Person');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Typed Person'), findsOneWidget);
    await tapRow('bill-change-1');
    await tester.tap(find.text('Choose from contacts'));
    await tester.pumpAndSettle();
    expect(find.text('Test Friend'), findsOneWidget);
    await tester.runAsync(() async {
      expect(
        await repo.load(),
        hasLength(2),
      ); // selection alone changes nothing
    });
    await tapRow('bill-record-1');
    await tester.runAsync(() async {
      await tester.tap(find.text('Confirm debt'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-record-1')), findsNothing);
    expect(find.byKey(const Key('bill-saved-1')), findsOneWidget);
    await tester.runAsync(() async {
      final records = await repo.load();
      expect(records, hasLength(3));
      final saved = records.singleWhere((r) => r.person.name == 'Test Friend');
      expect(saved.person.phone, '+910000000000');
      final entry = saved.entries.single;
      expect(entry.kind, DebtKind.lend);
      expect(entry.amountMinor, 5000);
      expect(entry.accountId, isNull);
      expect(entry.transactionId, isNull);
      expect(await txRepo.load(), isEmpty);
    });
    await tapRow('bill-remove-1');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-saved-1')), findsOneWidget);
    await tapRow('bill-remove-1');
    await tester.runAsync(() async {
      await tester.tap(find.text('Remove debt').last);
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-saved-1')), findsNothing);
    expect(find.byKey(const Key('bill-choose-1')), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const Key('bill-total'))).enabled,
      isTrue,
    );
    await tester.runAsync(() async {
      final records = await repo.load();
      expect(
        records.map((r) => r.person.name),
        containsAll(['Existing Friend', 'Other Friend']),
      );
      expect(records, hasLength(2));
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
