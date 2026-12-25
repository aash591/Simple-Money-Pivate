import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/home/cards/loan_payoff_card.dart';
import 'package:simple_money/ui/more/loans/loan_detail_screen.dart';
import 'package:simple_money/ui/more/loans/loan_payment_details.dart';
import 'package:simple_money/ui/more/loans/loan_payoff_chart.dart';
import 'package:simple_money/ui/more/loans/loan_widgets.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

Loan exampleLoan({
  required int id,
  required String lender,
  required int principal,
  required int balance,
  required double rate,
  required int emi,
  int charges = 0,
  String currency = 'INR',
  LoanRepaymentMode mode = LoanRepaymentMode.emi,
}) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month - 2, 1);
  return Loan(
    id: id,
    accountId: null,
    terms: LoanTerms(
      lender: lender,
      kind: LoanKind.personal,
      icon: 'bank',
      principal: principal,
      openingBalance: balance,
      rate: rate,
      months: 24,
      emi: emi,
      paidBefore: 0,
      firstDue: DateTime(now.year, now.month + 1, 5),
      day: 5,
      currency: currency,
      digits: 2,
      startDate: start,
      snapshotDate: start,
      openingInterest: 0,
      maturityDate: DateTime(start.year + 2, start.month, 5),
      chargesMinor: charges,
      mode: mode,
    ),
  );
}

