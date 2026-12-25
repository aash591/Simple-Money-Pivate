import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/agent/agent_tools.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/ui/more/ai/ai_suggestions_screen.dart';
import 'package:simple_money/ui/more/ai/loan_suggestion_card.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  late AppDatabase db;
  late AgentTools tools;
  late LoanRepository loans;
  late int loanId, accountId;
  late DateTime today, next;
  String day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  Future<Loan> current() async =>
      (await loans.load()).singleWhere((l) => l.id == loanId);
  Future<int> balance() async =>
      (await AccountRepository(db).load()).single.balanceMinor;
  Future<Map<String, Object?>> call(
    String name,
    Map<String, Object?> args,
  ) async {
    final result = await tools.call(name, args);
    final text = ((result['content'] as List).single as Map)['text'] as String;
    return result['isError'] == true
        ? {'error': text}
        : Map<String, Object?>.from(jsonDecode(text) as Map);
  }

  Map<String, Object?> request({Map<String, Object?> changes = const {}}) => {
    'loan_id': loanId,
    'effective_date': day(today),
    'annual_rate': 8.5,
    'payment_amount': '1250.00',
    'next_payment_date': day(next),
    ...changes,
  };
  Future<int> suggestion() async => (await tools.suggestions.load()).single.id;
  Future<List<int>> transactionIds() async =>
      (await TransactionRepository(db).load()).map((t) => t.id).toList();

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    tools = AgentTools(db);
    loans = LoanRepository(db);
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    next = today.add(const Duration(days: 12));
    final start = DateTime(now.year, now.month - 2, 1);
    final first = DateTime(now.year, now.month - 1, 1);
    accountId = await AccountRepository(db).save(
      name: 'Example bank',
      currency: 'INR',
      digits: 2,
      openingBalance: 5000000,
    );
    loanId = await loans.add(
      LoanTerms(
        lender: 'Example Finance',
        kind: LoanKind.personal,
        icon: 'wallet',
        principal: 1000000,
        openingBalance: 1000000,
        rate: 0,
        months: 10,
        emi: 100000,
        paidBefore: 0,
        firstDue: first,
        day: 1,
        currency: 'INR',
        digits: 2,
        startDate: start,
      ),
      accountId,
    );
    await loans.record(
      await current(),
      kind: LoanEventKind.emi,
      date: first,
      accountId: accountId,
      amount: 100000,
      interestCharged: 0,
    );
  });

  tearDown(() => db.close());

  test('repayment revision is approval-only, preserves payment ledger, and undoes only itself', () async {
    final tool = tools.tools.singleWhere(
      (t) => t.name == 'suggest_loan_terms_change',
    );
    expect(tool.readOnly, isFalse);
    expect(AgentTools.instructions, contains('suggest_loan_terms_change'));

    final before = await current();
    final beforeBalance = await balance();
    final beforeTransactions = await transactionIds();
    final reply = await call(tool.name, request());
    expect(reply['error'], isNull, reason: '${reply['error']}');
    expect(reply['suggested'], 1);
    expect((reply['after'] as Map)['annual_rate'], 8.5);
    expect((reply['after'] as Map)['payment_amount'], '1250.00');
    expect((reply['after'] as Map)['next_payment_date'], day(next));
    expect((await current()).version, before.version);
    expect((await current()).emi, before.emi);
    expect(await transactionIds(), beforeTransactions);
    expect(await balance(), beforeBalance);
    expect((await tools.suggestions.load()).single.isLoanRevision, isTrue);

    final id = await suggestion();
    expect(await tools.suggestions.apply(id), isNull);
    final after = await current();
    expect(after.events.length, before.events.length + 1);
    expect(after.events.first.toJson(), before.events.first.toJson());
    expect(after.events.last.repaymentRevision, isTrue);
    expect(after.events.last.amount, 0);
    expect(after.events.last.transactionId, isNull);
    expect(after.rate, 8.5);
    expect(after.emi, 125000);
    expect(after.nextDue, next);
    expect(after.outstanding, before.outstanding);
    expect(await transactionIds(), beforeTransactions);
    expect(await balance(), beforeBalance);

    final list = await call('list_loans', {});
    final listed = (list['loans'] as List).single as Map;
    expect(listed['annual_rate'], 8.5);
    expect(listed['next_due'], day(next));
    expect(listed['last_terms_change'], day(today));
    expect(listed['loan_only_payment_count'], 0);
    expect(listed['loan_only_paid'], '0.00');

    expect(await tools.suggestions.undo(id), isNull);
    final undone = await current();
    expect(undone.events.length, before.events.length);
    expect(undone.events.first.toJson(), before.events.first.toJson());
    expect(undone.emi, before.emi);
    expect(undone.rate, before.rate);
    expect(undone.nextDue, before.nextDue);
    expect(await transactionIds(), beforeTransactions);
    expect(await balance(), beforeBalance);
    expect(await tools.suggestions.apply(id), isNull);
  });

  test(
    'a changed loan rejects stale approval and a later event protects undo',
    () async {
      final reply = await call('suggest_loan_terms_change', request());
      expect(reply['error'], isNull, reason: '${reply['error']}');
      final stale = await suggestion();
      await loans.reviseRepayment(
        await current(),
        LoanRepaymentRevision(effectiveDate: today, paymentMinor: 130000),
      );
      final changed = await current();
      expect(await tools.suggestions.apply(stale), contains('changed'));
      expect((await current()).version, changed.version);
      expect((await current()).emi, 130000);

      final valid = await call('suggest_loan_terms_change', request());
      expect(valid['error'], isNull, reason: '${valid['error']}');
      final id = await suggestion();
      expect(await tools.suggestions.apply(id), isNull);
      await loans.reviseRepayment(
        await current(),
        LoanRepaymentRevision(effectiveDate: today, paymentMinor: 140000),
      );
      final latest = await current();
      expect(await tools.suggestions.undo(id), contains('changed'));
      expect((await current()).version, latest.version);
      expect((await current()).emi, 140000);
    },
  );

  test(
    'an account rename with unchanged loan version invalidates approval',
    () async {
      final reply = await call('suggest_loan_terms_change', request());
      expect(reply['error'], isNull, reason: '${reply['error']}');
      final version = (await current()).version;
      await db.customStatement('UPDATE accounts SET name = ? WHERE id = ?', [
        'Renamed bank',
        accountId,
      ]);
      expect((await current()).version, version);
      expect(
        await tools.suggestions.apply(await suggestion()),
        contains('changed'),
      );
      expect((await current()).version, version);
    },
  );

  test(
    'MCP validates disallowed date and payment/tenure combination',
    () async {
      final original = await current();
      for (final bad in [
        request(changes: {'effective_date': '2025-02-31'}),
        request(
          changes: {'effective_date': day(today.add(const Duration(days: 1)))},
        ),
        request(changes: {'remaining_months': 9}),
        request(changes: {'payment_amount': '1.234'}),
      ]) {
        final reply = await call('suggest_loan_terms_change', bad);
        expect(reply['error'], isNotNull);
      }
      expect(await tools.suggestions.load(), isEmpty);
      expect((await current()).version, original.version);
      final good = await call('suggest_loan_terms_change', {
        'loan_id': loanId,
        'effective_date': day(today),
        'remaining_months': 8,
        'next_payment_date': day(next),
      });
      expect(good['error'], isNull, reason: '${good['error']}');
      expect((good['after'] as Map)['remaining_months'], 8);
      expect(await tools.suggestions.apply(await suggestion()), isNull);
      expect((await current()).plannedPaymentCount - (await current()).paid, 8);
    },
  );

  testWidgets('real AI suggestions route reviews and approves the terms only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final result = await call('suggest_loan_terms_change', request());
      expect(result['error'], isNull, reason: '${result['error']}');
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: AiSuggestionsScreen(database: db),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LoanRevisionSuggestionPreview), findsOneWidget);
    expect(find.text('Revise repayment terms'), findsOneWidget);
    expect(
      find.textContaining(
        'Account balances, transactions and recorded payments stay unchanged',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      expect(
        (await tools.suggestions.load()).single.status,
        AgentSuggestionStatus.applied,
      );
      expect((await current()).events.last.repaymentRevision, isTrue);
    });
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
