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
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/loans/loan_detail_screen.dart';
import 'package:simple_money/ui/more/loans/loan_payment_details.dart';
import 'package:simple_money/ui/more/loans/loan_widgets.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('recorded payment receipts through the real history route', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    final loans = LoanStore(
      LoanRepository(db),
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    await Future.wait([
      accounts.load(),
      categories.load(),
      transactions.load(),
    ]);
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 5, 1);
    final date = DateTime(now.year, now.month - 1, 2);
    Loan sample({required int id, required bool passThrough}) {
      final event = LoanEvent(
        id: id,
        kind: LoanEventKind.emi,
        date: date,
        principal: passThrough ? 215000 : 250000,
        interest: passThrough ? 0 : 85000,
        fee: passThrough ? 0 : 7500,
        principalBefore: passThrough ? 1750000 : 9500000,
        interestBefore: passThrough ? 0 : 95000,
        interestAfter: passThrough ? 0 : 20000,
        accountName: passThrough ? null : 'Demo bank',
        offLedger: passThrough,
      );
      return Loan(
        id: id,
        accountId: null,
        events: [event],
        terms: LoanTerms(
          lender: 'Demo Finance',
          asset: passThrough ? 'Phone' : 'Personal loan',
          icon: 'bank',
          assetIcon: passThrough ? 'phone' : 'bank',
          kind: LoanKind.personal,
          principal: passThrough ? 2500000 : 12000000,
          openingBalance: event.principalBefore!,
          rate: passThrough ? 0 : 12,
          months: 48,
          emi: passThrough ? 215000 : 335000,
          paidBefore: 0,
          firstDue: date,
          day: 2,
          currency: 'INR',
          digits: 2,
          startDate: start,
          snapshotDate: start,
          openingInterest: 0,
        ),
      );
    }

    await loans.load(); // Drain any transaction-store-triggered reload before the test fixture.
    final zero = sample(id: 1, passThrough: true);
    final paid = sample(id: 2, passThrough: false);
    loans.loans = [zero, paid];
    loans.loading = false;
    final report = <String, Object>{};
    for (final loan in [zero, paid]) {
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark, style: AppStyle.aurora),
            home: LoanDetailScreen(store: loans, id: loan.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.text('EMI paid');
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      final card = find.byType(LoanPaymentDetailsCard);
      final e = loan.events.single;
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.text(loanMoney(loan.terms, e.amount)),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(of: card, matching: find.text('Unpaid interest')),
        e.offLedger ? findsNothing : findsOneWidget,
      );
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[e.offLedger ? 'loan_only_receipt' : 'interest_fee_receipt'] =
          base64Encode(data.buffer.asUint8List());
      image.dispose();
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(card)).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    binding.reportData = report;
    loans.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
}
