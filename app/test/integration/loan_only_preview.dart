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
import 'package:simple_money/data/repositories/home_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/app_toggle.dart';
import 'package:simple_money/ui/components/accent_glow.dart';
import 'package:simple_money/ui/home/top_categories_screen.dart';
import 'package:simple_money/ui/more/loans/loan_action_sheet.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('loan-only EMI and Top expenses on an isolated ledger', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    final repo = LoanRepository(db);
    final loans = LoanStore(
      repo,
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    final cash = await AccountRepository(db).save(
      name: 'Demo bank',
      currency: 'INR',
      digits: 2,
      openingBalance: 10000000,
    );
    final now = DateTime.now();
    LoanTerms terms(String name, String asset, int principal) => LoanTerms(
      lender: name,
      asset: asset,
      kind: LoanKind.personal,
      icon: 'bank',
      principal: principal,
      openingBalance: principal,
      rate: 0,
      months: 12,
      emi: loanEmi(principal, 0, 12),
      paidBefore: 0,
      firstDue: DateTime(now.year, now.month - 4, 1),
      day: 1,
      currency: 'INR',
      digits: 2,
    );
    final id = await repo.add(terms('Demo Bank', 'Phone', 2400000), cash);
    final second = await repo.add(
      terms('Demo Finance', 'Laptop', 6000000),
      cash,
    );
    await Future.wait([
      accounts.load(),
      categories.load(),
      transactions.load(),
    ]);
    await loans.load();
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
          home: Builder(
            builder: (context) => Scaffold(
              body: AccentGlowScope(
                child: SafeArea(
                  child: Column(
                    children: [
                      TextButton(
                        onPressed: () => showLoanAction(
                          context,
                          loans,
                          loans.byId(id)!,
                          LoanEventKind.emi,
                        ),
                        child: const Text('Open EMI'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TopCategoriesScreen(
                              accountStore: accounts,
                              categoryStore: categories,
                              transactionStore: transactions,
                              initialMonth: now,
                              initialScope: const SingleCurrency('INR', 2),
                              loanStore: loans,
                            ),
                          ),
                        ),
                        child: const Text('Top expenses'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open EMI'));
    await tester.pumpAndSettle();
    final toggle = find.byType(AppToggle).first;
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<AppToggle>(toggle).value, true);
    await shot('emi_personal');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Paid from'), findsNothing);
    expect(find.textContaining('Recorded only in this loan'), findsOneWidget);
    await shot('emi_loan_only');
    await tester.tap(find.text('Save payment'));
    await tester.pumpAndSettle();
    expect(loans.byId(id)!.events.single.offLedger, true);
    expect(transactions.transactions, isEmpty);
    expect(accounts.byId(cash)!.balanceMinor, 10000000);
    await tester.pump(const Duration(seconds: 2));
    await loans.save(
      () => repo.record(
        loans.byId(id)!,
        kind: LoanEventKind.emi,
        date: now,
        accountId: cash,
      ),
    );
    await loans.save(
      () => repo.record(
        loans.byId(second)!,
        kind: LoanEventKind.emi,
        date: now,
        accountId: cash,
      ),
    );
    final breakdown = await HomeRepository(db)
        .loanPayments(now, const SingleCurrency('INR', 2));
    expect(breakdown.length, 2);
    expect(breakdown.fold(0, (sum, row) => sum + row.amount), 700000);
    await tester.tap(find.text('Top expenses'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Loans & EMIs'));
    await tester.pumpAndSettle();
    expect(find.text('Already included in total spent'), findsOneWidget);
    await shot('top_expenses_loans');
    expect(tester.takeException(), isNull);
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    loans.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
}
