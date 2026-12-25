import 'package:flutter/material.dart';

import '../../../domain/loan.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/charts/chart_palette.dart';
import '../../components/money_amount_text.dart';
import '../../components/settled_progress.dart';
import '../../theme/sheet_colors.dart';
import 'loan_widgets.dart';

/// Principal progress for active loans in one currency, including balances
/// entered at setup. Interest payments never count as principal repaid.
class LoanProgressCard extends StatelessWidget {
  const LoanProgressCard({super.key, required this.loans});
  final List<Loan> loans;

  @override
  Widget build(BuildContext context) {
    final colors = SheetColors.of(context);
    final text = Theme.of(context).textTheme;
    final terms = loans.first.terms;
    final multiple =
        MainCurrencyScope.maybeOf(context)?.multipleCurrencies ?? false;
    final borrowed = loans.fold(0, (sum, loan) => sum + loan.terms.principal);
    final remaining = loans.fold(0, (sum, loan) => sum + loan.outstanding);
    final repaid = (borrowed - remaining).clamp(0, borrowed);
    final fraction = borrowed == 0 ? 0.0 : repaid / borrowed;
    // A rounded 100% must not imply that a small remaining balance is cleared.
    final percent = (fraction * 100).floor();

    Widget amount(int value, {required bool end, Color? color}) => Align(
      alignment: end
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: MoneyAmountText(
          loanMoney(terms, value),
          maxLines: 1,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );

    return MoneyCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Loan repayment',
            style: text.titleMedium,
            semanticsLabel: 'Loan repayment progress',
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${loans.length} active ${loans.length == 1 ? 'loan' : 'loans'}${multiple ? ' · ${terms.currency}' : ''}',
                style: text.bodySmall,
              ),
              Text(
                '$percent% repaid',
                style: text.bodyMedium?.copyWith(
                  color: colors.income,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Principal repayment progress',
            value: '$percent% repaid',
            child: ExcludeSemantics(
              child: SettledProgress(
                value: fraction,
                builder: (context, value) => LinearProgressIndicator(
                  value: value,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(8),
                  color: colors.income,
                  backgroundColor: ChartPalette.of(context).ringTrack,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Two aligned columns stay side by side on a phone. The labels
          // may wrap at large text sizes without moving one value below
          // the other, while long numbers scale down inside their own cells.
          Table(
            columnWidths: const {
              0: FlexColumnWidth(),
              1: FixedColumnWidth(12),
              2: FlexColumnWidth(),
            },
            children: [
              TableRow(
                children: [
                  Text(
                    'Repaid',
                    semanticsLabel: 'Principal repaid',
                    style: text.bodySmall,
                  ),
                  const SizedBox.shrink(),
                  Text(
                    'Remaining',
                    semanticsLabel: 'Principal remaining',
                    textAlign: TextAlign.end,
                    style: text.bodySmall,
                  ),
                ],
              ),
              TableRow(
                children: [
                  const SizedBox(height: 4),
                  const SizedBox.shrink(),
                  const SizedBox.shrink(),
                ],
              ),
              TableRow(
                children: [
                  amount(repaid, end: false, color: colors.income),
                  const SizedBox.shrink(),
                  amount(remaining, end: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Principal only · excludes interest & fees',
            style: text.bodySmall?.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}
