import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/cash_flow_forecast_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/recurring_payment_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/domain/recurring_payment.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/forecast/cash_flow_forecast_screen.dart';
import 'package:simple_money/ui/components/charts/charts.dart';
import 'package:simple_money/ui/components/app_toggle.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late AccountStore accounts;
  late CategoryStore categories;
  late TransactionStore transactions;
  late TransactionRepository tx;
  late CashFlowForecastRepository repo;
  late RecurringPaymentRepository recurring;
  late int cash, food, salary, loanCategory;
  const scope = SingleCurrency('INR', 2);
  final today = DateTime(2026, 12, 25);
  DateTime day(int n) => CashFlowForecastRepository.shift(today, n);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    accounts = AccountStore(AccountRepository(db));
    categories = CategoryStore(CategoryRepository(db));
    tx = TransactionRepository(db);
    transactions = TransactionStore(tx, accounts);
    repo = CashFlowForecastRepository(db);
    recurring = RecurringPaymentRepository(db);
    await accounts.load();
    await categories.load();
    await transactions.load();
    await accounts.save(
      name: 'Cash',
      currency: 'INR',
      digits: 2,
      openingBalance: 500000,
    );
    cash = accounts.accounts.single.id;
    food = categories.categories.firstWhere((c) => c.name == 'Cafe').id;
    salary = categories.categories.firstWhere((c) => c.name == 'Salary').id;
    loanCategory = await db.customInsert(
      "INSERT INTO categories(name,type,sort_order) VALUES('Loan EMI','expense',999)",
    );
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
  Future<int> account(
    String name,
    int balance, {
    String currency = 'INR',
    AccountType type = AccountType.bank,
    bool broker = false,
  }) async {
    await accounts.save(
      name: name,
      currency: currency,
      digits: 2,
      openingBalance: balance,
      type: type,
      broker: broker,
    );
    return accounts.accounts.firstWhere((a) => a.name == name).id;
  }

  Future<int> entry(
    int amount,
    int offset, {
    int? from,
    int? category,
    String? title,
    bool income = false,
  }) => tx.addExpenseOrIncome(
    type: income ? TransactionType.income : TransactionType.expense,
    amountMinor: amount,
    accountId: from ?? cash,
    categoryId: category ?? food,
    title: title,
    date: day(offset),
  );
  Future<int> bill(
    String name,
    int amount,
    int offset, {
    bool incoming = false,
    int? from,
    int? category,
    BillingCycle cycle = BillingCycle.monthly,
  }) => recurring.add(
    RecurringPaymentDraft(
      name: name,
      icon: null,
      amountMinor: amount,
      cycle: cycle,
      nextDue: day(offset),
      accountId: from ?? cash,
      categoryId: category ?? food,
      remind: false,
      incoming: incoming,
    ),
  );
  Future<int> loan(
    String name,
    int offset, {
    int? from,
    bool tracked = false,
  }) async {
    final terms = LoanTerms(
      lender: name,
      kind: LoanKind.personal,
      icon: 'wallet_one',
      principal: 60000,
      openingBalance: 60000,
      rate: 0,
      months: 6,
      emi: 10000,
      paidBefore: 0,
      firstDue: day(offset),
      day: day(offset).day,
      currency: 'INR',
      digits: 2,
      startDate: tracked ? day(-30) : null,
      snapshotDate: tracked ? day(-30) : null,
    );
    return db.customInsert(
      'INSERT INTO loans(payload,account_id) VALUES(?,?)',
      variables: [Variable(jsonEncode(terms.toJson())), Variable(from ?? cash)],
    );
  }

  Future<void> loanEvent(
    int loanId,
    int? linked, {
    bool offLedger = false,
  }) async {
    final event = LoanEvent(
      id: 0,
      kind: LoanEventKind.emi,
      date: day(-1),
      principal: 10000,
      accountId: offLedger ? null : cash,
      transactionId: linked,
      offLedger: offLedger,
    );
    await db.customInsert(
      'INSERT INTO loan_events(loan_id,kind,installment,payload,account_id,transaction_id) VALUES(?,?,?,?,?,?)',
      variables: [
        Variable(loanId),
        const Variable('emi'),
        const Variable(1),
        Variable(jsonEncode(event.toJson())),
        Variable(offLedger ? null : cash),
        Variable(linked),
      ],
    );
  }

  test(
    'future records reverse exactly including beyond horizon; replay only once',
    () async {
      final bank = await account('Bank', 300000);
      final card = await account(
        'Credit',
        900000,
        type: AccountType.creditCard,
      );
      final broker = await account('Broker', 1000000, broker: true);
      final archived = await account('Archived', 200000);
      await entry(10000, -2);
      await entry(20000, 5);
      await entry(50000, 12, income: true, category: salary);
      await entry(100000, 100);
      await tx.addTransfer(
        amountMinor: 100000,
        fromAccountId: cash,
        toAccountId: bank,
        date: day(4),
      );
      await tx.addTransfer(
        amountMinor: 30000,
        fromAccountId: cash,
        toAccountId: archived,
        date: day(7),
      );
      await tx.addTransfer(
        amountMinor: 25000,
        fromAccountId: archived,
        toAccountId: bank,
        date: day(9),
      );
      await tx.addTransfer(
        amountMinor: 15000,
        fromAccountId: cash,
        toAccountId: broker,
        date: day(10),
      );
      await tx.addTransfer(
        amountMinor: 10000,
        fromAccountId: cash,
        toAccountId: card,
        date: day(11),
      );
      await db.customUpdate(
        'UPDATE accounts SET archived_at=? WHERE id=?',
        variables: [Variable(today.millisecondsSinceEpoch), Variable(archived)],
      );
      final result = await repo.load(scope, 30, now: today);
      expect(result.accountCount, 2);
      expect(result.opening, 790000);
      expect(result.knownIn, 75000);
      expect(result.knownOut, 75000);
      expect(result.points.last.known, 790000);
      expect(result.movements.where((m) => m.date == day(4)), isEmpty);
      expect(
        result.movements.where((m) => m.date == day(7)).single.amount,
        -30000,
      );
      expect(
        result.movements.where((m) => m.date == day(9)).single.amount,
        25000,
      );
      expect(result.movements.where((m) => m.date == day(100)), isEmpty);
      expect(result.lowest(false).known, 740000);
      expect(result.lowest(false).date, day(7));
    },
  );

  test('cross-currency transfer uses actual destination amount; missing FX fails closed', () async {
    final usd = await account('USD', 10000, currency: 'USD');
    await tx.addTransfer(
      amountMinor: 100000,
      fromAccountId: cash,
      toAccountId: usd,
      toAmountMinor: 950,
      date: day(5),
    );
    final native = await repo.load(scope, 30, now: today);
    expect(native.opening, 500000);
    expect(native.points.last.known, 400000);
    final dollars = await repo.load(
      const SingleCurrency('USD', 2),
      30,
      now: today,
    );
    expect(dollars.opening, 10000);
    expect(dollars.points.last.known, 10950);
    final missing = await repo.load(
      const CombinedCurrency('INR', 2),
      30,
      now: today,
    );
    expect(missing.available, isFalse);
    expect(missing.missingCurrencies, {'USD'});
    final combined = await repo.load(
      const CombinedCurrency('INR', 2, rates: {'USD': .01}),
      30,
      now: today,
    );
    expect(combined.opening, 1500000);
    expect(combined.points.last.known, 1495000);
    expect(combined.movements.single.amount, -5000);
  });

  test('paid future recurring advances and actual transaction counted once; explicit incoming only', () async {
    final id = await bill('Subscription', 12000, 3);
    final configured = (await recurring.load()).single;
    await recurring.markPaid(configured, date: day(3));
    await bill(
      'Confirmed salary',
      100000,
      10,
      incoming: true,
      category: salary,
    );
    final paused = await bill('Paused', 90000, 8);
    await db.customUpdate(
      'UPDATE recurring_payments SET paused=1 WHERE id=?',
      variables: [Variable(paused)],
    );
    await entry(50000, -3, income: true, category: salary, title: 'Old salary');
    final r = await repo.load(scope, 30, now: today);
    expect(r.opening, 550000);
    expect(
      r.movements.where((m) => m.title == 'Subscription').single.kind,
      CashFlowKind.recorded,
    );
    expect(
      r.movements.where((m) => m.title == 'Subscription').single.amount,
      -12000,
    );
    expect(
      r.movements.where((m) => m.amount > 0).single.title,
      'Confirmed salary',
    );
    expect(r.points.last.known, 638000);
    expect(
      r.movements.where(
        (m) => m.sourceId == id && m.kind == CashFlowKind.recurring,
      ),
      isEmpty,
    );
  });

  test(
    'exact unlinked due match once; amount-only match is not silently deduped',
    () async {
      await bill('Electricity', 19000, 5);
      await entry(19000, 5, title: 'Electricity');
      await bill('Water', 19000, 8);
      await entry(19000, 8, title: 'Other');
      final r = await repo.load(scope, 30, now: today);
      expect(r.exactMatches, 1);
      expect(r.movements.where((m) => m.title == 'Electricity').length, 1);
      expect(r.movements.where((m) => m.title == 'Water').length, 1);
      expect(r.movements.where((m) => m.title == 'Other').length, 1);
      expect(r.knownOut, 57000);
    },
  );

  test(
    'loan schedule, linked EMI recurring duplicate, off-ledger excluded',
    () async {
      final l = await loan('Lender', -1);
      final txn = await entry(
        10000,
        -1,
        category: loanCategory,
        title: 'Lender Personal loan',
      );
      await loanEvent(l, txn);
      final duplicate = await bill(
        'Duplicate EMI',
        10000,
        10,
        category: loanCategory,
      );
      await db.customInsert(
        'INSERT INTO recurring_payment_history(transaction_id,recurring_payment_id) VALUES(?,?)',
        variables: [Variable(txn), Variable(duplicate)],
      );
      final middle = await loan('Family loan', -1);
      await loanEvent(middle, null, offLedger: true);
      final untracked = await loan('Tracked', 5, tracked: true);
      final r = await repo.load(scope, 60, now: today);
      expect(r.skippedLoans, 1);
      expect(r.linkedDuplicates, 1);
      expect(r.movements.where((m) => m.title.contains('Family')), isEmpty);
      expect(r.movements.where((m) => m.title == 'Duplicate EMI'), isEmpty);
      expect(
        r.movements
            .where((m) => m.kind == CashFlowKind.loan && m.sourceId == l)
            .length,
        1,
      );
      expect(
        r.movements
            .where(
              (m) => m.kind == CashFlowKind.loan && m.sourceId == untracked,
            )
            .length,
        2,
      );
      expect(r.knownOut, 30000);
    },
  );

  test(
    'exact loan due match and real cash adjustment counted, no ledger mutation',
    () async {
      final id = await loan('Lender', 5);
      await entry(
        10000,
        5,
        category: loanCategory,
        title: 'Lender Personal loan',
      );
      final adjustment = await db.customInsert(
        "INSERT INTO categories(name,type,sort_order) VALUES('Balance adjustment','debt_loan',1000)",
      );
      await entry(20000, 7, category: adjustment, title: 'Adjustment');
      final countBefore = (await tx.load()).length;
      final balanceBefore = (await AccountRepository(
        db,
      ).load()).single.balanceMinor;
      final r = await repo.load(scope, 30, now: today);
      expect(r.exactMatches, 1);
      expect(
        r.movements.where(
          (m) => m.kind == CashFlowKind.loan && m.sourceId == id,
        ),
        isEmpty,
      );
      expect(r.knownOut, 30000);
      expect(r.points.last.known, 470000);
      expect((await tx.load()).length, countBefore);
      expect(
        (await AccountRepository(db).load()).single.balanceMinor,
        balanceBefore,
      );
    },
  );

  test('robust observed weekly estimate excludes fixed linked bills and adjustment/transfer, no guessed income', () async {
    for (var w = 0; w < 6; w++) {
      for (final d in [0, 2, 5])
        await entry(w == 0 ? 100000 : 1000, -42 + w * 7 + d, title: 'Variable');
      await entry(80000, -42 + w * 7 + 1, category: loanCategory, title: 'EMI');
      await entry(
        40000,
        -42 + w * 7 + 2,
        income: true,
        category: salary,
        title: 'Salary',
      );
    }
    await bill('Internet', 8000, 3);
    await entry(
      8000,
      -1,
      title: 'Internet',
    ); // exact configured name/account/amount
    final r = await repo.load(scope, 30, now: today);
    expect(r.historyWeeks, 6);
    expect(r.estimatedWeekly, 3000);
    expect(r.estimatedOut, 12857);
    expect(r.knownIn, 0);
    expect(r.knownOut, 8000);
    expect(r.points.last.estimated, r.points.last.known - 12857);
    expect(r.points[1].estimated, r.points[1].known);
    expect(r.lowest(true).estimated, lessThanOrEqualTo(r.lowest(false).known));
  });

  test(
    'insufficient history is known-only; due today, overdue, and 90 day cutoff',
    () async {
      await bill('Overdue', 1800, -8);
      await bill('Beyond 30', 9000, 45);
      await bill(
        'Overdue incoming',
        5000,
        -8,
        incoming: true,
        category: salary,
      );
      final r = await repo.load(scope, 30, now: today);
      expect(r.estimatedWeekly, isNull);
      expect(r.points.length, 32);
      expect(r.movements.where((m) => m.overdue).single.date, today);
      expect(r.knownOut, 3600);
      expect(r.overdueIncomingSkipped, 1);
      expect(r.knownIn, 5000);
      final later = await repo.load(scope, 90, now: today);
      expect(later.points.last.date, day(90));
      expect(later.movements.any((m) => m.title == 'Beyond 30'), isTrue);
    },
  );

  testWidgets('More entry opens locked forecast', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: Scaffold(
          body: MoreScreen(
            store: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Cash-flow forecast'));
    await tester.tap(find.text('Cash-flow forecast'));
    await tester.pumpAndSettle();
    expect(find.text('Explore Pro'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'forecast real screen, 30/60/90 switch, optional estimates, narrow/wide visual',
    (tester) async {
      await tester.runAsync(() async {
        for (var w = 0; w < 6; w++)
          for (final d in [0, 2, 5]) await entry(1500, -42 + w * 7 + d);
        await bill('Home internet', 15000, 5);
        await bill('Salary', 150000, 8, incoming: true, category: salary);
        await entry(18000, 15, title: 'Future purchase');
      });
      ProController.instance.subscribed = true;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      if (const bool.fromEnvironment('FORECAST_PREVIEW'))
        await tester.runAsync(loadPreviewFonts);
      Future<void> wait() async {
        for (
          var i = 0;
          i < 25 && find.text('Projected cash').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 80));
        }
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text('Projected cash'), findsOneWidget);
      }

      Future<void> open(Size size, Brightness brightness, double scale) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: CashFlowForecastScreen(
                accounts: accounts,
                categories: categories,
                transactions: transactions,
                initialScope: scope,
                now: today,
              ),
            ),
          ),
        );
        await wait();
      }

      Future<void> capture(String name) async {
        if (!const bool.fromEnvironment('FORECAST_PREVIEW')) return;
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final img = await b.toImage(pixelRatio: 1.5);
          final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
          await Directory('build/forecast_preview').create(recursive: true);
          await File('build/forecast_preview/$name.png').writeAsBytes(bytes);
          img.dispose();
        });
      }

      await open(const Size(320, 740), Brightness.dark, 1.3);
      expect(find.text('Projected cash'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await open(const Size(393, 852), Brightness.dark, 1);
      await tester.pumpAndSettle();
      await capture('phone-dark');
      await tester.tap(find.text('60 days'));
      await tester.pump();
      await wait();
      await tester.tap(find.text('90 days'));
      await tester.pump();
      await wait();
      await tester.ensureVisible(find.byType(AppToggle));
      await tester.pump();
      expect(tester.widget<LineChart>(find.byType(LineChart)).series.length, 2);
      await tester.tap(find.byType(AppToggle));
      await tester.pump();
      expect(tester.widget<LineChart>(find.byType(LineChart)).series.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await open(const Size(1440, 900), Brightness.light, 1);
      await tester.pumpAndSettle();
      await capture('wide-light');
      expect(tester.takeException(), isNull);
    },
  );
}
