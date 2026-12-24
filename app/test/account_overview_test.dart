import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/components/account_balance_card.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/category_ranking_list.dart';
import 'package:simple_money/ui/budgets/budget_widgets.dart';
import 'package:simple_money/ui/transactions/transactions_screen.dart';
import 'package:simple_money/ui/more/accounts/account_overview_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets('account page shows the period ribbon, totals and a way to the '
      'account\'s transactions', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    addTearDown(() async {
      accounts.dispose();
      categories.dispose();
      transactions.dispose();
      await db.close();
    });
    await tester.runAsync(() async {
      await accounts.load();
      await categories.load();
      await transactions.load();
      await accounts.save(
        name: 'SBI',
        currency: 'INR',
        digits: 2,
        openingBalance: 100000,
      );
      final cafe = categories.categories.firstWhere((c) => c.name == 'Cafe');
      final now = DateTime.now();
      for (final (amount, date) in [
        (10000, DateTime(now.year, now.month, 1)),
        (5000, DateTime(now.year - 1, 3, 4)),
      ]) {
        await transactions.addExpenseOrIncome(
          type: TransactionType.expense,
          amountMinor: amount,
          accountId: accounts.accounts.first.id,
          categoryId: cafe.id,
          date: date,
        );
      }
      await transactions.addExpenseOrIncome(
        type: TransactionType.income,
        amountMinor: 5000,
        accountId: accounts.accounts.first.id,
        categoryId: categories.categories
            .firstWhere((c) => c.name == 'Salary')
            .id,
        title: 'Account salary',
        date: now,
      );
      await transactions.addExpenseOrIncome(
        type: TransactionType.expense,
        amountMinor: 1,
        accountId: accounts.accounts.first.id,
        categoryId: categories.categories
            .firstWhere((c) => c.name == 'Shopping')
            .id,
        title: 'Tiny expense',
        date: now,
      );
    });
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final capture = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: capture,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: AccountOverviewScreen(
            accountId: accounts.accounts.first.id,
            accountStore: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Opens on the current month: only this month's expense counts, and
    // the older one is left out.
    expect(find.text('Account summary'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'Spent.*100\.01')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'Received.*50')), findsOneWidget);
    expect(
      find.text(DateFormat('MMM yyyy').format(DateTime.now())),
      findsOneWidget,
    );
    // The old chips are gone; the Transactions screen's ribbon replaces them.
    expect(find.text('This year'), findsNothing);
    expect(find.text('SBI'), findsOneWidget);
    final sharedCard = find.byType(AccountBalanceCard);
    expect(sharedCard, findsOneWidget);
    expect(
      find.descendant(of: sharedCard, matching: find.byType(MoneyCard)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sharedCard, matching: find.text('Balance')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: sharedCard,
        matching: find.byIcon(Icons.unfold_more_rounded),
      ),
      findsNothing,
    );
    expect(find.byTooltip('Show sbi balance'), findsOneWidget);
    await tester.tap(find.byTooltip('Show sbi balance'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide sbi balance'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide sbi balance'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Scrolling carries the account card away, while the ribbon stops just
    // under the header and stays there.
    final ribbon = find.text(DateFormat('MMM yyyy').format(DateTime.now()));
    final cardTop = tester.getTopLeft(find.text('SBI')).dy;
    final ribbonTop = tester.getTopLeft(ribbon).dy;
    // The pinned header must not be painted by a scrolling card's decoration.
    // Compare its actual rendered pixels at each intermediate drag frame.
    Future<Uint8List> headPixels() async {
      return (await tester.runAsync(() async {
        final render =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        final header = Uint8List.fromList(bytes.sublist(0, 45 * 360 * 4));
        image.dispose();
        return header;
      }))!;
    }

    final pinnedHeader = await headPixels();
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Spent')),
    );
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 16));
      final header = await headPixels();
      expect(
        header,
        orderedEquals(pinnedHeader),
        reason: 'Header pixels changed at scroll frame $step',
      );
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(NestedScrollView), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Spent'), const Offset(0, -400));
    await tester.pumpAndSettle();
    final pinned = tester.getTopLeft(ribbon).dy;
    expect(find.text('SBI'), findsNothing);
    expect(pinned, lessThan(ribbonTop));
    await tester.drag(find.text('Spent'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(ribbon).dy, pinned);
    // And back up again: the card returns.
    await tester.drag(find.text('Spent'), const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('SBI')).dy, cardTop);

    await tester.scrollUntilVisible(
      find.text('See all transactions'),
      200,
      scrollable: find
          .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
          .first,
    );
    await tester.ensureVisible(find.text('See all transactions'));
    await tester.pumpAndSettle();
    final footer = find
        .ancestor(
          of: find.text('See all transactions'),
          matching: find.byType(Positioned),
        )
        .first;
    expect(tester.widget<Positioned>(footer).child, isA<Padding>());
    await tester.tap(find.text('See all transactions'));
    await tester.pumpAndSettle();
    // The Transactions screen slides in over this page, on this account.
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.byType(AccountBalanceCard), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AccountBalanceCard),
        matching: find.byIcon(Icons.unfold_more_rounded),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Show sbi balance'), findsOneWidget);
    expect(find.text('Spent'), findsNothing);
    // Back returns to the account page.
    await tester.tap(find.byType(AppBackButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Transactions'), findsNothing);
    expect(find.text('See all transactions'), findsOneWidget);
    expect(find.byType(CategoryRankingList), findsOneWidget);
    expect(find.byType(BudgetProgressBar), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(CategoryRankingList),
        matching: find.text('<1%'),
      ),
      findsOneWidget,
    );
    final row = find.descendant(
      of: find.byType(CategoryRankingList),
      matching: find.text('Food & Beverage'),
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    final list = tester.widget<TransactionsScreen>(
      find.byType(TransactionsScreen),
    );
    expect(list.initialAccountId, accounts.accounts.first.id);
    expect(
      list.initialCategoryId,
      categories.categories.firstWhere((c) => c.name == 'Food & Beverage').id,
    );
    expect(list.initialType, TransactionType.expense);
    expect(list.initialPeriod!.anchor.month, DateTime.now().month);
    expect(find.text('Viewing category'), findsOneWidget);
    await tester.tap(find.byType(AppBackButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Account summary'), findsOneWidget);
    await tester.ensureVisible(find.text('Income'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    final salary = find.descendant(
      of: find.byType(CategoryRankingList),
      matching: find.text('Salary'),
    );
    await tester.ensureVisible(salary);
    await tester.pumpAndSettle();
    await tester.tap(salary);
    await tester.pumpAndSettle();
    final incoming = tester.widget<TransactionsScreen>(
      find.byType(TransactionsScreen),
    );
    expect(incoming.initialAccountId, accounts.accounts.first.id);
    expect(
      incoming.initialCategoryId,
      categories.categories.firstWhere((c) => c.name == 'Salary').id,
    );
    expect(incoming.initialType, TransactionType.income);
    expect(find.text('Account salary'), findsOneWidget);
    expect(find.text('Tiny expense'), findsNothing);
    await tester.tap(find.byType(AppBackButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Account summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
