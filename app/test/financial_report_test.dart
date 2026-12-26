import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:simple_money/data/people_platform.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/financial_report_pdf.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/financial_report_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/feature_page.dart';
import 'package:simple_money/ui/components/app_toggle.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/more/reports/financial_reports_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late AccountStore accounts;
  late CategoryStore categories;
  late TransactionStore transactions;
  late FinancialReportRepository repo;
  late TransactionRepository tx;
  late int cash, bank, foreign, food, salary, debts, adjust, emi;
  final today = DateTime(2026, 12, 25);
  final range = ReportRange(DateTime(2026, 12, 1), DateTime(2026, 12, 25));
  const inr = SingleCurrency('INR', 2);
  final combined = CombinedCurrency(
    'INR',
    2,
    rates: {'USD': .01},
    rateDate: today,
  );
  Future<int> account(String name, {String currency = 'INR'}) async {
    await accounts.save(
      name: name,
      currency: currency,
      digits: 2,
      openingBalance: 10000000,
    );
    return accounts.accounts.firstWhere((a) => a.name == name).id;
  }

  Future<int> category(String name, String type) => db.customInsert(
    'INSERT INTO categories(name,type,sort_order) VALUES(?,?,999)',
    variables: [Variable(name), Variable(type)],
  );
  Future<int> entry(
    int amount,
    DateTime date, {
    bool income = false,
    int? id,
    int? cat,
  }) => tx.addExpenseOrIncome(
    type: income ? TransactionType.income : TransactionType.expense,
    amountMinor: amount,
    accountId: id ?? cash,
    categoryId: cat ?? (income ? salary : food),
    date: date,
    title: 'SECRET transaction title',
    note: 'SECRET note',
  );
  Future<void> transfer(int from, int to, int amount, int received) =>
      tx.addTransfer(
        amountMinor: amount,
        toAmountMinor: received,
        fromAccountId: from,
        toAccountId: to,
        date: DateTime(2026, 12, 4),
      );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    accounts = AccountStore(AccountRepository(db));
    categories = CategoryStore(CategoryRepository(db));
    tx = TransactionRepository(db);
    transactions = TransactionStore(tx, accounts);
    repo = FinancialReportRepository(db);
    await accounts.load();
    await categories.load();
    await transactions.load();
    cash = await account('SECRET primary bank');
    bank = await account('Second bank');
    foreign = await account('Foreign bank', currency: 'USD');
    food = categories.categories.firstWhere((c) => c.name == 'Cafe').id;
    salary = categories.categories.firstWhere((c) => c.name == 'Salary').id;
    debts = await category('Money borrowed', 'debt_loan');
    adjust = await category(balanceAdjustmentCategory, 'debt_loan');
    emi = await category('Loan EMI', 'expense');
    ProController.enforceLimits = true;
    ProController.instance.subscribed = false;
  });
  tearDown(() async {
    ProController.instance.subscribed = false;
    ProController.enforceLimits = true;
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
  Future<void> fixture() async {
    await entry(100000, DateTime(2026, 12, 1), income: true);
    await entry(15000, DateTime(2026, 12, 2));
    await entry(4000, DateTime(2026, 12, 3), income: true, cat: debts);
    await entry(500, DateTime(2026, 12, 5), cat: adjust);
    await transfer(cash, bank, 5000, 5000);
    // Known cross-border difference: INR 100 sent; USD .90 received = INR 90.
    await transfer(cash, foreign, 10000, 90);
    await entry(100, DateTime(2026, 12, 9), id: foreign);
    await entry(10000, DateTime(2026, 12, 12), cat: emi);
    final loanTx = await entry(11000, DateTime(2026, 12, 15), cat: emi);
    final terms = LoanTerms(
      lender: 'SECRET lender',
      kind: LoanKind.personal,
      icon: 'bank',
      principal: 100000,
      openingBalance: 100000,
      rate: 0,
      months: 10,
      emi: 10000,
      paidBefore: 0,
      firstDue: DateTime(2026, 12, 1),
      day: 1,
      currency: 'INR',
      digits: 2,
    );
    final loan = await db.customInsert(
      'INSERT INTO loans(payload,account_id) VALUES(?,?)',
      variables: [Variable(jsonEncode(terms.toJson())), Variable(cash)],
    );
    Future<void> event(int? txn, int n, {bool off = false}) => db.customInsert(
      'INSERT INTO loan_events(loan_id,kind,installment,payload,account_id,transaction_id) VALUES(?,?,?,?,?,?)',
      variables: [
        Variable(loan),
        const Variable('emi'),
        Variable(n),
        Variable(
          jsonEncode(
            LoanEvent(
              id: n,
              kind: LoanEventKind.emi,
              date: DateTime(2026, 12, 15),
              principal: 9000,
              interest: 1700,
              fee: 300,
              offLedger: off,
            ).toJson(),
          ),
        ),
        Variable(off ? null : cash),
        Variable(txn),
      ],
    );
    await event(loanTx, 1);
    await event(null, 2, off: true);
    await entry(2500, DateTime(2026, 12, 23), id: bank);
    await accounts.load();
    await categories.load();
    await transactions.load();
  }

  test('income/spending, external/internal transfer effects, debt, corrections and exact loan split', () async {
    await fixture();
    final balances = (await accounts.repository.load())
        .map((a) => a.balanceMinor)
        .toList();
    final report = await repo.load(
      range,
      combined,
      now: today,
      includeEntries: true,
    );
    final p = report.current;
    expect(p.complete, isTrue);
    expect(p.income, 100000);
    expect(p.expense, 48500);
    expect(p.debt, 4000);
    expect(p.debtIn, 4000);
    expect(p.debtOut, 0);
    expect(p.cashIn, 104000);
    expect(p.cashOut, 48500);
    expect(p.netCashFlow, 55500);
    expect(p.adjustments, -500);
    expect(p.internalTransfers, 2);
    expect(p.transferVariance, -1000);
    expect(p.transferIn, 0);
    expect(p.transferOut, 0);
    expect(p.loanPrincipal, 9000);
    expect(p.loanInterest, 1700);
    expect(p.loanFees, 300);
    expect(p.loanUnsplit, 10000);
    expect(p.loanPayments, 21000);
    expect(p.categories.fold<int>(0, (n, c) => n + c.amount), p.expense);
    expect(p.netMovement, 54000);
    expect(p.netCashFlow + p.adjustments + p.transferVariance, p.netMovement);
    expect(p.entries.fold<int>(0, (n, e) => n + e.amount), p.netMovement);
    expect(p.entries.toString(), isNot(contains('SECRET')));
    expect(report.scopeLabel, isNot(contains('SECRET')));
    expect(
      (await accounts.repository.load()).map((a) => a.balanceMinor),
      balances,
    );
    final single = await repo.load(range, inr, now: today);
    expect(single.current.expense, 38500);
    expect(single.current.transferOut, 10000);
    expect(single.current.internalTransfers, 1);
    final selected = await repo.load(range, inr, accountId: cash, now: today);
    expect(selected.current.transferOut, 15000);
    expect(selected.current.transferIn, 0);
    expect(selected.current.expense, 36000);
    expect(selected.current.cashIn, 104000);
    expect(selected.current.cashOut, 51000);
    expect(selected.current.netCashFlow, 53000);
    expect(selected.current.netMovement, 52500);
    expect(selected.scopeLabel, isNot(contains('SECRET')));
    final destination = await repo.load(
      range,
      inr,
      accountId: bank,
      now: today,
    );
    expect(destination.current.transferIn, 5000);
    expect(destination.current.expense, 2500);
  });

  test('gross debt flows and cross-currency scope reconcile exactly without double counting', () async {
    await entry(6000, range.start, income: true, cat: debts);
    await entry(2000, range.start, cat: debts);
    // USD .50 received and .20 paid; saved rate .01 USD/INR.
    await entry(50, range.start, income: true, id: foreign, cat: debts);
    await entry(20, range.start, id: foreign, cat: debts);
    await entry(1000, range.start, income: true, cat: adjust);
    await transfer(cash, bank, 5000, 5000);
    await transfer(cash, foreign, 10000, 90);
    final all = (await repo.load(range, combined, now: today)).current;
    expect(all.debtIn, 11000);
    expect(all.debtOut, 4000);
    expect(all.debt, 7000);
    expect(all.cashIn, 11000);
    expect(all.cashOut, 4000);
    expect(all.netCashFlow, 7000);
    expect(all.adjustments, 1000);
    expect(all.transferVariance, -1000);
    expect(
      all.netMovement,
      all.netCashFlow + all.adjustments + all.transferVariance,
    );
    final scoped = (await repo.load(
      range,
      inr,
      accountId: cash,
      now: today,
    )).current;
    expect(scoped.debtIn, 6000);
    expect(scoped.debtOut, 2000);
    expect(scoped.transferOut, 15000);
    expect(scoped.cashOut, 17000);
    expect(scoped.netCashFlow, -11000);
    expect(scoped.netMovement, -10000);
  });

  test(
    'missing current FX suppresses export and native scope still exact',
    () async {
      await fixture();
      final report = await repo.load(
        range,
        const CombinedCurrency('INR', 2),
        now: today,
      );
      expect(report.current.complete, isFalse);
      expect(report.current.missing, contains('USD'));
      await expectLater(renderFinancialReportPdf(report), throwsStateError);
      expect(
        (await repo.load(range, inr, now: today)).current.complete,
        isTrue,
      );
    },
  );
  test('equal calendar day prior coverage; today, sparse history and invalid dates', () async {
    expect(ReportRange.month(today).last, today);
    expect(range.previous.days, range.days);
    expect(range.previous.start, DateTime(2026, 11, 7));
    final empty = await repo.load(range, inr, now: today);
    expect(empty.current.count, 0);
    expect(empty.comparable, isFalse);
    for (final period in [range, range.previous]) {
      for (final d in [0, 5, 14, 20])
        await entry(100, ReportRange.shift(period.start, d));
    }
    expect((await repo.load(range, inr, now: today)).comparable, isTrue);
    final todayIncluded = ReportRange(range.start, ReportRange.shift(today, 1));
    expect(
      (await repo.load(todayIncluded, inr, now: today)).comparable,
      isFalse,
    );
    await expectLater(
      repo.load(ReportRange(range.end, range.start), inr, now: today),
      throwsArgumentError,
    );
    await expectLater(
      repo.load(
        range,
        const SingleCurrency('USD', 2),
        accountId: cash,
        now: today,
      ),
      throwsStateError,
    );
    await entry(100, range.previous.start, id: foreign);
    final missingBefore = await repo.load(
      range,
      const CombinedCurrency('INR', 2),
      now: today,
    );
    expect(missingBefore.current.complete, isTrue);
    expect(missingBefore.comparable, isFalse);
  });

  test('malformed loan split remains unsplit and archived account history included', () async {
    await fixture();
    await db.customUpdate(
      r"UPDATE loan_events SET payload=json_set(payload,'$.principal',1) WHERE transaction_id IS NOT NULL",
    );
    await db.customUpdate(
      'UPDATE accounts SET archived_at=? WHERE id=?',
      variables: [Variable(today.millisecondsSinceEpoch), Variable(bank)],
    );
    final report = await repo.load(range, inr, now: today);
    expect(report.current.loanUnsplit, 21000);
    expect(report.current.loanPrincipal, 0);
    expect(report.current.expense, 38500);
    expect(report.current.entries, isEmpty);
  });

  test(
    'overflowing converted sums never produce plausible partial totals',
    () async {
      await entry(100, range.start, id: foreign);
      final report = await repo.load(
        range,
        const CombinedCurrency('INR', 2, rates: {'USD': 1e-15}),
        now: today,
      );
      expect(report.current.complete, isFalse);
      await expectLater(renderFinancialReportPdf(report), throwsStateError);
    },
  );
  testWidgets(
    'Android sharing uses dedicated report path and retains debt document path',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(PeoplePlatform.channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(PeoplePlatform.channel, null);
        debugDefaultTargetPlatformOverride = null;
      });
      final bytes = Uint8List.fromList('%PDF-'.codeUnits);
      await const PeoplePlatform().shareFinancialReport(bytes);
      await const PeoplePlatform().shareDebtStatement(bytes, document: true);
      expect(calls.map((c) => c.method), [
        'shareFinancialReport',
        'shareDebtStatement',
      ]);
      expect(calls.first.arguments['bytes'], bytes);
      expect(calls.last.arguments['mime'], 'application/pdf');
    },
  );
  testWidgets('PDF with many detail rows is paginated and export is opt-in', (
    tester,
  ) async {
    if (const bool.fromEnvironment('REPORT_PREVIEW'))
      await tester.runAsync(loadPreviewFonts);
    await tester.runAsync(() async {
      await fixture();
      for (var i = 0; i < 45; i++) {
        final c = await category(
          'Category ${i + 1} - long expense category',
          'expense',
        );
        await entry(1000 + i, DateTime(2026, 12, i % 23 + 1), cat: c);
      }
    });
    final summary = (await tester.runAsync(
      () => repo.load(range, combined, now: today),
    ))!;
    final detailed = (await tester.runAsync(
      () => repo.load(range, combined, now: today, includeEntries: true),
    ))!;
    expect(summary.current.entries, isEmpty);
    expect(detailed.current.entries.length, greaterThan(45));
    await tester.runAsync(() async {
      final bytes = await renderFinancialReportPdf(summary);
      final withEntries = await renderFinancialReportPdf(
        detailed,
        branding: false,
      );
      final text = latin1.decode(withEntries);
      expect(text, startsWith('%PDF-1.4'));
      expect(RegExp(r'/Type /Page\s').allMatches(text).length, greaterThan(2));
      expect(bytes.length, lessThan(withEntries.length));
      expect(text, isNot(contains('SECRET')));
      if (const bool.fromEnvironment('REPORT_PREVIEW')) {
        await Directory('build/report_preview').create(recursive: true);
        await File('build/report_preview/summary.pdf').writeAsBytes(bytes);
        await File('build/report_preview/detail.pdf').writeAsBytes(withEntries);
      }
    });
  });

  testWidgets(
    'More reports entry Pro gate, real preview, opt-in export and narrow/wide layout',
    (tester) async {
      await tester.runAsync(fixture);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      if (const bool.fromEnvironment('REPORT_PREVIEW'))
        await tester.runAsync(loadPreviewFonts);
      final key = GlobalKey();
      Future<void> screen(Widget home) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(Brightness.dark),
              home: home,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> waitFor(String value) async {
        for (var i = 0; i < 30 && find.text(value).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text(value), findsOneWidget);
      }

      Future<void> capture(String label) async {
        if (!const bool.fromEnvironment('REPORT_PREVIEW')) return;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1.5);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          await Directory('build/report_preview').create(recursive: true);
          await File('build/report_preview/$label.png').writeAsBytes(bytes);
          image.dispose();
        });
      }

      await screen(
        Scaffold(
          body: MoreScreen(
            store: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Reports'),
        230,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.text('Explore Pro'), findsOneWidget);
      ProController.instance.subscribed = true;
      await tester.pumpWidget(const SizedBox());
      FinancialReport? exported;
      // Avoid waiting for an asynchronous DB future while pumping fake time.
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    FeatureRoute<void>(
                      FinancialReportsScreen(
                        accounts: accounts,
                        transactions: transactions,
                        initialScope: inr,
                        now: today,
                        exportPdf: (report, branding) async {
                          exported = report;
                        },
                      ),
                    ),
                  ),
                  child: const Text('Open fixture report'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open fixture report'));
      await tester.pump();
      await waitFor('PDF report');
      expect(find.text('1 Dec 2026 - 25 Dec 2026'), findsOneWidget);
      Future<void> scrollTop() async {
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
      }

      await scrollTop();
      await capture('phone-scope');
      await tester.scrollUntilVisible(
        find.text('PDF report'),
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await capture('phone-dark');
      expect(find.text('Income minus spending'), findsNothing);
      expect(find.text('Categories'), findsNothing);
      expect(find.text('Recorded cash flow'), findsOneWidget);
      tester.view.physicalSize = const Size(1200, 900);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      await scrollTop();
      await capture('wide-dark');
      expect(
        tester.getTopLeft(find.text('PDF report')).dy,
        lessThan(tester.getTopLeft(find.text('Recorded cash flow')).dy),
      );
      expect(find.text('Money in'), findsOneWidget);
      expect(find.text('Money out'), findsOneWidget);
      expect(find.text('Net recorded movement'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Recorded cash flow'),
        230,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await capture('wide-cash-flow');
      expect(exported, isNull);
      await tester.scrollUntilVisible(
        find.text('Save / share PDF'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      expect(exported, isNotNull);
      expect(exported!.includesEntries, isFalse);
      expect(exported!.current.entries, isEmpty);
      final tile = find.widgetWithText(AppToggleTile, 'Include entry details');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      await waitFor('PDF report');
      expect(tester.widget<AppToggleTile>(tile).value, isTrue);
      await tester.scrollUntilVisible(
        find.text('Save / share PDF'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      expect(exported!.includesEntries, isTrue);
      expect(exported!.current.entries, isNotEmpty);
      await scrollTop();
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last 30 days'));
      await tester.pump();
      await waitFor('PDF report');
      await scrollTop();
      await tester.ensureVisible(find.text('All accounts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All accounts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second bank'));
      await tester.pump();
      await waitFor('PDF report');
      await tester.ensureVisible(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save / share PDF'));
      await tester.pumpAndSettle();
      expect(exported!.range.days, 30);
      expect(exported!.range.last, today);
      expect(exported!.account?.id, bank);
      expect(exported!.scopeLabel, isNot(contains('Second bank')));
      expect(tester.takeException(), isNull);
    },
  );
}
