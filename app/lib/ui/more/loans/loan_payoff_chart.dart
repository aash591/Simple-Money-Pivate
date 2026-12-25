import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/account.dart';
import '../../../domain/loan.dart';
import '../../../domain/currency_scope.dart';
import '../../components/app_icon.dart';
import '../../components/money_amount_text.dart';
import '../../theme/app_theme.dart' show green;

/// Loans whose payoff date can be estimated with their existing schedules
/// and the chosen currency scope; no new repayment assumptions are made.
class LoanPayoff {
  LoanPayoff(Iterable<Loan> loans, {this.scope})
    : loans = [
        for (final loan in loans)
          if (!loan.closed &&
              loan.schedule.isNotEmpty &&
              (scope == null ||
                  (scope.includes(loan.terms.currency, loan.terms.digits) &&
                      scope.convert(
                            loan.outstanding,
                            loan.terms.currency,
                            loan.terms.digits,
                          ) !=
                          null)))
            loan,
      ];
  final List<Loan> loans;
  final CurrencyScope? scope;
  int convert(Loan loan, int amount) => scope == null
      ? amount
      : scope!.convert(amount, loan.terms.currency, loan.terms.digits)!;

  bool get isEmpty => loans.isEmpty;
  List<Loan> get completions =>
      [...loans]
        ..sort((a, b) => a.schedule.last.due.compareTo(b.schedule.last.due));
  DateTime get debtFree => completions.last.schedule.last.due;

  /// Includes all the scheduled payment amounts (principal and interest).
  /// Unlike futureInterest alone this includes interest accrued so far that
  /// is scheduled to be paid, without adding it a second time.
  int get scheduledTotal => loans.fold(
    0,
    (sum, loan) =>
        sum + convert(loan, loan.schedule.fold(0, (n, row) => n + row.amount)),
  );
}

/// An easy-to-scan list of projected loan completion milestones. The same
/// row is used on the loan itself and the Home payoff widget.
class LoanPayoffTimeline extends StatelessWidget {
  const LoanPayoffTimeline({
    super.key,
    required this.payoff,
    required this.currency,
    required this.digits,
    this.singleDetail = false,
    this.maxEntries = 3,
    this.onLoanTap,
  });
  final LoanPayoff payoff;
  final String currency;
  final int digits;
  final bool singleDetail;
  final int maxEntries;
  final ValueChanged<Loan>? onLoanTap;

  String _money(Loan loan) =>
      '${payoff.scope is CombinedCurrency ? '\u2248 ' : ''}${formatAccountMoney(payoff.convert(loan, loan.outstanding), digits: digits, currency: currency)}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final completions = payoff.completions;
    Widget row(Loan loan) {
      final details = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            DateFormat('d MMM yyyy').format(loan.schedule.last.due),
            textAlign: TextAlign.end,
            style: text.bodyMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (!singleDetail) ...[
            const SizedBox(height: 3),
            MoneyAmountText(
              _money(loan),
              textAlign: TextAlign.end,
              style: text.bodySmall,
            ),
          ],
        ],
      );
      final content = LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (singleDetail)
              Icon(Icons.event_available_rounded, color: green, size: 22)
            else
              AppIcon(loan.icon, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    singleDetail ? 'Estimated payoff' : loan.title,
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: singleDetail ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${loan.schedule.length} ${loan.schedule.length == 1 ? 'payment' : 'payments'} left',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (singleDetail)
              Expanded(child: details)
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .43,
                ),
                child: details,
              ),
          ],
        ),
      );
      if (singleDetail || onLoanTap == null) return content;
      return InkWell(
        key: ValueKey('loan-payoff-${loan.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => onLoanTap!(loan),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: content,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, loan) in completions.take(maxEntries).indexed) ...[
          if (i > 0) const Divider(height: 12),
          row(loan),
        ],
        if (completions.length > maxEntries)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '+${completions.length - maxEntries} more projected completions',
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }
}
