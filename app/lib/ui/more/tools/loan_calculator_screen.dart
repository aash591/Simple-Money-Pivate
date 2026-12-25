import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/loan_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';

enum _LoanComparison { none, tenure, extra }

class LoanCalculatorScreen extends StatefulWidget {
  const LoanCalculatorScreen({super.key});

  @override
  State<LoanCalculatorScreen> createState() => _LoanCalculatorScreenState();
}

class _LoanCalculatorScreenState extends State<LoanCalculatorScreen> {
  final _amount = TextEditingController();
  final _rate = TextEditingController(text: '10');
  final _tenure = TextEditingController(text: '24');
  final _alternative = TextEditingController(text: '36');
  final _extra = TextEditingController();
  final _after = TextEditingController(text: '6');
  bool _years = false;
  _LoanComparison _comparison = _LoanComparison.none;

  @override
  void dispose() {
    for (final controller in [
      _amount,
      _rate,
      _tenure,
      _alternative,
      _extra,
      _after,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _months(TextEditingController controller) {
    final value = double.tryParse(controller.text.trim());
    if (value == null || !value.isFinite || value <= 0) return null;
    final months = value * (_years ? 12 : 1);
    if (months < .99999 || months > 600.00001) return null;
    final rounded = months.round();
    return (months - rounded).abs() <= .00001 ? rounded : null;
  }

  void _changeUnit(bool years) {
    if (_years == years) return;
    setState(() {
      for (final controller in [_tenure, _alternative]) {
        final months = _months(controller);
        if (months == null) {
          controller.clear();
        } else if (years) {
          controller.text = (months / 12)
              .toStringAsFixed(6)
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '');
        } else {
          controller.text = months.toString();
        }
      }
      _years = years;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currency = MainCurrencyScope.maybeOf(context);
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    final principal = parseAccountAmount(_amount.text, digits);
    final rate = double.tryParse(_rate.text.trim());
    final months = _months(_tenure);
    final amountValid =
        principal != null && principal > 0 && principal <= 1000000000000;
    final rateValid = rate != null && rate.isFinite && rate >= 0 && rate <= 100;
    final alternative = _months(_alternative);
    final extra = parseAccountAmount(_extra.text, digits);
    final after = int.tryParse(_after.text.trim());
    LoanCalculatorEstimate? base;
    LoanCalculatorEstimate? compare;
    if (amountValid && rateValid && months != null) {
      base = calculateLoan(
        principalMinor: principal,
        annualRate: rate,
        months: months,
      );
      if (_comparison == _LoanComparison.tenure && alternative != null) {
        compare = calculateLoan(
          principalMinor: principal,
          annualRate: rate,
          months: alternative,
        );
      } else if (_comparison == _LoanComparison.extra &&
          extra != null &&
          extra > 0 &&
          after != null &&
          after >= 1 &&
          after < months) {
        compare = calculateLoan(
          principalMinor: principal,
          annualRate: rate,
          months: months,
          extraMinor: extra,
          afterPayment: after,
        );
      }
    }
    String money(int minor) =>
        formatAccountMoney(minor, digits: digits, currency: code);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return FeaturePage(
      title: 'Loan calculator',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(
                  'Loan amount',
                  _amount,
                  prefix: '$code ',
                  decimal: true,
                  error: _amount.text.isNotEmpty && !amountValid
                      ? 'Enter a valid amount'
                      : null,
                ),
                const SizedBox(height: 12),
                _field(
                  'Annual interest rate',
                  _rate,
                  suffix: '%',
                  decimal: true,
                  error: !rateValid ? 'Enter a rate from 0 to 100' : null,
                ),
                const SizedBox(height: 12),
                _field(
                  'Tenure',
                  _tenure,
                  suffix: _years ? 'years' : 'months',
                  decimal: _years,
                  error: months == null ? 'Enter 1–${_years ? 50 : 600}' : null,
                ),
                const SizedBox(height: 8),
                SegmentedPill<bool>(
                  segments: const [
                    PillSegment(false, 'Months'),
                    PillSegment(true, 'Years'),
                  ],
                  value: _years,
                  onChanged: _changeUnit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          MoneyCard(
            child: base == null
                ? const Text(
                    'Enter loan details to see your estimated payments.',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Estimated monthly EMI',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 4),
                      MoneyAmountText(
                        money(base.monthlyMinor),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Divider(height: 28),
                      _amountRow(
                        context,
                        'Total repayment',
                        money(base.totalMinor),
                      ),
                      const SizedBox(height: 12),
                      _amountRow(
                        context,
                        'Total interest',
                        money(base.interestMinor),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Compare options', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                SegmentedPill<_LoanComparison>(
                  segments: const [
                    PillSegment(_LoanComparison.none, 'None'),
                    PillSegment(_LoanComparison.tenure, 'Tenure'),
                    PillSegment(_LoanComparison.extra, 'Prepay'),
                  ],
                  onChanged: (value) => setState(() => _comparison = value),
                  value: _comparison,
                ),
                if (_comparison == _LoanComparison.tenure) ...[
                  const SizedBox(height: 12),
                  _field(
                    'Alternative tenure',
                    _alternative,
                    suffix: _years ? 'years' : 'months',
                    decimal: _years,
                    error: alternative == null
                        ? 'Enter 1–${_years ? 50 : 600}'
                        : null,
                  ),
                ],
                if (_comparison == _LoanComparison.extra) ...[
                  const SizedBox(height: 12),
                  _field(
                    'Extra principal payment',
                    _extra,
                    prefix: '$code ',
                    decimal: true,
                    error:
                        _extra.text.isNotEmpty && (extra == null || extra <= 0)
                        ? 'Enter a positive amount'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  _field(
                    'After EMI number',
                    _after,
                    error:
                        months != null &&
                            (after == null || after < 1 || after >= months)
                        ? 'Choose an EMI before the final payment'
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'One extra payment; regular EMI stays the same.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
                if (base != null && compare != null) ...[
                  const Divider(height: 28),
                  Row(
                    children: [
                      const Expanded(child: SizedBox()),
                      Expanded(
                        child: Text(
                          'Original',
                          textAlign: TextAlign.end,
                          style: TextStyle(color: muted),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Alternative', textAlign: TextAlign.end),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _compareRow(
                    context,
                    'EMI',
                    money(base.monthlyMinor),
                    money(compare.monthlyMinor),
                  ),
                  _compareRow(
                    context,
                    'Interest',
                    money(base.interestMinor),
                    money(compare.interestMinor),
                  ),
                  _compareRow(
                    context,
                    'Repayment',
                    money(base.totalMinor),
                    money(compare.totalMinor),
                  ),
                  _compareRow(
                    context,
                    'Payments',
                    '${base.paymentCount}',
                    '${compare.paymentCount}',
                  ),
                  const Divider(height: 24),
                  if (_comparison == _LoanComparison.extra)
                    _amountRow(
                      context,
                      'Extra principal applied',
                      money(compare.extraMinor),
                    ),
                  if (_comparison == _LoanComparison.extra)
                    const SizedBox(height: 8),
                  _amountRow(
                    context,
                    base.interestMinor >= compare.interestMinor
                        ? 'Interest saved'
                        : 'Extra interest',
                    money((base.interestMinor - compare.interestMinor).abs()),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Estimates assume a fixed annual rate on the remaining principal, '
            'monthly payments, and no fees or penalties. Amounts are rounded '
            'for display; lender schedules may differ. Nothing is added to your accounts.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? prefix,
    String? suffix,
    bool decimal = false,
    String? error,
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    decoration: InputDecoration(
      labelText: label,
      prefixText: prefix,
      suffixText: suffix,
      errorText: error,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _amountRow(BuildContext context, String label, String amount) => Row(
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Expanded(
        child: MoneyAmountText(
          amount,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );

  Widget _compareRow(
    BuildContext context,
    String label,
    String first,
    String second,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        Expanded(child: MoneyAmountText(first, textAlign: TextAlign.end)),
        const SizedBox(width: 8),
        Expanded(
          child: MoneyAmountText(
            second,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