void main() {
  late AppDatabase db;
  late AccountStore accounts;
  late CategoryStore categories;
  late TransactionStore transactions;
  late LoanStore loans;
  final interest = exampleLoan(
    id: 1,
    lender: 'Demo interest loan',
    principal: 10000000,
    balance: 8000000,
    rate: 12,
    emi: 500000,
  );
  final zero = exampleLoan(
    id: 2,
    lender: 'Demo zero-interest loan',
    principal: 2500000,
    balance: 2500000,
    rate: 0,
    emi: 250000,
    charges: 56900,
  );
  final flexible = exampleLoan(
    id: 3,
    lender: 'Demo flexible loan',
    principal: 1000000,
    balance: 1000000,
    rate: 0,
    emi: 0,
    mode: LoanRepaymentMode.flexible,
  );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory(), false);
    accounts = AccountStore(AccountRepository(db));
    categories = CategoryStore(CategoryRepository(db));
    transactions = TransactionStore(TransactionRepository(db), accounts);
    loans = LoanStore(
      LoanRepository(db),
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    loans.loans = [interest, zero, flexible];
    loans.loading = false;
  });
  tearDown(() async {
    loans.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });

  testWidgets(
    'Loan-only history opens a compact real payment receipt, hiding duplicate zero unpaid interest',
    (tester) async {
      final event = LoanEvent(
        id: 10,
        kind: LoanEventKind.emi,
        date: DateTime(2026, 10, 2),
        principal: 215000,
        principalBefore: zero.terms.openingBalance,
        interestBefore: 0,
        interestAfter: 0,
        offLedger: true,
      );
      final recorded = Loan(
        id: zero.id,
        terms: zero.terms,
        accountId: null,
        events: [event],
      );
      loans.loans = [recorded];
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark),
          home: LoanDetailScreen(store: loans, id: recorded.id),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('EMI paid'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('EMI paid'));
      await tester.tap(find.text('EMI paid'));
      await tester.pumpAndSettle();
      final card = find.byType(LoanPaymentDetailsCard);
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Mark paid')),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.text('Loan history only')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text('No account or spending entry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Paid on 2 Oct 2026')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Unpaid interest')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text(
            loanMoney(zero.terms, event.principalBefore! - event.principal),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Principal balance')),
        findsOneWidget,
      );
      expect(tester.getSize(card).height, lessThan(390));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Payment receipt preserves fees, nonzero and unknown interest at narrow enlarged layout',
    (tester) async {
      tester.view
        ..physicalSize = const Size(320, 740)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final event = LoanEvent(
        id: 8,
        kind: LoanEventKind.emi,
        date: DateTime(2026, 10, 2),
        principal: 100000,
        interest: 40000,
        fee: 15000,
        principalBefore: 8000000,
        interestBefore: 50000,
        interestAfter: 30000,
        accountName: 'Demo bank',
      );
      Future<void> pump(LoanPaymentDetailsCard card) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Padding(padding: const EdgeInsets.all(16), child: card),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pump(
        LoanPaymentDetailsCard(
          loan: interest,
          date: event.date,
          event: event,
          principal: event.principal,
          interest: event.interest,
          fee: event.fee,
          balanceAfter: 7900000,
          account: event.accountName,
        ),
      );
      expect(
        find.text(loanMoney(interest.terms, event.amount)),
        findsOneWidget,
      );
      expect(find.text('Fees'), findsOneWidget);
      expect(find.text('Paid from Demo bank'), findsOneWidget);
      expect(find.text('Unpaid interest'), findsOneWidget);
      expect(find.text(loanMoney(interest.terms, 50000)), findsOneWidget);
      expect(find.text(loanMoney(interest.terms, 30000)), findsOneWidget);
      expect(
        find.textContaining('confirmed against the lender'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      final unknown = LoanEvent(
        id: 9,
        kind: LoanEventKind.emi,
        date: event.date,
        principal: 100000,
        principalBefore: 8000000,
        offLedger: true,
      );
      await pump(
        LoanPaymentDetailsCard(
          loan: interest,
          event: unknown,
          principal: unknown.principal,
          interest: 0,
          fee: 0,
          balanceAfter: 7900000,
        ),
      );
      expect(find.text('Unpaid interest'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      await pump(
        LoanPaymentDetailsCard(
          loan: interest,
          principal: 100000,
          interest: 40000,
          fee: 0,
          balanceAfter: 7900000,
          estimated: true,
          date: event.date,
        ),
      );
      expect(find.text('Estimated payment'), findsOneWidget);
      expect(find.text('Due 2 Oct 2026'), findsOneWidget);
      expect(find.text('Loan history only'), findsNothing);
      expect(find.text('Unpaid interest'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('remaining scheduled payments include the full scheduled interest; milestones sort', () {
    final payoff = LoanPayoff([interest, zero, flexible]);
    expect(payoff.loans, hasLength(2));
    expect(
      payoff.scheduledTotal,
      interest.schedule.fold(0, (n, row) => n + row.amount) +
          zero.schedule.fold(0, (n, row) => n + row.amount),
    );
    expect(payoff.completions.first.id, zero.id);
    expect(payoff.debtFree, interest.schedule.last.due);
    expect(interest.unpaidInterestAt(DateTime.now()), greaterThan(0));
  });

  testWidgets(
    'zero-interest detail avoids repeated balance and interest rows',
    (tester) async {
      tester.view
        ..physicalSize = const Size(430, 1900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: LoanDetailScreen(store: loans, id: zero.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Borrowed'), findsOneWidget);
      expect(find.text('Estimated payoff'), findsOneWidget);
      expect(find.text('Scheduled total'), findsNothing);
      expect(find.text('Accrued interest (est.)'), findsNothing);
      expect(find.text('Opening balance'), findsNothing);
      expect(find.text('Future interest (est.)'), findsNothing);
      expect(find.text('Fees and charges only'), findsOneWidget);
      expect(find.text('Total loan cost'), findsOneWidget);
      expect(find.text('Total repayable'), findsOneWidget);
      expect(
        find.text(loanMoney(zero.terms, zero.terms.principal + zero.totalCost)),
        findsOneWidget,
      );
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'interest detail retains accrued and scheduled cost with no duplicated payoff chart',
    (tester) async {
      tester.view
        ..physicalSize = const Size(430, 1900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: LoanDetailScreen(store: loans, id: interest.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Borrowed'), findsOneWidget);
      expect(find.text('Accrued interest (est.)'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Loan terms')).dy,
        lessThan(tester.getTopLeft(find.text('Interest & fees')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Interest & fees')).dy,
        lessThan(tester.getTopLeft(find.text('Outstanding today')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Known repayable')).dy,
        lessThan(tester.getTopLeft(find.text('Interest & fees')).dy),
      );
      expect(find.text('Total outstanding (est.)'), findsOneWidget);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Scheduled total'), findsOneWidget);
      expect(find.text('Known loan cost (est.)'), findsOneWidget);
      expect(find.text('Known repayable'), findsOneWidget);
      expect(find.text('Est. \u00b7 Based on recorded data'), findsOneWidget);
      expect(
        find.text(
          loanMoney(
            interest.terms,
            interest.terms.principal + interest.totalCost,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          loanMoney(
            interest.terms,
            interest.schedule.fold(0, (n, r) => n + r.amount),
          ),
        ),
        findsWidgets,
      );
      expect(find.text('Estimated payoff'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Home separates total principal from projected completions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LoanPayoffCard(
              store: loans,
              currency: const SingleCurrency('INR', 2),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Monthly payments'), findsOneWidget);
    expect(find.text('\u20b97,500'), findsOneWidget);
    expect(find.text('Principal left'), findsOneWidget);
    expect(find.text('\u20b91,15,000'), findsOneWidget);
    expect(find.text('Projected loans finish by'), findsOneWidget);
    expect(find.text('Estimated debt-free by'), findsNothing);
    expect(
      find.text('1 loan has no projected repayment schedule.'),
      findsOneWidget,
    );
    expect(find.text(zero.title), findsOneWidget);
    expect(find.text(interest.title), findsOneWidget);
    expect(find.text(flexible.title), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('missing conversion cannot imply debt-free date for every loan', (
    tester,
  ) async {
    loans.loans = [
      zero,
      exampleLoan(
        id: 4,
        lender: 'Demo foreign',
        principal: 100000,
        balance: 100000,
        rate: 0,
        emi: 10000,
        currency: 'USD',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LoanPayoffCard(
              store: loans,
              currency: const CombinedCurrency('INR', 2),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Projected loans finish by'), findsOneWidget);
    expect(find.textContaining('Excludes USD'), findsOneWidget);
    expect(find.text('Estimated debt-free by'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Home payoff names stay on one line and each row returns to the same scroll position',
    (tester) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      final long = exampleLoan(
        id: 5,
        lender: 'A very long demo lender name with additional words',
        principal: 2400000,
        balance: 2400000,
        rate: 0,
        emi: 200000,
      );
      loans.loans = [interest, zero, long];
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  const SizedBox(height: 700),
                  LoanPayoffCard(
                    store: loans,
                    currency: const SingleCurrency('INR', 2),
                  ),
                  const SizedBox(height: 500),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(675);
      await tester.pumpAndSettle();
      final savedOffset = controller.offset;
      for (final loan in [zero, long, interest]) {
        final title = tester.widget<Text>(find.text(loan.title));
        expect(title.maxLines, 1);
        expect(title.overflow, TextOverflow.ellipsis);
        final row = find.byKey(ValueKey('loan-payoff-${loan.id}'));
        expect(row, findsOneWidget);
        // Tap the date/amount side, not just the title.
        final bounds = tester.getRect(row);
        await tester.tapAt(Offset(bounds.right - 8, bounds.center.dy));
        await tester.pumpAndSettle();
        expect(
          tester.widget<LoanDetailScreen>(find.byType(LoanDetailScreen)).id,
          loan.id,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(controller.offset, savedOffset);
        expect(find.byType(LoanDetailScreen), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets('Single projected loan uses the same tappable completion row', (
    tester,
  ) async {
    loans.loans = [zero];
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LoanPayoffCard(
              store: loans,
              currency: const SingleCurrency('INR', 2),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('loan-payoff-${zero.id}')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LoanDetailScreen>(find.byType(LoanDetailScreen)).id,
      zero.id,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('loan-payoff-${zero.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Total repayable is not invented for an unprojected interest-bearing loan',
    (tester) async {
      final unprojected = exampleLoan(
        id: 6,
        lender: 'Flexible interest loan',
        principal: 1200000,
        balance: 1200000,
        rate: 12,
        emi: 0,
        mode: LoanRepaymentMode.flexible,
      );
      loans.loans = [unprojected];
      tester.view
        ..physicalSize = const Size(360, 1800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: LoanDetailScreen(store: loans, id: unprojected.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Total repayable'), findsOneWidget);
      expect(
        find.text('Interest and fees cannot be fully estimated'),
        findsOneWidget,
      );
      expect(find.text('Not projected'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Repayable label fits one line on a 320dp phone using the app font',
    (tester) async {
      await tester.runAsync(() async {
        await (FontLoader(
          'Manrope',
        )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
      });
      tester.view
        ..physicalSize = const Size(320, 2200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: LoanDetailScreen(store: loans, id: interest.id),
        ),
      );
      await tester.pumpAndSettle();
      final label = find.text('Known repayable');
      expect(label, findsOneWidget);
      expect(
        tester.getSize(label).height,
        closeTo(tester.getSize(find.text('Start date')).height, 0.1),
      );
      expect(find.text('Est. \u00b7 Based on recorded data'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
