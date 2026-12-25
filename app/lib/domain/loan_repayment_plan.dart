import 'package:flutter/foundation.dart';

import 'loan.dart';

/// A read-only comparison of lender-level cash payments, never a ledger
/// forecast. Previously recorded off-ledger payments still reduce the loan.
@immutable
class LoanRepaymentPlan {
  const LoanRepaymentPlan._(this.loan, this.asOf, this.baseline, this.scenario);
  final Loan loan;
  final DateTime asOf;
  final List<LoanInstallment> baseline, scenario;

  static DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String? unavailable(Loan loan, DateTime asOf) {
    final terms = loan.terms;
    final today = day(asOf);
    if (loan.outstanding <= 0) return 'No remaining principal to prepay.';
    if (!terms.tracked)
      return 'A dated loan balance and known accrued interest are needed.';
    if (!terms.mode.amortises)
      return 'Extra repayment estimates are available for monthly EMI loans.';
    if (!loan.canEstimateCurrent ||
        (loan.rate != 0 &&
            terms.interestBasis != LoanInterestBasis.remaining)) {
      return 'The interest calculation or prepayment rebate is unknown. Ask the lender for a revised schedule.';
    }
    if (loan.events.any((event) => day(event.date).isAfter(today))) {
      return 'There are future-dated recorded actions. Review them before planning extra payments.';
    }
    if (loan.unpaidInterestAt(today) == null)
      return 'The accrued interest balance is unknown.';
    if (loan.emi <= 0) return 'A confirmed monthly instalment is needed.';
    return null;
  }

  factory LoanRepaymentPlan.calculate(
    Loan loan,
    DateTime asOf, {
    int oneTime = 0,
    DateTime? prepaymentDate,
    int monthlyExtra = 0,
    List<LoanInstallment>? baseline,
  }) {
    final today = day(asOf);
    final reason = unavailable(loan, today);
    if (reason != null) throw StateError(reason);
    final current = baseline ?? loan.projectedSchedule(today);
    if (current.isEmpty)
      throw StateError(
        'The current terms do not project a complete payoff within 50 years.',
      );
    if (oneTime < 0 ||
        monthlyExtra < 0 ||
        oneTime > loan.outstanding ||
        monthlyExtra > loan.outstanding) {
      throw ArgumentError(
        'Enter extra amounts between zero and the remaining principal.',
      );
    }
    final date = day(prepaymentDate ?? today);
    if (oneTime > 0 &&
        (date.isBefore(today) || date.isAfter(current.last.due))) {
      throw ArgumentError(
        'Use a prepayment date from today through the current projected payoff.',
      );
    }
    final proposed = oneTime == 0 && monthlyExtra == 0
        ? current
        : loan.projectedSchedule(
            today,
            extraPrincipal: oneTime,
            extraDate: date,
            extraPerPayment: monthlyExtra,
          );
    if (proposed.isEmpty || proposed.last.balance != 0) {
      throw StateError('A complete repayment estimate is unavailable.');
    }
    return LoanRepaymentPlan._(
      loan,
      today,
      List.unmodifiable(current),
      List.unmodifiable(proposed),
    );
  }

  static int interest(List<LoanInstallment> rows) =>
      rows.fold(0, (sum, row) => sum + row.interest);
  static int total(List<LoanInstallment> rows) =>
      rows.fold(0, (sum, row) => sum + row.amount);
  static int payments(List<LoanInstallment> rows) =>
      rows.where((row) => row.number != 0).length;
  int get interestSaved => interest(baseline) - interest(scenario);
  int get paymentsSaved => payments(baseline) - payments(scenario);
  int get monthsSaved =>
      (baseline.last.due.year - scenario.last.due.year) * 12 +
      baseline.last.due.month -
      scenario.last.due.month;
  int get appliedPrepayment => scenario
      .where((row) => row.number == 0)
      .fold(0, (sum, row) => sum + row.principal);
}
