import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/components/empty_state.dart';
import 'package:simple_money/ui/components/search_field.dart';
import 'package:simple_money/ui/more/debts/debts_screen.dart';

void main() {
  for (final width in [390.0, 680.0, 1440.0]) {
    testWidgets(
      'Debts header, search and FAB share the $width-wide viewport column',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory(), false);
        final accounts = AccountStore(AccountRepository(db));
        final categories = CategoryStore(CategoryRepository(db));
        final transactions = TransactionStore(
          TransactionRepository(db),
          accounts,
        );
        final store = DebtStore(
          DebtRepository(db),
          accountStore: accounts,
          categoryStore: categories,
          transactionStore: transactions,
        )..usePreview([]);
        addTearDown(() async {
          store.dispose();
          transactions.dispose();
          categories.dispose();
          accounts.dispose();
          await db.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DebtsScreen(store: store),
                    ),
                  ),
                  child: const Text('Open debts'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open debts'));
        await tester.pumpAndSettle();
        expect(find.text('No debts. Nice.'), findsOneWidget);

        final contentWidth = width < 620 ? width : 620.0;
        final gutter = (width - contentWidth) / 2;
        final end = gutter + contentWidth;
        void expectChrome() {
          final header = tester.getRect(find.byType(SearchableHeader));
          expect(header.left, closeTo(gutter, 0.5));
          expect(header.width, closeTo(contentWidth, 0.5));
          final back = tester.getRect(find.byType(AppBackButton));
          final search = tester.getRect(find.byType(AppSearchButton));
          expect(back.left, greaterThanOrEqualTo(gutter));
          expect(search.right, lessThanOrEqualTo(end));
          expect(
            tester.getRect(find.byType(FloatingActionButton)).right,
            closeTo(end - 16, 0.5),
          );
        }

        expectChrome();
        final empty = tester.getRect(find.byType(EmptyState));
        expect(empty.left, closeTo(gutter, 0.5));
        expect(empty.width, closeTo(contentWidth, 0.5));
        await tester.tap(find.byType(AppSearchButton));
        await tester.pumpAndSettle();
        final searchField = tester.getRect(
          find.byKey(const Key('debt-search')),
        );
        expect(searchField.left, greaterThanOrEqualTo(gutter));
        expect(searchField.right, lessThanOrEqualTo(end));
        expect(find.byType(FloatingActionButton), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expectChrome();

        store.usePreview([
          PersonDebts(const DebtPerson(id: 1, name: 'Synthetic Person'), [
            DebtEntry(
              id: 1,
              personId: 1,
              kind: DebtKind.lend,
              amountMinor: 5000,
              currency: 'INR',
              digits: 2,
              date: DateTime(2026, 12, 1),
              dueDate: null,
            ),
          ]),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Synthetic Person'), findsOneWidget);
        expectChrome();
        final body = tester.getRect(find.byType(NestedScrollView));
        expect(body.left, closeTo(gutter, 0.5));
        expect(body.width, closeTo(contentWidth, 0.5));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
