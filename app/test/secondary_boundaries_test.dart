import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/action_buttons.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/components/create_icon_screen.dart';
import 'package:simple_money/ui/components/page_slider.dart';
import 'package:simple_money/ui/components/search_field.dart';
import 'package:simple_money/ui/components/secondary_header.dart';
import 'package:simple_money/ui/components/segmented_pill.dart';
import 'package:simple_money/ui/components/select_icon_screen.dart';
import 'package:simple_money/ui/more/loans/loan_flow_screen.dart';
import 'package:simple_money/ui/more/pro/pro_screen.dart';

void main() {
  for (final width in [390.0, 680.0, 1440.0]) {
    final content = width < 620 ? width : 620.0;
    final left = (width - content) / 2;
    final right = left + content;

    void init(WidgetTester tester) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    void column(WidgetTester tester, Finder finder, {double inset = 0}) {
      final rect = tester.getRect(finder);
      expect(rect.left, closeTo(left + inset, .5));
      expect(rect.right, closeTo(right - inset, .5));
    }

    void within(WidgetTester tester, Finder finder) {
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(left - .5));
      expect(rect.right, lessThanOrEqualTo(right + .5));
    }

    testWidgets(
      'Icon picker responsive chrome, tabs, search and grid at $width',
      (tester) async {
        init(tester);
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  child: const Text('Open picker'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SelectIconScreen(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open picker'));
        await tester.pumpAndSettle();
        column(tester, find.byType(SearchableHeader));
        column(tester, find.byType(SegmentedPillTabBar), inset: 16);
        column(tester, find.byType(TabBarView));
        within(tester, find.byType(AppBackButton));
        within(tester, find.byType(AppSearchButton));
        expect(
          tester.getRect(find.byType(FloatingActionButton)).right,
          closeTo(right - 16, .5),
        );

        await tester.tap(find.text('Services'));
        await tester.pumpAndSettle();
        column(tester, find.byType(TabBarView));
        expect(find.text('Services & subscriptions'), findsOneWidget);
        await tester.tap(find.text('Banks'));
        await tester.pumpAndSettle();
        column(tester, find.byType(SegmentedPillTabBar), inset: 16);
        await tester.tap(find.byType(AppSearchButton));
        await tester.pumpAndSettle();
        final field = find.byKey(const Key('icon-search'));
        within(tester, field);
        await tester.enterText(field, 'SBI');
        await tester.pumpAndSettle();
        expect(find.byType(FloatingActionButton), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('3D'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.byType(CreateIconScreen), findsOneWidget);
        column(tester, find.byType(SecondaryHeader));
        within(tester, find.byKey(const Key('icon-name')));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('Loan wizard header, pages and action bar at $width', (
      tester,
    ) async {
      init(tester);
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final transactions = TransactionStore(
        TransactionRepository(db),
        accounts,
      );
      final loans = LoanStore(
        LoanRepository(db),
        accountStore: accounts,
        categoryStore: categories,
        transactionStore: transactions,
      );
      addTearDown(() async {
        loans.dispose();
        transactions.dispose();
        categories.dispose();
        accounts.dispose();
        await db.close();
      });
      await tester.pumpWidget(MaterialApp(home: LoanFlowScreen(store: loans)));
      await tester.pumpAndSettle();
      column(tester, find.byType(SecondaryHeader));
      column(tester, find.byType(PageSlider));
      column(tester, find.byType(ActionButtonBar));
      within(tester, find.byType(AppBackButton));
      expect(find.text('Continue'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Owned Pro hero and back at $width', (tester) async {
      init(tester);
      final pro = ProController.instance;
      final subscribed = pro.subscribed;
      pro.subscribed = true;
      addTearDown(() => pro.subscribed = subscribed);
      await tester.pumpWidget(const MaterialApp(home: ProScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      within(tester, find.byType(AppBackButton));
      expect(find.text('SimpleMoney'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
