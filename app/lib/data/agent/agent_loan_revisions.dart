import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';

import '../../domain/account.dart';
import '../../domain/loan.dart';
import '../db/app_database.dart';
import '../repositories/account_repository.dart';
import '../repositories/loan_repository.dart';
import 'agent_suggestion_repository.dart';

class AgentLoanRevisionPlan {
  const AgentLoanRevisionPlan(this.draft, this.report);
  final AgentSuggestionDraft draft;
  final Map<String, Object?> report;
}

/// Changes a tracked loan with a dated zero-cash event, never by replacing
/// the loan or rewriting payments. Preview and approval share the domain.
class AgentLoanRevisions {
  AgentLoanRevisions(this.database);
  final AppDatabase database;

  static String _day(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Future<Loan> _loan(int id) async =>
      (await LoanRepository(
        database,
      ).load()).where((loan) => loan.id == id).firstOrNull ??
      (throw StateError('This loan no longer exists. Use list_loans.'));

  // Version alone misses changes to opening terms and account metadata.
  // Unrelated account balance changes are irrelevant to this zero-cash action.
  Future<String> _fingerprint(Loan loan) async {
    final account = (await AccountRepository(
      database,
    ).load()).where((account) => account.id == loan.accountId).firstOrNull;
    return sha256
        .convert(
          utf8.encode(
            jsonEncode({
              'id': loan.id,
              'version': loan.version,
              'terms': loan.terms.toJson(),
              'accountId': loan.accountId,
              'account': account == null
                  ? null
                  : {
                      'id': account.id,
                      'name': account.name,
                      'currency': account.currency,
                      'digits': account.digits,
                      'archived': account.isArchived,
                    },
              'disbursalId': loan.disbursalId,
              'chargesId': loan.chargesId,
              'events': [
                for (final event in loan.events)
                  {
                    'id': event.id,
                    'kind': event.kind.name,
                    'accountId': event.accountId,
                    'transactionId': event.transactionId,
                    ...event.toJson(),
                  },
              ],
            }),
          ),
        )
        .toString();
  }

  static String _decimal(int amount, int digits) {
    if (digits == 0) return '$amount';
    final text = amount.abs().toString().padLeft(digits + 1, '0');
    final split = text.length - digits;
    return '${amount < 0 ? '-' : ''}${text.substring(0, split)}.${text.substring(split)}';
  }

  /// Current terms and forecast. Unknown amounts and dates stay null.
  static Map<String, Object?> snapshot(Loan loan, {DateTime? asOf}) {
    final date = asOf ?? _today();
    final terms = loan.terms;
    List<LoanInstallment> rows = const [];
    if (!loan.closed) {
      if (terms.tracked) {
        rows = loan.projectedSchedule(date);
      } else {
        try {
          rows = loan.schedule;
        } on ArgumentError {
          // Older loans with unavailable forecasts remain listable.
        }
      }
    }
    return {
      'annual_rate': loan.currentRateKnown ? loan.rate : null,
      'payment_amount': loan.emi > 0 ? _decimal(loan.emi, terms.digits) : null,
      'next_payment_date': !loan.closed && loan.emi > 0
          ? _day(loan.nextDue)
          : null,
      'remaining_months': loan.closed
          ? 0
          : loan.plannedPaymentCount > 0
          ? (loan.plannedPaymentCount - loan.paid).clamp(0, 600)
          : null,
      'estimated_payments': rows.isNotEmpty ? rows.length : null,
      'estimated_payoff_date': rows.isNotEmpty ? _day(rows.last.due) : null,
      'estimated_remaining_interest': rows.isNotEmpty
          ? _decimal(
              rows.fold<int>(0, (sum, row) => sum + row.interest),
              terms.digits,
            )
          : null,
    };
  }

  static Map<String, Object?> _request(LoanRepaymentRevision revision) => {
    'effectiveDate': _day(revision.effectiveDate),
    if (revision.annualRate != null) 'annualRate': revision.annualRate,
    if (revision.paymentMinor != null) 'paymentMinor': revision.paymentMinor,
    if (revision.remainingMonths != null)
      'remainingMonths': revision.remainingMonths,
    if (revision.nextPaymentDate case final date?)
      'nextPaymentDate': _day(date),
  };

  static LoanRepaymentRevision _revision(Map<String, Object?> payload) {
    final request = Map<String, Object?>.from(payload['revision'] as Map);
    return LoanRepaymentRevision(
      effectiveDate: DateTime.parse(request['effectiveDate'] as String),
      annualRate: (request['annualRate'] as num?)?.toDouble(),
      paymentMinor: request['paymentMinor'] as int?,
      remainingMonths: request['remainingMonths'] as int?,
      nextPaymentDate: request['nextPaymentDate'] == null
          ? null
          : DateTime.parse(request['nextPaymentDate'] as String),
    );
  }

  Future<AgentLoanRevisionPlan> prepare({
    required int loanId,
    required DateTime effectiveDate,
    double? annualRate,
    String? paymentAmount,
    int? remainingMonths,
    DateTime? nextPaymentDate,
    String? reason,
  }) async {
    final loan = await _loan(loanId);
    final terms = loan.terms;
    int? minor;
    if (paymentAmount != null) {
      minor = parseAccountAmount(paymentAmount, terms.digits);
      if (minor == null || minor <= 0) {
        throw ArgumentError(
          'Give payment_amount as a positive decimal in ${terms.currency} '
          'with no more than ${terms.digits} fractional digits.',
        );
      }
    }
    final revision = LoanRepaymentRevision(
      effectiveDate: effectiveDate,
      annualRate: annualRate,
      paymentMinor: minor,
      remainingMonths: remainingMonths,
      nextPaymentDate: nextPaymentDate,
    );
    final today = _today();
    final revised = loan.previewRevision(revision, asOf: today);
    final before = snapshot(loan, asOf: today);
    final after = snapshot(revised, asOf: today);
    final draft = AgentSuggestionDraft(
      // Old database CHECK constraints allow newLoan. Omit opening terms so
      // old clients fail closed rather than import another loan.
      kind: AgentSuggestionKind.newLoan,
      target: 'repayment-revision:$loanId',
      payload: {
        'loanRevision': true,
        'loanId': loan.id,
        'fingerprint': await _fingerprint(loan),
        'title': loan.title,
        'icon': loan.icon,
        'currency': terms.currency,
        'digits': terms.digits,
        'revision': _request(revision),
        'original': before,
        'revised': after,
      },
      summary: 'Revise repayment terms · ${loan.title}',
      detail: [
        'Effective ${_day(effectiveDate)}',
        if (before['annual_rate'] != after['annual_rate'])
          'Annual interest: ${before['annual_rate'] ?? 'Unknown'} → ${after['annual_rate'] ?? 'Unknown'}%',
        if (before['payment_amount'] != after['payment_amount'])
          'Payment: ${before['payment_amount'] ?? 'Not set'} → ${after['payment_amount'] ?? 'Not set'} ${terms.currency}',
        if (before['remaining_months'] != after['remaining_months'])
          'Remaining months: ${before['remaining_months'] ?? 'Not known'} → ${after['remaining_months'] ?? 'Not known'}',
        if (before['next_payment_date'] != after['next_payment_date'])
          'Next payment: ${before['next_payment_date'] ?? 'Not set'} → ${after['next_payment_date'] ?? 'Not set'}',
        'No account balance, transaction or payment history changes.',
      ],
      reason: reason,
    );
    return AgentLoanRevisionPlan(draft, {
      'loan_id': loan.id,
      'title': loan.title,
      'effective_date': _day(effectiveDate),
      'currency': terms.currency,
      'before': before,
      'after': after,
      'next': 'Review and approve in More > AI suggestions. No money moves.',
    });
  }

  /// Runs within the suggestion repository's approval transaction.
  Future<Map<String, Object?>> apply(Map<String, Object?> payload) async {
    final repository = LoanRepository(database);
    final loan = await _loan(payload['loanId'] as int);
    if (await _fingerprint(loan) != payload['fingerprint']) {
      throw StateError(
        'This loan changed. Ask the AI to review its terms again.',
      );
    }
    final revision = _revision(payload);
    final today = _today();
    final revised = loan.previewRevision(revision, asOf: today);
    // Accrued interest can change even without a new event. Never approve
    // a different forecast from the one reviewed.
    if (jsonEncode(snapshot(loan, asOf: today)) !=
            jsonEncode(payload['original']) ||
        jsonEncode(snapshot(revised, asOf: today)) !=
            jsonEncode(payload['revised'])) {
      throw StateError(
        'The repayment estimate changed. Ask the AI to refresh this proposal.',
      );
    }
    await repository.reviseRepayment(loan, revision);
    final saved = await _loan(loan.id);
    final event = saved.events.last;
    if (saved.events.length != loan.events.length + 1 ||
        event.kind != LoanEventKind.rateChange ||
        !event.repaymentRevision ||
        event.transactionId != null ||
        event.amount != 0 ||
        saved.outstanding != loan.outstanding) {
      throw StateError('The repayment change could not be verified.');
    }
    return {
      'loanRevision': true,
      'loanId': loan.id,
      'eventId': event.id,
      'fingerprint': await _fingerprint(saved),
    };
  }

  Future<void> undo(Map<String, Object?> before) async {
    final loan = await _loan(before['loanId'] as int);
    final event = loan.events.lastOrNull;
    if (event == null ||
        event.id != before['eventId'] ||
        event.kind != LoanEventKind.rateChange ||
        !event.repaymentRevision ||
        event.transactionId != null ||
        event.amount != 0 ||
        await _fingerprint(loan) != before['fingerprint']) {
      throw StateError(
        'This loan has changed. Review the loan history to undo.',
      );
    }
    await LoanRepository(database).undo(loan);
  }
}
