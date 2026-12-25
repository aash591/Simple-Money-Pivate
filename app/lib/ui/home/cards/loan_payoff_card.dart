import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/currency_scope.dart';
import '../../../domain/loan.dart';
import '../../../state/loan_store.dart';
import '../../components/common.dart';
import '../../components/currency_notice.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../more/loans/loan_payoff_chart.dart';
import '../../more/loans/loans_screen.dart';
import 'home_card.dart';

/// The useful part of a loan forecast: monthly commitments, the full
/// convertible principal remaining, and the next projected loan completions.
class LoanPayoffCard extends StatelessWidget {
  const LoanPayoffCard({
    super.key,
    required this.store,
    required this.currency,
  });
  final LoanStore store;
  final CurrencyScope currency;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final relevant = store.loans
          .where(
            (loan) =>
                !loan.closed &&
                currency.includes(loan.terms.currency, loan.terms.digits),
          )
          .toList();
      if (relevant.isEmpty) return const SizedBox.shrink();

      final conversion = CurrencyTotals(currency);
      final included = <Loan>[];
      var remaining = 0, monthly = 0, monthlyCount = 0;
      for (final loan in relevant) {
        final balance = conversion.convert(
          loan.outstanding,
          loan.terms.currency,
          loan.terms.digits,
        );
        if (balance == null) continue;
        included.add(loan);
        remaining += balance;
        // Monthly commitment is the agreed EMI, not a once-off final
        // repayment. Interest-only schedules contribute their monthly interest.
        final installment = loan.terms.mode.amortises && loan.emi > 0
            ? loan.emi
            : loan.terms.mode == LoanRepaymentMode.interestOnly
            ? loan.schedule.firstOrNull?.interest
            : null;
        if (installment != null) {
          final converted = conversion.convert(
            installment,
            loan.terms.currency,
            loan.terms.digits,
          );
          if (converted != null) {
            monthly += converted;
            monthlyCount++;
          }
        }
      }
      final payoff = LoanPayoff(included, scope: currency);
      final unprojected = included.length - payoff.loans.length;
      final partial = conversion.missing.isNotEmpty || unprojected > 0;
      final text = Theme.of(context).textTheme;
      Widget metric(String label, String value, {bool end = false}) => Expanded(
        child: Column(
          crossAxisAlignment: end
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.bodySmall,
              textAlign: end ? TextAlign.end : TextAlign.start,
            ),
            const SizedBox(height: 5),
            Align(
              alignment: end ? Alignment.centerRight : Alignment.centerLeft,
              heightFactor: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: MoneyAmountText(
                  value,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(top: homeCardGap),
        child: HomeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(
                'Loan payoff',
                compact: true,
                action: 'See loans',
                onTap: () => Navigator.push(
                  context,
                  FeatureRoute<void>(LoansScreen(store: store)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  metric(
                    'Monthly payments',
                    monthlyCount == 0 ? '\u2014' : homeMoney(monthly, currency),
                  ),
                  const SizedBox(width: 12),
                  metric(
                    'Principal left',
                    included.isEmpty
                        ? 'Unavailable'
                        : homeMoney(remaining, currency),
                    end: true,
                  ),
                ],
              ),
              if (monthlyCount < included.length) ...[
                const SizedBox(height: 6),
                Text(
                  'Monthly total excludes loans without a monthly payment.',
                  style: text.bodySmall,
                ),
              ],
              const SizedBox(height: 14),
              Divider(
                height: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              const SizedBox(height: 14),
              if (payoff.isEmpty)
                Text('Payoff date not projected', style: text.titleSmall)
              else ...[
                Text(
                  partial
                      ? 'Projected loans finish by'
                      : 'Estimated debt-free by',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  DateFormat.yMMM().format(payoff.debtFree),
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                if (payoff.loans.length > 1) ...[
                  Text('Upcoming completions', style: text.bodySmall),
                  const SizedBox(height: 8),
                  LoanPayoffTimeline(
                    payoff: payoff,
                    currency: currency.code,
                    digits: currency.digits,
                  ),
                ] else
                  Text(
                    '${payoff.loans.single.title} \u00b7 ${payoff.loans.single.schedule.length} payments left',
                    style: text.bodySmall,
                  ),
              ],
              CurrencyNotice(scope: currency, missing: conversion.missing),
              if (unprojected > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '$unprojected ${unprojected == 1 ? 'loan has' : 'loans have'} no projected repayment schedule.',
                    style: text.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
