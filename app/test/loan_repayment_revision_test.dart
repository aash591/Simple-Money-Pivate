import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/data/loan_reminders.dart';
import 'package:simple_money/domain/loan.dart';

LoanTerms original({
  double rate = 0,
  bool known = true,
  LoanRepaymentMode mode = LoanRepaymentMode.emi,
}) => LoanTerms(
  lender: 'Demo Bank',
  kind: LoanKind.personal,
  icon: 'bank',
  principal: 120000,
  openingBalance: 120000,
  openingInterest: 0,
  rate: rate,
  rateKnown: known,
  months: 12,
  emi: 10000,
  paidBefore: 0,
  startDate: DateTime(2026, 10, 1),
  snapshotDate: DateTime(2026, 10, 1),
  firstDue: DateTime(2026, 11, 1),
  day: 1,
  currency: 'INR',
  digits: 2,
  mode: mode,
);

final asOf = DateTime(2026, 12, 25);
Loan example({
  double rate = 0,
  bool known = true,
  LoanRepaymentMode mode = LoanRepaymentMode.emi,
}) => Loan(
  id: 1,
  terms: original(rate: rate, known: known, mode: mode),
  accountId: 1,
  events: [
    LoanEvent(
      id: 7,
      kind: LoanEventKind.emi,
      date: DateTime(2026, 11, 1),
      principal: 10000,
      interest: 0,
      interestAfter: rate == 0 && known ? 0 : null,
    ),
  ],
);

