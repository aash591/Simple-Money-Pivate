import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/bank_sms_parser.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/sms_import_repository.dart';
import 'package:simple_money/domain/account.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';

void main() {
  final engine = BankSmsParser(
    const RuleCompiler().loadRuntime(
      jsonDecode(
        File(
          'packages/universal_bank_sms_parser/distribution/packs/india/kerala.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>,
    ),
  );
  BankSms message(String body) => BankSms(
    sender: 'VM-KELBNK-S',
    body: body,
    receivedAt: DateTime(2026, 7, 14),
  );
  const recovery =
      'Dear Customer Your A/c no XXXX2468 is credited with 6175.00 on 14-07-2026 by Loan Recovery From : 987654321. Balance is -123456.70 - Kerala Bank';

  test('portable Kerala Bank rule reads the recovery as an ordinary source-account debit', () {
    final sms = message(recovery);
    final result = engine.parse(sms);
    expect(result.ruleId, 'in.kerala.loan_recovery');
    expect(result.candidate!.amountMinor, 617500);
    expect(result.candidate!.direction, SmsDirection.debit);
    expect(result.candidate!.accountLast4, '4321');
    expect(engine.balanceSnapshot(sms), isNull);
    final ordinary = engine.parse(
      message(recovery.replaceAll('Loan Recovery', 'REFUND')),
    );
    expect(ordinary.candidate!.direction, SmsDirection.credit);
    expect(ordinary.candidate!.accountLast4, '2468');
  });

  test('ordinary SMS review uses the paying account and does not assign a loan automatically', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(db.close);
    final imports = SmsImportRepository(db);
    await AccountRepository(db).save(
      name: 'Current account',
      currency: 'INR',
      digits: 2,
      openingBalance: 10000000,
      type: AccountType.bank,
      institution: 'Kerala Bank',
      lastDigits: '4321',
    );
    final sms = message(recovery);
    await imports.enqueue(sms, engine.parse(sms));
    final pending = (await imports.pending()).single;
    expect(pending.credit, isFalse);
    expect(pending.accountLast4, '4321');
    expect(pending.assignedLoanId, isNull);
    expect(pending.data['balanceMinor'], isNull);
    expect(await imports.latestBalances(), isEmpty);
    expect(await AccountRepository(db).load(), hasLength(1));
  });
}
