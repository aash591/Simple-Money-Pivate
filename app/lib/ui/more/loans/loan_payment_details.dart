import 'package:flutter/material.dart';

import '../../../domain/loan.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/money_amount_text.dart';
import '../../theme/sheet_colors.dart';
import 'loan_widgets.dart';

/// The same compact payment receipt for the recorded history and the upcoming
/// schedule. The breakdown preserves the recorded minor-unit amounts and never
/// substitutes today's interest estimate for a historical one.
class LoanPaymentDetailsCard extends StatelessWidget {
  const LoanPaymentDetailsCard({
    super.key,
    required this.loan,
    required this.principal,
    required this.interest,
    required this.fee,
    this.date,
    this.account,
    this.description,
    this.balanceAfter,
    this.event,
    this.estimated = false,
  });

  final Loan loan;
  final int principal, interest, fee;
  final DateTime? date;
  final String? account, description;
  final int? balanceAfter;
  final LoanEvent? event;
  final bool estimated;

  String money(int value) => loanMoney(loan.terms, value);
  String known(int? value) => value == null ? 'Unknown' : money(value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SheetColors.of(context);
    final before =
        event?.principalBefore ??
        (balanceAfter == null ? null : balanceAfter! + principal);
    final interestBefore = event?.interestBefore;
    final interestAfter = event?.interestAfter;
    final showUnpaid =
        event?.principalBefore != null &&
        (interestBefore != 0 || interestAfter != 0);
    final confirmed =
        interestBefore != null &&
        interestAfter != null &&
        interestAfter != interestBefore - interest;
    final offLedger = event?.offLedger == true;
    final title = estimated
        ? 'Estimated payment'
        : description ?? 'Payment recorded';
    final headingStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.muted);
    return SheetCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Text(title, style: muted, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 5),
            MoneyAmountText(
              money(principal + interest + fee),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            if (date != null) ...[
              const SizedBox(height: 6),
              Text(
                '${estimated ? 'Due' : 'Paid on'} ${loanDate(date!)}',
                textAlign: TextAlign.center,
                style: muted,
              ),
            ],
            if (offLedger || account != null) ...[
              const SizedBox(height: 10),
              Center(
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.control,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        offLedger
                            ? Icons.receipt_long_outlined
                            : Icons.account_balance_wallet_outlined,
                        size: 18,
                        color: colors.muted,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              offLedger
                                  ? 'Loan history only'
                                  : 'Paid from $account',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (offLedger)
                              Text(
                                'No account or spending entry',
                                style: muted,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            Divider(height: 20, color: colors.divider),
            Text('Payment breakdown', style: headingStyle),
            const SizedBox(height: 8),
            _PaymentPair(
              firstLabel: estimated ? 'Principal' : 'Principal paid',
              firstValue: money(principal),
              secondLabel: estimated ? 'Interest' : 'Interest paid',
              secondValue: money(interest),
            ),
            if (fee > 0) LoanValue('Fees', money(fee)),
            if (balanceAfter != null) ...[
              Divider(height: 20, color: colors.divider),
              Text('Principal balance', style: headingStyle),
              const SizedBox(height: 8),
              _PaymentPair(
                firstLabel: 'Before',
                firstValue: known(before),
                secondLabel: 'After',
                secondValue: money(balanceAfter!),
                showArrow: true,
              ),
            ],
            if (showUnpaid) ...[
              Divider(height: 20, color: colors.divider),
              if (interestBefore == interestAfter)
                LoanValue('Unpaid interest', known(interestAfter))
              else ...[
                Text('Unpaid interest', style: headingStyle),
                const SizedBox(height: 8),
                _PaymentPair(
                  firstLabel: 'Before',
                  firstValue: known(interestBefore),
                  secondLabel: 'After',
                  secondValue: known(interestAfter),
                  showArrow: true,
                ),
              ],
              if (confirmed)
                const LoanNote(
                  'Unpaid interest balance confirmed against the lender’s statement.',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Short before/after labels, prominent values and a direction indicator.
/// Stack on smaller phones or at enlarged accessibility text sizes.
class _PaymentPair extends StatelessWidget {
  const _PaymentPair({
    required this.firstLabel,
    required this.firstValue,
    required this.secondLabel,
    required this.secondValue,
    this.showArrow = false,
  });
  final String firstLabel, firstValue, secondLabel, secondValue;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final colors = SheetColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget fact(String label, String value, {bool end = false}) => Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodySmall?.copyWith(color: colors.muted)),
        const SizedBox(height: 4),
        MoneyAmountText(
          value,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 220 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LoanValue(firstLabel, firstValue),
              LoanValue(secondLabel, secondValue),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: fact(firstLabel, firstValue)),
            if (showArrow)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 19,
                  color: colors.muted,
                ),
              ),
            if (!showArrow) const SizedBox(width: 12),
            Expanded(child: fact(secondLabel, secondValue, end: true)),
          ],
        );
      },
    );
  }
}
