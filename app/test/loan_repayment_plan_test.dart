import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/domain/loan_repayment_plan.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/ui/more/loans/loan_detail_screen.dart';
import 'package:simple_money/ui/more/loans/loan_repayment_planner_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'preview_fonts.dart';

final today = DateTime(2026, 1, 15);
Loan fixture({
  double rate = 12,
  int? accrued = 0,
  bool known = true,
  bool tracked = true,
  LoanInterestBasis basis = LoanInterestBasis.remaining,
  LoanRepaymentMode mode = LoanRepaymentMode.emi,
  List<LoanEvent> events = const [],
  DateTime? now,
}) {
  final day = now ?? today;
  final start = DateTime(day.year, day.month - 1, 15);
  return Loan(
    id: 1,
    accountId: null,
    events: events,
    terms: LoanTerms(
      lender: 'Demo bank',
      kind: LoanKind.personal,
      icon: 'bank',
      principal: 1200000,
      openingBalance: 1200000,
      rate: rate,
      rateKnown: known,
      openingInterest: accrued,
      interestBasis: basis,
      mode: mode,
      months: 12,
      emi: 110000,
      paidBefore: 0,
      firstDue: DateTime(day.year, day.month + 1, 15),
      day: 15,
      currency: 'INR',
      digits: 2,
      startDate: tracked ? start : null,
      snapshotDate: tracked ? start : null,
    ),
  );
}

