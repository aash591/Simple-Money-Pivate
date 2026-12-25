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
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/state/loan_store.dart';
import 'package:simple_money/ui/more/loans/loan_detail_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'real loan detail revision form and preview preserve cash and history',
    (tester) async {
      // IntegrationTest defaults to native IME; register the Flutter test
      // text-input client for deterministic entered text.
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final transactions = TransactionStore(
        TransactionRepository(db),
        accounts,
      );
      final repository = LoanRepository(db);
      final store = LoanStore(
        repository,
        accountStore: accounts,
        categoryStore: categories,
        transactionStore: transactions,
      );
      await accounts.load();
      await categories.load();
      await accounts.save(
        name: 'Demo bank',
        currency: 'INR',
        digits: 2,
        openingBalance: 10000000,
      );
      final account = accounts.accounts.first;
      final now = DateTime.now();
      final start = DateTime(now.year, now.month - 3, 1);
      final firstDue = DateTime(now.year, now.month - 1, 28);
      await repository.add(
        LoanTerms(
          lender: 'Demo Bank',
          asset: 'Bike loan',
          kind: LoanKind.twoWheeler,
          icon: 'bank',
          assetIcon: 'motorcycle',
          principal: 16000000,
          openingBalance: 16000000,
          rate: 12,
          months: 24,
          emi: loanEmi(16000000, 12, 24),
          paidBefore: 0,
          firstDue: firstDue,
          day: 28,
          currency: 'INR',
          digits: 2,
          startDate: start,
          snapshotDate: start,
        ),
        account.id,
      );
      final initial = (await repository.load()).single;
      await repository.record(
        initial,
        kind: LoanEventKind.emi,
        date: firstDue,
        accountId: account.id,
        amount: initial.emi,
        interestCharged: 150000,
      );
      await store.load();
      final original = store.loans.single;
      final balance = (await AccountRepository(db).load()).single.balanceMinor;
      final entryIds = (await TransactionRepository(
        db,
      ).load()).map((t) => t.id).toList();
      final capture = GlobalKey();
      final report = <String, Object>{};
      Future<void> shot(String name) async {
        await tester.pumpAndSettle();
        final box =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        report[name] = base64Encode(data!.buffer.asUint8List());
        image.dispose();
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: capture,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark, style: AppStyle.glassy),
            home: LoanDetailScreen(store: store, id: original.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change repayment terms'));
      await tester.pumpAndSettle();
      final rateField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == 'Annual interest rate (%)',
      );
      await tester.ensureVisible(rateField);
      await tester.enterText(rateField, '9');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(rateField).controller!.text, '9');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tenure'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tenure'));
      await tester.pumpAndSettle();
      final monthsField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Remaining months',
      );
      await tester.ensureVisible(monthsField);
      await tester.pumpAndSettle();
      await tester.tap(monthsField);
      await tester.pumpAndSettle();
      await tester.enterText(monthsField, '8');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(monthsField).controller!.text, '8');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(monthsField).controller!.text, '8');
      await shot('revision_form');
      expect(
        (await repository.load()).single.events.length,
        original.events.length,
      );
      await tester.tap(find.text('Preview changes'));
      for (
        var i = 0;
        i < 100 && find.text('Revised repayment').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(find.text('Review changes'), findsOneWidget);
      expect(find.text('Revised repayment'), findsOneWidget);
      expect(
        find.text(
          'Past payments and principal are unchanged. No money is recorded or moved.',
        ),
        findsOneWidget,
      );
      await shot('revision_preview');
      expect(
        (await repository.load()).single.events.length,
        original.events.length,
      );
      await tester.tap(find.text('Save changes'));
      for (
        var i = 0;
        i < 100 && find.text('Review changes').evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      final saved = (await repository.load()).single;
      expect(saved.events.length, original.events.length + 1);
      expect(saved.events.last.repaymentRevision, isTrue);
      expect(saved.events.last.remainingMonthsAfter, 8);
      expect(saved.events.last.rateAfter, 9);
      expect(saved.schedule.length, 8);
      expect(saved.outstanding, original.outstanding);
      expect(saved.events.first.toJson(), original.events.first.toJson());
      expect((await AccountRepository(db).load()).single.balanceMinor, balance);
      expect(
        (await TransactionRepository(db).load()).map((t) => t.id),
        entryIds,
      );
      expect(tester.takeException(), isNull);
      report['verified'] = true;
      binding.reportData = report;
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
      transactions.dispose();
      categories.dispose();
      accounts.dispose();
      await db.close();
    },
  );
}
