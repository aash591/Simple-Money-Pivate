import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/bank_sms_parser.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/realtime_sms_repository.dart';
import 'package:simple_money/data/repositories/sms_import_repository.dart';
import 'package:simple_money/data/repositories/sms_review_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';

void main() {
  late AppDatabase db;
  late BankSmsParser engine;
  late RealtimeSmsRepository live;
  late SmsImportRepository imports;
  late int account, loan;
  final date = DateTime(2026, 7, 14, 12);
  BankSms recovery({
    String dest = '2468',
    String source = '987654321',
    int minutes = 0,
  }) => BankSms(
    sender: 'AD-KELBNK-S',
    receivedAt: date.add(Duration(minutes: minutes)),
    body:
        'Dear Customer Your A/c no XXXX$dest is credited with 6175.00 on 14-07-2026 by Loan Recovery From : $source. Balance is -123456.70 - Kerala Bank',
  );
  BankSms debit({int minutes = 0, String source = '4321'}) => BankSms(
    sender: 'AD-KELBNK-S',
    receivedAt: date.add(Duration(minutes: minutes)),
    body:
        'Dear Customer Your A/c no XXXX$source is debited with 6175.00 on 14-07-2026 by Loan Recovery. Balance is -8000.00 - Kerala Bank',
  );
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    engine = BankSmsParser(
      const RuleCompiler().loadRuntime(
        jsonDecode(
          File(
            'packages/universal_bank_sms_parser/distribution/packs/india/kerala.json',
          ).readAsStringSync(),
        ) as Map<String, dynamic>,
      ),
    );
    live = RealtimeSmsRepository(db);
    imports = SmsImportRepository(db);
    account = await AccountRepository(db).save(
      name: 'Test current',
      currency: 'INR',
      digits: 2,
      openingBalance: 10000000,
      type: AccountType.bank,
      lastDigits: '4321',
      institution: 'Kerala Bank',
    );
    loan = await LoanRepository(db).add(
      LoanTerms(
        lender: 'Test Loan',
        kind: LoanKind.other,
        icon: 'bank',
        principal: 10000000,
        openingBalance: 10000000,
        startDate: DateTime(2026, 5),
        snapshotDate: DateTime(2026, 5),
        rate: 0,
        months: 24,
        emi: 617500,
        paidBefore: 0,
        firstDue: DateTime(2026, 6, 14),
        day: 14,
        currency: 'INR',
        digits: 2,
      ),
      account,
    );
    await imports.enable(true);
  });
  tearDown(() => db.close());

  test('portable parser distinguishes loan recovery and ordinary credits; source, not loan balance', () async {
    final result = engine.parse(recovery());
    expect(result.ruleId, keralaLoanRecoveryRule);
    expect(result.candidate!.direction, SmsDirection.debit);
    expect(result.candidate!.accountLast4, '4321');
    expect(engine.balanceSnapshot(recovery()), isNull);
    final other = BankSms(
      sender: 'AD-KELBNK-S',
      receivedAt: date,
      body: 'Dear Customer Your A/c no XXXX4321 is credited with 6175.00 on 14-07-2026 by REFUND From : 123456789. Balance is -123456.70 - Kerala Bank',
    );
    expect(engine.parse(other).candidate?.direction, SmsDirection.credit);
  });

  test('unmapped recovery waits, teaching maps only, and a different loan suffix does not reuse', () async {
    final queued = (await live.receive(recovery(), engine))!;
    expect(queued.sms.loanRecovery, isTrue);
    expect(queued.sms.loanAccountLast4, '2468');
    expect(queued.sms.accountLast4, '4321');
    expect(queued.sms.credit, isFalse);
    expect(queued.transactionId, isNull);
    expect(await AccountRepository(db).load(), hasLength(1));
    expect(await TransactionRepository(db).load(), isEmpty);
    expect(await imports.latestBalances(), isEmpty);
    await imports.rememberLoanRecovery(
      recovery(),
      loanId: loan,
      accountId: account,
    );
    expect(await TransactionRepository(db).load(), isEmpty);
    expect((await LoanRepository(db).load()).single.events, isEmpty);
    final pending = (await imports.pending()).single;
    expect(pending.assignedLoanId, loan);
    expect(pending.data['assignedAccountId'], account);
    final review = SmsReviewRepository(db);
    await review.put(
      pending,
      await AccountRepository(db).load(),
      await CategoryRepository(db).load(),
      await imports.accountLinks(),
      null,
    );
    expect(await review.count(const SmsReviewFilter(ready: true)), 1);
    expect(await review.saveReady(), 1);
    expect(await TransactionRepository(db).load(), hasLength(1));
    expect((await LoanRepository(db).load()).single.events, hasLength(1));
    final unmatched = (await live.receive(
      recovery(dest: '1357', minutes: 5),
      engine,
    ))!;
    expect(unmatched.sms.assignedLoanId, isNull);
    expect(unmatched.transactionId, isNull);
  });

  test('source debit first is adopted; ledger pays once', () async {
    final debitRow = (await live.receive(debit(), engine))!;
    expect(debitRow.transactionId, isNotNull);
    final queued = (await live.receive(recovery(minutes: 1), engine))!;
    await imports.saveLoanRecovery(
      queued.sms,
      loanId: loan,
      accountId: account,
    );
    final ledger = await TransactionRepository(db).load();
    expect(ledger, hasLength(1));
    expect(ledger.single.id, debitRow.transactionId);
    expect(ledger.single.type, TransactionType.expense);
    expect((await LoanRepository(db).load()).single.events, hasLength(1));
    expect(
      (await AccountRepository(db).load()).single.balanceMinor,
      10000000 - 617500,
    );
  });

  test('recovery first consumes subsequent explicit source debit; ledger pays once', () async {
    final queued = (await live.receive(recovery(), engine))!;
    await imports.saveLoanRecovery(
      queued.sms,
      loanId: loan,
      accountId: account,
    );
    await live.receive(debit(minutes: 1), engine);
    expect(await TransactionRepository(db).load(), hasLength(1));
    expect((await LoanRepository(db).load()).single.events, hasLength(1));
    expect(
      (await AccountRepository(db).load()).single.balanceMinor,
      10000000 - 617500,
    );
  });

  test(
    'multiline recovery is still debit and has no paying balance snapshot',
    () async {
      final original = recovery();
      final multiline = BankSms(
        sender: original.sender,
        receivedAt: original.receivedAt,
        body: original.body.replaceAll(
          ' by Loan Recovery From : ',
          '\nby Loan\nRecovery From :\n',
        ),
      );
      final parsed = engine.parse(multiline);
      expect(parsed.ruleId, keralaLoanRecoveryRule);
      expect(parsed.candidate?.direction, SmsDirection.debit);
      expect(
        keralaLoanRecoveryMetadata(
          multiline.body,
          multiline.sender,
        )?['loanSourceLast4'],
        '4321',
      );
      expect(engine.balanceSnapshot(multiline), isNull);
    },
  );

  test('unrelated same-amount debit later waits, rather than being consumed or double saved', () async {
    final queued = (await live.receive(recovery(), engine))!;
    await imports.saveLoanRecovery(
      queued.sms,
      loanId: loan,
      accountId: account,
    );
    final ordinary = debit(minutes: 1);
    final generic = BankSms(
      sender: ordinary.sender,
      receivedAt: ordinary.receivedAt,
      body: ordinary.body.replaceAll('Loan Recovery', 'UPI SHOP'),
    );
    final pending = (await live.receive(generic, engine))!;
    expect(pending.sms.possibleLoanRecoveryDuplicate, isTrue);
    expect(pending.transactionId, isNull);
    expect(await TransactionRepository(db).load(), hasLength(1));
  });

  test(
    'generic earlier debit requires explicit linking before recovery is saved',
    () async {
      final ordinary = debit();
      final generic = BankSms(
        sender: ordinary.sender,
        receivedAt: ordinary.receivedAt,
        body: ordinary.body.replaceAll('Loan Recovery', 'UPI SHOP'),
      );
      final saved = (await live.receive(generic, engine))!;
      final queued = (await live.receive(recovery(minutes: 1), engine))!;
      await expectLater(
        imports.saveLoanRecovery(queued.sms, loanId: loan, accountId: account),
        throwsStateError,
      );
      expect(await TransactionRepository(db).load(), hasLength(1));
      expect((await LoanRepository(db).load()).single.events, isEmpty);
      await LoanRepository(db).payWith(loan, saved.transactionId!);
      await imports.saveLoanRecovery(
        queued.sms,
        loanId: loan,
        accountId: account,
      );
      expect(await TransactionRepository(db).load(), hasLength(1));
      expect((await LoanRepository(db).load()).single.events, hasLength(1));
    },
  );
}