void main() {
  test('zero extra reproduces repayment schedule and exact totals', () {
    final loan = fixture();
    final plan = LoanRepaymentPlan.calculate(loan, today);
    expect(plan.interestSaved, 0);
    expect(plan.paymentsSaved, 0);
    expect(plan.scenario.last.due, loan.projectedSchedule(today).last.due);
    expect(plan.scenario.last.balance, 0);
    expect(
      LoanRepaymentPlan.total(plan.baseline) -
          LoanRepaymentPlan.interest(plan.baseline),
      loan.outstanding,
    );
  });

  test(
    'positive monthly and dated extra save time and interest without mutation',
    () {
      final loan = fixture();
      final terms = loan.terms.toJson();
      final plan = LoanRepaymentPlan.calculate(
        loan,
        today,
        oneTime: 250000,
        prepaymentDate: DateTime(2026, 2, 1),
        monthlyExtra: 25000,
      );
      expect(plan.interestSaved, greaterThan(0));
      expect(plan.paymentsSaved, greaterThan(0));
      expect(plan.appliedPrepayment, 250000);
      expect(plan.scenario.first.due, DateTime(2026, 2, 1));
      expect(plan.scenario.last.balance, 0);
      expect(plan.scenario.last.amount, lessThanOrEqualTo(loan.emi + 25000));
      expect(
        LoanRepaymentPlan.total(plan.scenario),
        loan.outstanding + LoanRepaymentPlan.interest(plan.scenario),
      );
      expect(loan.events, isEmpty);
      expect(loan.terms.toJson(), terms);
    },
  );

  test('full principal prepayment preserves accrued interest, exact interest-free payoff', () {
    final loan = fixture(accrued: 5000);
    final plan = LoanRepaymentPlan.calculate(
      loan,
      today,
      oneTime: loan.outstanding,
    );
    expect(plan.scenario.last.principal, 0);
    expect(plan.scenario.last.interest, loan.unpaidInterestAt(today));
    expect(LoanRepaymentPlan.payments(plan.scenario), 1);
    final zero = fixture(rate: 0);
    final full = LoanRepaymentPlan.calculate(
      zero,
      today,
      oneTime: zero.outstanding,
    );
    expect(full.scenario.length, 1);
    expect(full.scenario.last.due, today);
    expect(full.scenario.single.amount, zero.outstanding);
    expect(full.interestSaved, 0);
    expect(LoanRepaymentPlan.payments(full.scenario), 0);
  });

  test('late planned extra is capped or not needed; date validation', () {
    final loan = fixture(rate: 0);
    final plan = LoanRepaymentPlan.calculate(
      loan,
      today,
      oneTime: loan.outstanding,
      prepaymentDate: DateTime(2026, 4, 15),
      monthlyExtra: 10000,
    );
    expect(plan.appliedPrepayment, lessThan(loan.outstanding));
    expect(plan.scenario.last.balance, 0);
    expect(LoanRepaymentPlan.total(plan.scenario), loan.outstanding);
    final early = LoanRepaymentPlan.calculate(
      loan,
      today,
      oneTime: 100000,
      monthlyExtra: loan.outstanding,
      prepaymentDate: DateTime(2026, 6, 15),
    );
    expect(early.appliedPrepayment, 0);
    expect(
      () => LoanRepaymentPlan.calculate(
        loan,
        today,
        oneTime: 1,
        prepaymentDate: DateTime(2026, 1, 1),
      ),
      throwsArgumentError,
    );
    expect(
      () => LoanRepaymentPlan.calculate(loan, today, monthlyExtra: -1),
      throwsArgumentError,
    );
  });

  test('current rate, EMI, due day and recorded-only principal use revised settings', () {
    final loan = fixture(
      events: [
        LoanEvent(
          id: 2,
          kind: LoanEventKind.emi,
          date: DateTime(2026, 1, 1),
          principal: 100000,
          interest: 3000,
          offLedger: true,
        ),
        LoanEvent(
          id: 3,
          kind: LoanEventKind.rateChange,
          date: DateTime(2026, 1, 10),
          rateAfter: 8,
          emiAfter: 150000,
          nextDueAfter: DateTime(2026, 2, 28),
          remainingMonthsAfter: 8,
          repaymentRevision: true,
        ),
      ],
    );
    final old = loan.events.map((e) => e.toJson()).toList();
    final plan = LoanRepaymentPlan.calculate(loan, today, monthlyExtra: 10000);
    expect(plan.baseline.first.amount, 150000);
    expect(plan.scenario.first.due, DateTime(2026, 2, 28));
    expect(plan.scenario.first.amount, 160000);
    expect(
      LoanRepaymentPlan.total(plan.scenario) -
          LoanRepaymentPlan.interest(plan.scenario),
      1100000,
    );
    expect(loan.events.map((e) => e.toJson()), old);
    expect(loan.interestPaid, 3000);
  });

  test('unsupported terms and future history fail closed', () {
    for (final loan in [
      fixture(tracked: false),
      fixture(accrued: null),
      fixture(known: false),
      fixture(basis: LoanInterestBasis.original),
      fixture(mode: LoanRepaymentMode.flexible),
      fixture(
        events: [
          LoanEvent(
            id: 5,
            kind: LoanEventKind.emi,
            date: DateTime(2026, 2, 1),
            principal: 1,
          ),
        ],
      ),
    ]) {
      expect(LoanRepaymentPlan.unavailable(loan, today), isNotNull);
      expect(
        () => LoanRepaymentPlan.calculate(loan, today, monthlyExtra: 100),
        throwsStateError,
      );
    }
  });

  testWidgets(
    'Loan details entry, Pro gate, comparison and narrow/wide previews',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final transactions = TransactionStore(
        TransactionRepository(db),
        accounts,
      );
      final store = LoanStore(
        LoanRepository(db),
        accountStore: accounts,
        categoryStore: categories,
        transactionStore: transactions,
      );
      final loan = fixture(now: DateTime.now());
      store.loans = [loan];
      store.loading = false;
      ProController.enforceLimits = true;
      ProController.instance.subscribed = false;
      addTearDown(() async {
        ProController.instance.subscribed = false;
        store.dispose();
        transactions.dispose();
        categories.dispose();
        accounts.dispose();
        await db.close();
        tester.view.reset();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final key = GlobalKey();
      if (const bool.fromEnvironment('LOAN_PLAN_PREVIEW'))
        await tester.runAsync(loadPreviewFonts);
      Future<void> screen(Brightness brightness, Widget home) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(brightness),
              home: home,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> capture(String label) async {
        if (!const bool.fromEnvironment('LOAN_PLAN_PREVIEW')) return;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 1.5);
          final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
          await Directory('build/loan_plan_preview').create(recursive: true);
          await File('build/loan_plan_preview/$label.png').writeAsBytes(bytes);
          img.dispose();
        });
      }

      await screen(Brightness.dark, LoanDetailScreen(store: store, id: 1));
      await tester.scrollUntilVisible(
        find.text('Plan extra repayments'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Plan extra repayments'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan extra repayments'));
      await tester.pumpAndSettle();
      expect(find.text('Explore Pro'), findsOneWidget);
      expect(find.byKey(const ValueKey('monthly-extra')), findsNothing);
      ProController.instance.subscribed = true;
      // Trigger rebuild without changing the loan.
      await tester.pumpWidget(const SizedBox());
      await screen(
        Brightness.dark,
        LoanRepaymentPlannerScreen(store: store, id: 1),
      );
      final monthly = find.byKey(const ValueKey('monthly-extra'));
      await tester.scrollUntilVisible(
        monthly,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(monthly, '250');
      await tester.scrollUntilVisible(
        find.text('Compare plans'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Compare plans'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Estimated interest saved'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Estimated interest saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture('phone-dark');
      tester.view.physicalSize = const Size(1200, 900);
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      await tester.pumpAndSettle();
      await capture('wide-dark');
      expect(tester.takeException(), isNull);
      expect(store.loans.single.events, isEmpty);
      expect(store.loans.single.outstanding, loan.outstanding);
      // No repository writes or real ledger mutation.
      expect(await tester.runAsync(() => store.repository.load()), isEmpty);
      expect(await tester.runAsync(() => accounts.repository.load()), isEmpty);
    },
  );
}
