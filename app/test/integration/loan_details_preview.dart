import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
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
import 'package:simple_money/ui/components/accent_glow.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/home/cards/loan_payoff_card.dart';
import 'package:simple_money/ui/more/loans/loan_detail_screen.dart';
import 'package:simple_money/ui/more/loans/loans_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('actual Home payoff and two loan detail routes render clearly', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    await accounts.load();
    await categories.load();
    await accounts.save(
      name: 'Demo bank',
      currency: 'INR',
      digits: 2,
      openingBalance: 1000000,
    );
    final loans = LoanStore(
      LoanRepository(db),
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 5, 2);
    Loan sample(
      int id,
      String name,
      int principal,
      int balance,
      double rate,
      int emi,
      int charges,
    ) => Loan(
      id: id,
      accountId: accounts.accounts.first.id,
      terms: LoanTerms(
        lender: name,
        kind: LoanKind.personal,
        icon: 'bank',
        principal: principal,
        openingBalance: balance,
        rate: rate,
        months: 48,
        emi: emi,
        paidBefore: 0,
        firstDue: DateTime(now.year, now.month + 1, 5),
        day: 5,
        currency: 'INR',
        digits: 2,
        startDate: start,
        snapshotDate: DateTime(now.year, now.month, 1),
        openingInterest: 0,
        maturityDate: DateTime(start.year + 4, start.month, 5),
        chargesMinor: charges,
      ),
    );
    final first = sample(
      1,
      'Demo personal loan',
      19500000,
      13100000,
      18.99,
      584800,
      0,
    );
    final second = sample(
      2,
      'Demo interest-free loan',
      2580000,
      1075000,
      0,
      215000,
      56900,
    );
    loans.loans = [first, second];
    loans.loading = false;
    final boundary = GlobalKey();
    final report = <String, Object>{};
    Future<void> shot(String name) async {
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[name] = base64Encode(data.buffer.asUint8List());
      image.dispose();
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: Scaffold(
            body: AccentGlowScope(
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    const Text('Home', style: TextStyle(fontSize: 24)),
                    LoanPayoffCard(
                      store: loans,
                      currency: const SingleCurrency('INR', 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Estimated debt-free by'), findsOneWidget);
    await shot('home_payoff');
    final action = find.descendant(
      of: find.byType(SectionTitle),
      matching: find.byIcon(Icons.chevron_right_rounded),
    );
    Future<void> viewLoan(Loan loan, String key) async {
      await tester.tap(find.byKey(ValueKey('loan-payoff-${loan.id}')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<LoanDetailScreen>(find.byType(LoanDetailScreen)).id,
        loan.id,
      );
      await shot('${key}_top');
      await tester.timedDrag(
        find.byType(NestedScrollView),
        const Offset(0, -520),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      await shot('${key}_details');
      await tester.timedDrag(
        find.byType(NestedScrollView),
        const Offset(0, -420),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      await shot('${key}_terms');
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(LoanDetailScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(LoanPayoffCard), findsOneWidget);
      expect(find.byKey(ValueKey('loan-payoff-${loan.id}')), findsOneWidget);
    }

    await viewLoan(first, 'interest');
    await viewLoan(second, 'zero');
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(LoansScreen), findsOneWidget);
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    loans.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
}
