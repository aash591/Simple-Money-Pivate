import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/loan_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/app_form_controls.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/tool_result_value.dart';
import '../../components/segmented_pill.dart';

/// Monthly payment and total borrowing cost, without comparison controls.
class LoanCalculatorScreen extends StatelessWidget {
  const LoanCalculatorScreen({super.key});

  @override
  Widget build(BuildContext context) => const _LoanEditor(prepayment: false);
}

/// Effect of a single planned extra principal payment on a fixed-rate loan.
class LoanPrepaymentScreen extends StatelessWidget {
  const LoanPrepaymentScreen({super.key});

  @override
  Widget build(BuildContext context) => const _LoanEditor(prepayment: true);
}

class _LoanEditor extends StatefulWidget {
  const _LoanEditor({required this.prepayment});
  final bool prepayment;

  @override
  State<_LoanEditor> createState() => _LoanEditorState();
}

class _LoanEditorState extends State<_LoanEditor> {
  final _amount = TextEditingController();
  final _rate = TextEditingController(text: '10');
  final _duration = TextEditingController(text: '24');
  final _extra = TextEditingController();
  final _after = TextEditingController(text: '1');
  bool _years = false;
  LoanInterestMethod _method = LoanInterestMethod.reducingBalance;

  @override
  void dispose() {
    for (final controller in [_amount, _rate, _duration, _extra, _after]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _months() {
    final value = double.tryParse(_duration.text.trim());
    if (value == null || !value.isFinite || value <= 0) return null;
    final months = value * (_years ? 12 : 1);
    if (months < .99999 || months > 600.00001) return null;
    final rounded = months.round();
    return (months - rounded).abs() <= .00001 ? rounded : null;
  }

  void _changeUnit(bool years) {
    if (_years == years) return;
    FocusScope.of(context).unfocus();
    setState(() {
      final months = _months();
      if (months == null) {
        _duration.clear();
      } else if (years) {
        _duration.text = (months / 12)
            .toStringAsFixed(6)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
      } else {
        _duration.text = months.toString();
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
    final months = _months();
    final amountValid =
        principal != null && principal > 0 && principal <= 1000000000000;
    final rateValid = rate != null && rate.isFinite && rate >= 0 && rate <= 100;
    final extra = parseAccountAmount(_extra.text, digits);
    final after = int.tryParse(_after.text.trim());
    final validAfter =
        months != null && after != null && after >= 1 && after < months;
    LoanCalculatorEstimate? base;
    LoanCalculatorEstimate? revised;
    if (amountValid && rateValid && months != null) {
      base = calculateLoan(
        principalMinor: principal,
        annualRate: rate,
        months: months,
        method: _method,
      );
      if (widget.prepayment && extra != null && extra > 0 && validAfter) {
        revised = calculateLoan(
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
      title: widget.prepayment ? 'Loan prepayment' : 'EMI calculator',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.prepayment) ...[
                  AppChoiceField<LoanInterestMethod>(
                    label: 'Interest calculation',
                    value: _method,
                    items: const [
                      ChoiceItem(
                        value: LoanInterestMethod.reducingBalance,
                        label: 'Reducing balance',
                        subtitle: 'Interest on remaining principal',
                        icon: Icon(Icons.trending_down_rounded),
                      ),
                      ChoiceItem(
                        value: LoanInterestMethod.flatRate,
                        label: 'Flat rate',
                        subtitle: 'Interest on original loan amount',
                        icon: Icon(Icons.horizontal_rule_rounded),
                      ),
                    ],
                    onChanged: (method) => setState(() => _method = method),
                  ),
                  const SizedBox(height: 12),
                ],
                _field(
                  'Loan amount',
                  _amount,
                  prefix: '$code ',
                  decimal: digits > 0,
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
                  'Duration',
                  _duration,
                  suffix: _years ? 'years' : 'months',
                  decimal: _years,
                  error: months == null
                      ? 'Use a whole number of months (1–600)'
                      : null,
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
                if (widget.prepayment) ...[
                  const Divider(height: 28),
                  _field(
                    'Extra principal payment',
                    _extra,
                    prefix: '$code ',
                    decimal: digits > 0,
                    error:
                        _extra.text.isNotEmpty && (extra == null || extra <= 0)
                        ? 'Enter a positive amount'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  _field(
                    'After EMI number',
                    _after,
                    error: months != null && !validAfter
                        ? 'Choose an EMI before the final payment'
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'One extra payment toward principal. Regular EMI stays the same.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: widget.prepayment
                ? _prepaymentResult(context, base, revised, extra, money)
                : _emiResult(context, base, money),
          ),
          const SizedBox(height: 16),
          Text(
            widget.prepayment
                ? 'Fixed rate, monthly reducing-balance loan. The extra payment is applied after the chosen EMI and limited to the outstanding principal. Fees and penalties are not included.'
                : _method == LoanInterestMethod.flatRate
                ? 'Flat annual rate on the original loan amount for the entire term. Monthly payments include principal and interest; fees are excluded. Flat rates are not directly comparable with reducing-balance rates.'
                : 'Fixed annual rate on the remaining principal, monthly payments, no fees or penalties. Rounded estimates; lender schedules may differ.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 6),
          Text(
            'Nothing is added to your accounts.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  Widget _emiResult(
    BuildContext context,
    LoanCalculatorEstimate? base,
    String Function(int) money,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _moneyHero(
        context,
        'Estimated monthly EMI',
        toolMoney(base?.monthlyMinor, money),
      ),
      const Divider(height: 28),
      _amountRow('Total interest', toolMoney(base?.interestMinor, money)),
      const SizedBox(height: 10),
      _amountRow('Total repayment', toolMoney(base?.totalMinor, money)),
    ],
  );

  Widget _prepaymentResult(
    BuildContext context,
    LoanCalculatorEstimate? base,
    LoanCalculatorEstimate? revised,
    int? extra,
    String Function(int) money,
  ) {
    final timeSaved = base == null || revised == null
        ? null
        : base.paymentCount - revised.paymentCount;
    final interestSaved = base == null || revised == null
        ? null
        : base.interestMinor - revised.interestMinor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _moneyHero(context, 'Interest saved', toolMoney(interestSaved, money)),
        const SizedBox(height: 6),
        toolResultText(
          context,
          timeSaved == null
              ? null
              : timeSaved == 0
              ? 'Same number of monthly payments'
              : 'Pay off $timeSaved ${timeSaved == 1 ? 'month' : 'months'} sooner',
          placeholder: 'Pay off 00 months sooner',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Divider(height: 28),
        _amountRow(
          'Monthly EMI (unchanged)',
          toolMoney(base?.monthlyMinor, money),
        ),
        const SizedBox(height: 10),
        _amountRow('Original interest', toolMoney(base?.interestMinor, money)),
        const SizedBox(height: 10),
        _amountRow(
          'Interest after prepayment',
          toolMoney(revised?.interestMinor, money),
        ),
        const SizedBox(height: 10),
        _textRow(
          'Revised repayment period',
          revised == null ? null : '${revised.paymentCount} months',
          placeholder: '00 months',
        ),
        if (revised != null && extra != null && revised.extraMinor < extra) ...[
          const SizedBox(height: 10),
          _amountRow('Extra principal applied', money(revised.extraMinor)),
        ],
      ],
    );
  }

  Widget _moneyHero(BuildContext context, String label, String? amount) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          toolResultMoney(
            context,
            amount,
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 2,
          ),
        ],
      );

  Widget _field(
    String label,
    TextEditingController controller, {
    String? prefix,
    String? suffix,
    bool decimal = false,
    String? error,
  }) => appFormField(
    context,
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    decoration: InputDecoration(
      labelText: label,
      hintText: '0',
      prefixText: prefix,
      suffixText: suffix,
      errorText: error,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _amountRow(String label, String? amount) => _row(
    label,
    toolResultMoney(
      context,
      amount,
      textAlign: TextAlign.end,
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
  );

  Widget _textRow(String label, String? value, {String placeholder = '00'}) =>
      _row(
        label,
        toolResultText(
          context,
          value,
          placeholder: placeholder,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      );

  Widget _row(String label, Widget value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Expanded(child: value),
    ],
  );
}
