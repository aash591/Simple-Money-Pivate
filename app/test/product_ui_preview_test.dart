import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/savings_goal_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/domain/saved_savings_goal.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/feature_page.dart';
import 'package:simple_money/ui/components/adaptive_sheet.dart';
import 'package:simple_money/ui/more/reports/financial_reports_screen.dart';
import 'package:simple_money/ui/more/accounts/account_overview_screen.dart';
import 'package:simple_money/ui/components/private_amount.dart';
import 'package:simple_money/ui/more/savings_goals/savings_goals_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'preview_fonts.dart';

/// Product-review captures use ordinary phone proportions and normal text.
/// Narrow / large-text checks remain separate in the feature regression tests.
void main() {
  testWidgets('normal phone product screenshots with realistic demo data', (
    tester,
  ) async {
    if (!const bool.fromEnvironment('PRODUCT_UI_PREVIEW')) return;
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final client = http.Client();
    final mainCurrency = MainCurrencyController(
      accounts,
      ExchangeRates(db, client),
      isOnline: () async => false,
    );
    addTearDown(() {
      mainCurrency.dispose();
      client.close();
    });
    final categories = CategoryStore(CategoryRepository(db));
    final tx = TransactionRepository(db);
    final transactions = TransactionStore(tx, accounts);
    final goals = SavingsGoalRepository(db);
    final pro = ProController.instance;
    final oldPro = pro.subscribed;
    pro.subscribed = true;
    addTearDown(() async {
      pro.subscribed = oldPro;
      transactions.dispose();
      categories.dispose();
      accounts.dispose();
      await db.close();
    });

    await tester.runAsync(() async {
      await loadPreviewFonts();
      await accounts.load();
      await categories.load();
      await transactions.load();
      await accounts.save(
        name: 'Salary account',
        icon: 'wallet_one',
        lastDigits: '1234',
        currency: 'INR',
        digits: 2,
        openingBalance: 2300000,
      );
      await accounts.save(
        name: 'Savings bank',
        icon: 'bank',
        lastDigits: '6789',
        currency: 'INR',
        digits: 2,
        openingBalance: 5400000,
      );
      final bank = accounts.accounts
          .firstWhere((a) => a.name == 'Salary account')
          .id;
      final savings = accounts.accounts
          .firstWhere((a) => a.name == 'Savings bank')
          .id;
      final food = categories.categories.firstWhere((c) => c.name == 'Cafe').id;
      final salary = categories.categories
          .firstWhere((c) => c.name == 'Salary')
          .id;
      final debt = await db.customInsert(
        'INSERT INTO categories(name,type,sort_order) VALUES(?,?,999)',
        variables: [Variable('Borrowed money'), Variable('debt_loan')],
      );
      final correction = await db.customInsert(
        'INSERT INTO categories(name,type,sort_order) VALUES(?,?,999)',
        variables: [Variable(balanceAdjustmentCategory), Variable('debt_loan')],
      );
      Future<void> entry(
        int amount,
        int day,
        int category,
        String title, {
        bool income = false,
      }) async {
        await tx.addExpenseOrIncome(
          type: income ? TransactionType.income : TransactionType.expense,
          amountMinor: amount,
          accountId: bank,
          categoryId: category,
          date: DateTime(2026, 12, day),
          title: title,
        );
      }

      await entry(4200000, 5, salary, 'Salary', income: true);
      await entry(310000, 8, debt, 'Borrowed from friend', income: true);
      await entry(1200000, 6, food, 'Rent and household expenses');
      await entry(300000, 9, food, 'Groceries and dining');
      await entry(680000, 15, food, 'Travel and shopping');
      await entry(250000, 18, debt, 'Repaid a friend');
      await entry(15000, 20, correction, 'Balance correction');
      await tx.addTransfer(
        amountMinor: 600000,
        toAmountMinor: 600000,
        fromAccountId: bank,
        toAccountId: savings,
        date: DateTime(2026, 12, 12),
      );
      await accounts.load();
      await transactions.load();
      await goals.save(
        SavingsGoalDraft(
          name: 'Emergency fund',
          currency: 'INR',
          digits: 2,
          targetMinor: 7500000,
          savedMinor: 3250000,
          accountId: savings,
          deadline: DateTime(2027, 3, 31),
          funding: GoalFunding.reserved,
        ),
        now: DateTime(2026, 12, 26),
      );
      await goals.save(
        SavingsGoalDraft(
          name: 'Goa trip',
          currency: 'INR',
          digits: 2,
          targetMinor: 2500000,
          savedMinor: 1250000,
          accountId: savings,
          deadline: DateTime(2027, 2, 15),
          funding: GoalFunding.reserved,
        ),
        now: DateTime(2026, 12, 26),
      );
    });

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 860);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 16);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final key = GlobalKey();
    final now = DateTime(2026, 12, 26);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (_, child) =>
              MainCurrencyScope(controller: mainCurrency, child: child!),
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      FeatureRoute<void>(
                        SavingsGoalsScreen(
                          accounts: accounts,
                          repository: goals,
                          now: now,
                        ),
                      ),
                    ),
                    child: const Text('Open demo goals'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      FeatureRoute<void>(
                        AccountOverviewScreen(
                          accountId: accounts.accounts
                              .firstWhere((a) => a.name == 'Savings bank')
                              .id,
                          accountStore: accounts,
                          categoryStore: categories,
                          transactionStore: transactions,
                        ),
                      ),
                    ),
                    child: const Text('Open demo account'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      FeatureRoute<void>(
                        FinancialReportsScreen(
                          accounts: accounts,
                          transactions: transactions,
                          initialScope: const SingleCurrency('INR', 2),
                          now: now,
                        ),
                      ),
                    ),
                    child: const Text('Open demo reports'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> waitFor(String label) async {
      for (var i = 0; i < 40 && find.text(label).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text(label), findsOneWidget);
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
      // Real engine asset decoding may finish after the fake test clock settles.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
        await Directory('build/product_ui_preview').create(recursive: true);
        await File('build/product_ui_preview/$name.png').writeAsBytes(bytes);
        image.dispose();
      });
    }

    Future<void> scrollTo(String title) async {
      final found = find.text(title);
      if (found.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          found,
          220,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(
        tester.element(found),
        alignment: .02,
        duration: Duration.zero,
      );
      await tester.pumpAndSettle();
    }

    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/icon_packs/3d/deposit.webp'),
        tester.element(find.text('Open demo goals')),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Open demo goals'));
    await waitFor('Goa trip');
    await capture('01-goals-list');
    await tester.ensureVisible(find.text('Emergency fund'));
    await tester.tap(find.text('Emergency fund'));
    await waitFor('Set aside');
    await capture('02-goal-detail');
    await scrollTo('Plan contributions');
    await tester.tap(find.text('Plan contributions'));
    await tester.pumpAndSettle();
    expect(find.text('Per week'), findsOneWidget);
    await scrollTo('Plan contributions');
    await capture('03-goal-plan');
    await tester.tap(find.text('Plan contributions'));
    await tester.pumpAndSettle();
    await scrollTo('Set aside');
    await tester.tap(find.text('Set aside'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('goal-contribution')), '5000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await capture('04-record-savings');
    await tester.tap(
      find.descendant(
        of: find.byType(SheetPage),
        matching: find.text('Set aside'),
      ),
    );
    for (
      var i = 0;
      i < 40 &&
          find.byKey(const Key('goal-contribution')).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await waitFor('Set aside');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(goals.load))!
          .firstWhere((g) => g.name == 'Emergency fund')
          .recordedMinor,
      3750000,
    );
    await scrollTo('Release');
    await tester.tap(find.text('Release'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('goal-contribution')), '5000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await capture('10-release-money');
    await tester.tap(
      find.descendant(
        of: find.byType(SheetPage),
        matching: find.text('Release'),
      ),
    );
    for (
      var i = 0;
      i < 40 &&
          find.byKey(const Key('goal-contribution')).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await waitFor('Set aside');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(goals.load))!
          .firstWhere((g) => g.name == 'Emergency fund')
          .recordedMinor,
      3250000,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New goal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('goal-name')), 'New laptop');
    await tester.tap(find.byTooltip('Change goal icon'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search icons'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('icon-search')), 'laptop');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('laptop'));
    await tester.pumpAndSettle();
    await capture('11-goal-step-name');
    await tester.tap(find.byKey(const Key('goal-continue')));
    await tester.pumpAndSettle();
    for (final digit in '40000'.split('')) {
      final key = find.descendant(
        of: find.byKey(const Key('goal-target-keypad')),
        matching: find.text(digit),
      );
      await tester.ensureVisible(key);
      await tester.tap(key);
      await tester.pump();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('No target date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Remove date'), findsOneWidget);
    await tester.tap(find.text('Remove date'));
    await tester.pumpAndSettle();
    expect(find.text('No target date'), findsOneWidget);
    await capture('11-goal-step-target');
    await tester.tap(find.text('INR'));
    await tester.pumpAndSettle();
    await waitFor('India');
    await capture('11b-currency-aurora');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('goal-continue')));
    await tester.pumpAndSettle();
    await scrollTo('Choose a cash or bank account');
    await tester.tap(find.text('Choose a cash or bank account'));
    await tester.pumpAndSettle();
    expect(find.text('Select account'), findsOneWidget);
    expect(find.text('All accounts'), findsNothing);
    await capture('12a-goal-account-picker');
    await tester.tap(find.text('Savings bank'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('goal-saved')), '5000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await capture('12-goal-step-funding');
    await tester.tap(find.byKey(const Key('goal-continue')));
    await tester.pumpAndSettle();
    await capture('13-goal-step-review');
    // Going back preserves the entered account and amount, and nothing is saved yet.
    expect((await tester.runAsync(goals.load))!.length, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Savings bank'), findsOneWidget);
    expect(find.byKey(const Key('goal-saved')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('goal-saved')))
          .controller!
          .text,
      '5000',
    );
    await tester.tap(find.byKey(const Key('goal-continue')));
    await tester.pumpAndSettle();
    // Actually save and verify it is account-backed, then delete only the demo
    // goal so the account screenshot still reflects the two initial goals.
    final save = find.byKey(const Key('save-savings-goal'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    for (
      var i = 0;
      i < 40 &&
          find.byKey(const Key('save-savings-goal')).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await waitFor('New laptop');
    await tester.runAsync(() async {
      final laptop = (await goals.load()).firstWhere(
        (g) => g.name == 'New laptop',
      );
      expect(laptop.icon, 'laptop');
      expect(laptop.funding, GoalFunding.reserved);
      expect(laptop.savedMinor, 500000);
      expect(laptop.deadline, isNull);
      expect(laptop.estimate(now), isNull);
      await goals.delete(laptop);
    });
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open demo account'));
    await waitFor('Set aside for goals');
    await tester.tap(find.byType(PrivateAmount).first);
    await tester.pumpAndSettle();
    await capture('09-account-allocation');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open demo reports'));
    await waitFor('PDF report');
    await capture('05-report-scope');
    await scrollTo('PDF report');
    await capture('06-report-export');
    await scrollTo('Recorded cash flow');
    await capture('07-cash-flow');
    await scrollTo('Balance movement');
    await capture('08-balance-movement');
    expect(tester.takeException(), isNull);
  });
}
