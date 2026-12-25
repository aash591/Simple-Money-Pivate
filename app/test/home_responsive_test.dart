import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/budget_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/budget_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/home_layout.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/private_amount.dart';
import 'package:simple_money/ui/home/cards/cash_flow_card.dart';
import 'package:simple_money/ui/home/cards/overview_card.dart';
import 'package:simple_money/ui/home/cards/spending_card.dart';
import 'package:simple_money/ui/home/home_dashboard.dart';
import 'package:simple_money/ui/home/home_cards.dart';
import 'package:simple_money/ui/home/responsive_home_layout.dart';
import 'package:simple_money/ui/more/home_preview_data.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  test(
    'Home width breakpoints use actual viewport, including capped desktop',
    () {
      for (final (width, columns) in [
        (390.0, 1),
        (759.0, 1),
        (760.0, 2),
        (820.0, 2),
        (1199.0, 2),
        (1200.0, 3),
        (1280.0, 3),
        (1440.0, 3),
      ]) {
        expect(HomeResponsiveLayout.columnsForWidth(width), columns);
      }
      expect(HomeResponsiveLayout.maxContentWidthFor(390), 620);
      expect(HomeResponsiveLayout.maxContentWidthFor(2000), 1480);
    },
  );

  testWidgets(
    'grid keeps natural heights and ignores dynamically hidden tiles',
    (tester) async {
      final alert = ValueNotifier(false);
      addTearDown(alert.dispose);
      const first = ValueKey('first');
      const second = ValueKey('second');
      const third = ValueKey('third');
      const notice = ValueKey('notice');
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                HomeResponsiveGrid(
                  columns: 2,
                  children: [
                    const HomeGridTile(
                      child: SizedBox(key: first, height: 120),
                    ),
                    HomeGridTile(
                      span: 0,
                      child: ValueListenableBuilder(
                        valueListenable: alert,
                        builder: (context, visible, _) =>
                            SizedBox(key: notice, height: visible ? 50 : 0),
                      ),
                    ),
                    HomeGridTile(
                      child: SizedBox(
                        key: second,
                        height: 60,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => taps++,
                        ),
                      ),
                    ),
                    const HomeGridTile(
                      child: SizedBox(key: third, height: 100),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      Rect box(Key key) => tester.getRect(find.byKey(key));
      expect(box(first).top, box(second).top);
      expect(box(first).height, 120);
      expect(box(second).height, 60);
      expect(box(third).top, box(first).bottom);
      expect(box(third).left, box(first).left);
      alert.value = true;
      await tester.pumpAndSettle();
      expect(box(notice).top, box(first).bottom);
      expect(box(notice).width, closeTo(800, .1));
      expect(box(second).top, box(notice).bottom);
      expect(box(third).top, box(second).top);
      await tester.tap(find.byKey(second));
      expect(taps, 1);
      alert.value = false;
      await tester.pumpAndSettle();
      expect(box(first).top, box(second).top);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'real HomeDashboard responds to window resize and card arrangement',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory());
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final transactions = TransactionStore(
        TransactionRepository(db),
        accounts,
      );
      final budget = BudgetStore(BudgetRepository(db));
      final layout = HomeLayout();
      final mode = ValueNotifier(ThemeMode.dark);
      final scale = ValueNotifier(1.0);
      addTearDown(() async {
        mode.dispose();
        scale.dispose();
        layout.dispose();
        budget.dispose();
        transactions.dispose();
        categories.dispose();
        accounts.dispose();
        await db.close();
      });

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 850);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.runAsync(() async {
        await accounts.load();
        await categories.load();
        await transactions.load();
        await accounts.save(
          name: 'Wallet',
          currency: 'INR',
          digits: 2,
          openingBalance: 200000,
        );
        final date = DateTime.now();
        await transactions.addExpenseOrIncome(
          type: TransactionType.income,
          amountMinor: 100000,
          categoryId: categories.categories
              .firstWhere((c) => c.name == 'Salary')
              .id,
          accountId: accounts.accounts.first.id,
          date: date,
        );
        await transactions.addExpenseOrIncome(
          type: TransactionType.expense,
          amountMinor: 20000,
          categoryId: categories.categories
              .firstWhere((c) => c.name == 'Cafe')
              .id,
          accountId: accounts.accounts.first.id,
          date: date,
        );
      });

      for (final id in HomeCardId.values) {
        layout.setVisible(
          id,
          {
            HomeCardId.overview,
            HomeCardId.upcomingEmis,
            HomeCardId.spending,
            HomeCardId.incomeCategories,
            HomeCardId.cashFlow,
          }.contains(id),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark),
          builder: (context, child) => ValueListenableBuilder(
            valueListenable: scale,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(value)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: HomeLayoutScope(
              layout: layout,
              child: HomeDashboard(
                accountStore: accounts,
                categoryStore: categories,
                transactionStore: transactions,
                budgetStore: budget,
                themeMode: mode,
                onChangeThemeMode: (value) => mode.value = value,
                onOpenTransactions: (_) {},
                onOpenBudgets: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();
      final overview = find.byType(OverviewCard);
      final expense = find.byWidgetPredicate(
        (w) => w is SpendingCard && !w.incoming,
      );
      final income = find.byWidgetPredicate(
        (w) => w is SpendingCard && w.incoming,
      );
      final amount = find.byWidgetPredicate(
        (w) => w is PrivateAmount && w.label == 'Net savings',
      );
      expect(overview, findsOneWidget);
      expect(find.byType(HomeResponsiveGrid), findsNothing);
      expect(tester.getSize(overview).width, closeTo(354, .1));
      final amountState = tester.state(amount);

      Future<void> resize(double width, int columns) async {
        tester.view.physicalSize = Size(width, 850);
        await tester.pumpAndSettle();
        final grid = find.byType(HomeResponsiveGrid);
        if (columns == 1) {
          expect(grid, findsNothing);
        } else {
          expect(tester.widget<HomeResponsiveGrid>(grid).columns, columns);
        }
        expect(tester.state(amount), same(amountState));
        expect(tester.takeException(), isNull);
      }

      await resize(760, 2);
      expect(tester.getSize(overview).width, closeTo(724, .1));
      expect(
        tester.getTopLeft(expense).dy,
        closeTo(tester.getTopLeft(income).dy, .1),
      );
      expect(
        tester.getTopLeft(expense).dx,
        lessThan(tester.getTopLeft(income).dx),
      );
      await resize(820, 2);
      scale.value = 1.5;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await resize(1280, 3);
      expect(tester.getSize(overview).width, closeTo(1280 - 36, .1));
      expect(
        tester.getTopLeft(expense).dy,
        greaterThan(tester.getBottomLeft(overview).dy),
      );
      expect(
        tester.getTopLeft(expense).dx,
        lessThan(tester.getTopLeft(income).dx),
      );
      await resize(1440, 3);

      // Persistent user order controls row-major packing; a hidden card uses
      // no column and the next visible card fits naturally in that spot.
      layout.move(
        layout.order.indexOf(HomeCardId.incomeCategories),
        layout.order.indexOf(HomeCardId.spending),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(income).dy,
        greaterThan(tester.getBottomLeft(overview).dy),
      );
      expect(
        tester.getTopLeft(income).dx,
        lessThan(tester.getTopLeft(expense).dx),
      );
      layout.setVisible(HomeCardId.incomeCategories, false);
      await tester.pumpAndSettle();
      expect(income, findsNothing);
      expect(
        tester.getTopLeft(expense).dy,
        greaterThan(tester.getBottomLeft(overview).dy),
      );
      expect(find.byType(CashFlowCard), findsOneWidget);
      await resize(390, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'balanced grid aligns nearby heights and breaks large mismatches without reordering',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 850);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                HomeResponsiveGrid(
                  columns: 3,
                  balanced: true,
                  children: const [
                    HomeGridTile(
                      span: 0,
                      child: SizedBox(key: ValueKey('hero'), height: 190),
                    ),
                    HomeGridTile(
                      child: SizedBox(key: ValueKey('pace'), height: 310),
                    ),
                    HomeGridTile(
                      child: SizedBox(key: ValueKey('expense'), height: 350),
                    ),
                    HomeGridTile(
                      child: SizedBox(key: ValueKey('income'), height: 330),
                    ),
                    HomeGridTile(
                      child: SizedBox(key: ValueKey('cash'), height: 250),
                    ),
                    HomeGridTile(
                      child: SizedBox(key: ValueKey('large'), height: 500),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      Rect rect(String id) => tester.getRect(find.byKey(ValueKey(id)));
      expect(rect('hero').width, 1440);
      expect(rect('pace').top, rect('hero').bottom);
      expect(rect('pace').top, rect('income').top);
      expect(rect('pace').bottom, rect('expense').bottom);
      expect(rect('income').bottom, rect('expense').bottom);
      expect(rect('cash').top, rect('income').bottom);
      expect(rect('cash').height, 250);
      expect(rect('cash').width, 1440);
      expect(rect('large').top, rect('cash').bottom);
      expect(rect('large').height, 500);
    },
  );

  testWidgets('real Home cards fit wide grids at increased text size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final example = HomePreviewData.create();
    addTearDown(example.dispose);
    for (final (width, columns) in [(760.0, 2), (1280.0, 3), (1440.0, 3)]) {
      tester.view.physicalSize = Size(width, 850);
      for (final style in AppStyle.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(Brightness.dark, style: style),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  HomeResponsiveGrid(
                    columns: columns,
                    balanced: true,
                    children: [
                      for (final id in HomeCardId.values)
                        if (buildHomeCard(id, example.context) case final card?)
                          HomeGridTile(
                            span:
                                id == HomeCardId.overview ||
                                    id == HomeCardId.smsHistory ||
                                    id == HomeCardId.committed
                                ? 0
                                : 1,
                            child: card,
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        // This is a geometry/overflow test; a bounded render avoids waiting on
        // deliberately repeating preview animations or shimmer.
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${style.name} at $width',
        );
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