void main() {
  test(
    'new EMI and due date preserve the original and roll month-end correctly',
    () {
      final loan = example();
      final revised = loan.previewRevision(
        LoanRepaymentRevision(
          effectiveDate: asOf,
          paymentMinor: 20000,
          nextPaymentDate: DateTime(2027, 1, 31),
        ),
        asOf: asOf,
      );
      expect(revised.outstanding, 110000);
      expect(revised.terms.toJson(), loan.terms.toJson());
      expect(revised.events.first.toJson(), loan.events.first.toJson());
      expect(revised.events.last.amount, 0);
      expect(revised.events.last.repaymentRevision, isTrue);
      expect(revised.emi, 20000);
      expect(revised.nextDue, DateTime(2027, 1, 31));
      final schedule = revised.projectedSchedule(asOf);
      expect(schedule.length, 6);
      expect(schedule[1].due, DateTime(2027, 2, 28));
      expect(schedule[2].due, DateTime(2027, 3, 31));
      expect(schedule.last.balance, 0);
      expect(schedule.fold<int>(0, (s, r) => s + r.amount), 110000);
      final roundTrip = LoanEvent.fromJson(
        9,
        'rateChange',
        jsonDecode(jsonEncode(revised.events.last.toJson())),
        null,
        null,
      );
      expect(roundTrip.nextDueAfter, DateTime(2027, 1, 31));
      expect(roundTrip.repaymentRevision, isTrue);
      final subsequent = Loan(
        id: 1,
        terms: revised.terms,
        accountId: 1,
        events: [
          ...revised.events,
          LoanEvent(
            id: 10,
            kind: LoanEventKind.emi,
            date: DateTime(2027, 1, 31),
            principal: 20000,
          ),
        ],
      );
      expect(subsequent.nextDue, DateTime(2027, 2, 28));
      expect(subsequent.repaymentDay, 31);
    },
  );
  test('tenure derives payment from dated accrual, fully clearing by requested horizon', () {
    final loan = example(rate: 12);
    final revised = loan.previewRevision(
      LoanRepaymentRevision(
        effectiveDate: asOf,
        annualRate: 8,
        remainingMonths: 5,
        nextPaymentDate: DateTime(2027, 1, 5),
      ),
      asOf: asOf,
    );
    final rows = revised.projectedSchedule(asOf);
    expect(rows.length, 5);
    expect(rows.last.balance, 0);
    expect(revised.remainingMonths, 5);
    expect(revised.rate, 8);
    expect(revised.outstanding, loan.outstanding);
    expect(revised.unpaidInterestAt(asOf), loan.unpaidInterestAt(asOf));
    final following = DateTime(2027, 1, 5);
    expect(
      revised.unpaidInterestAt(following)!,
      lessThan(loan.unpaidInterestAt(following)!),
    );
    expect(
      LoanEvent.fromJson(
        8,
        'rateChange',
        revised.events.last.toJson(),
        null,
        null,
      ).remainingMonthsAfter,
      5,
    );
  });
  test(
    'rejects no-op, conflicting, unsupported and invalid date revisions',
    () {
      final loan = example();
      for (final revision in [
        LoanRepaymentRevision(effectiveDate: asOf),
        LoanRepaymentRevision(
          effectiveDate: asOf,
          paymentMinor: 10,
          remainingMonths: 2,
        ),
        LoanRepaymentRevision(effectiveDate: asOf, annualRate: 101),
        LoanRepaymentRevision(
          effectiveDate: DateTime(2026, 11, 30),
          nextPaymentDate: DateTime(2026, 11, 29),
        ),
        LoanRepaymentRevision(
          effectiveDate: DateTime(2026, 10, 15),
          paymentMinor: 12000,
        ),
        LoanRepaymentRevision(
          effectiveDate: DateTime(2026, 12, 26),
          paymentMinor: 12000,
        ),
      ]) {
        expect(
          () => loan.previewRevision(revision, asOf: asOf),
          throwsArgumentError,
        );
      }
      expect(
        () => example(mode: LoanRepaymentMode.flexible).previewRevision(
          LoanRepaymentRevision(effectiveDate: asOf, paymentMinor: 10000),
          asOf: asOf,
        ),
        throwsArgumentError,
      );
      expect(
        () => example(known: false).previewRevision(
          LoanRepaymentRevision(effectiveDate: asOf, remainingMonths: 6),
          asOf: asOf,
        ),
        throwsArgumentError,
      );
    },
  );
  test('revision persists and undo restores schedule exactly without touching cash or ledger', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    try {
      final accounts = AccountRepository(db);
      await accounts.save(
        name: 'Demo',
        currency: 'INR',
        digits: 2,
        openingBalance: 1000000,
      );
      final id = (await accounts.load()).single.id;
      final repo = LoanRepository(db);
      final today = DateTime.now();
      final start = DateTime(today.year, today.month - 3, 1);
      final first = DateTime(today.year, today.month - 2, 1);
      final terms = LoanTerms.fromJson({
        ...original().toJson(),
        'startDate': start.toIso8601String(),
        'snapshotDate': start.toIso8601String(),
        'firstDue': first.toIso8601String(),
      });
      await repo.add(terms, id, receivedIn: id);
      await repo.record(
        (await repo.load()).single,
        kind: LoanEventKind.emi,
        date: first,
        amount: 10000,
        accountId: id,
        interestCharged: 0,
      );
      final before = (await repo.load()).single;
      final beforeTransactions = await TransactionRepository(db).load();
      final balance = (await accounts.load()).single.balanceMinor;
      final newDue = DateTime(today.year, today.month + 1, 12);
      final revision = LoanRepaymentRevision(
        effectiveDate: DateTime(today.year, today.month, today.day),
        paymentMinor: 15000,
        nextPaymentDate: newDue,
      );
      await repo.reviseRepayment(before, revision);
      final after = (await repo.load()).single;
      expect(after.terms.toJson(), before.terms.toJson());
      expect(after.events.first.toJson(), before.events.first.toJson());
      expect(after.events.last.transactionId, isNull);
      expect(after.events.last.accountId, isNull);
      expect(after.events.last.amount, 0);
      expect(after.nextDue, newDue);
      expect(after.emi, 15000);
      expect(after.outstanding, before.outstanding);
      expect(LoanReminders.reminderDates(after, today).first.due, newDue);
      expect(
        (await TransactionRepository(db).load()).map((t) => t.id),
        beforeTransactions.map((t) => t.id),
      );
      expect((await accounts.load()).single.balanceMinor, balance);
      await expectLater(
        repo.reviseRepayment(before, revision),
        throwsStateError,
      );
      await repo.undo(after);
      final undone = (await repo.load()).single;
      expect(
        undone.events.map((e) => e.toJson()),
        before.events.map((e) => e.toJson()),
      );
      expect(undone.nextDue, before.nextDue);
      expect(undone.emi, before.emi);
      expect((await accounts.load()).single.balanceMinor, balance);
    } finally {
      await db.close();
    }
  });
}
