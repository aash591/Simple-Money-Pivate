import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../domain/salary_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../theme/sheet_colors.dart';

class SalaryCalculatorScreen extends StatefulWidget {
  const SalaryCalculatorScreen({super.key});

  @override
  State<SalaryCalculatorScreen> createState() => _SalaryCalculatorScreenState();
}

class _SalaryCalculatorScreenState extends State<SalaryCalculatorScreen> {
  final _pay = TextEditingController();
  final _days = TextEditingController(text: '5');
  final _hours = TextEditingController(text: '8');
  final _weeks = TextEditingController(text: '52');
  final _overtime = TextEditingController();
  final _multiplier = TextEditingController(text: '1.5');
  final _deductions = TextEditingController();
  SalaryBasis _basis = SalaryBasis.monthly;
  bool _showWeeks = false;
  bool _showAdjustments = false;

  @override
  void dispose() {
    for (final controller in [
      _pay,
      _days,
      _hours,
      _weeks,
      _overtime,
      _multiplier,
      _deductions,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = MainCurrencyScope.maybeOf(context);
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    String money(int minor) =>
        formatAccountMoney(minor, digits: digits, currency: code);
    final theme = Theme.of(context);
    final pay = _pay.text.trim().isEmpty
        ? null
        : parseAccountAmount(_pay.text, digits);
    final days = salaryQuantity(_days.text);
    final hours = salaryQuantity(_hours.text);
    final weeks = salaryQuantity(_weeks.text);
    final ot = _overtime.text.trim().isEmpty
        ? 0
        : salaryQuantity(_overtime.text);
    final multiplier = ot == 0 ? 150 : salaryQuantity(_multiplier.text);
    final deductions = _deductions.text.trim().isEmpty
        ? 0
        : parseAccountAmount(_deductions.text, digits);
    final regular =
        pay == null || days == null || hours == null || weeks == null
        ? null
        : SalaryEstimate.calculate(
            pay: pay,
            basis: _basis,
            daysPerWeek: days,
            hoursPerDay: hours,
            weeksPerYear: weeks,
          );
    final adjusted =
        regular == null ||
            ot == null ||
            multiplier == null ||
            deductions == null
        ? null
        : SalaryEstimate.calculate(
            pay: pay!,
            basis: _basis,
            daysPerWeek: days!,
            hoursPerDay: hours!,
            weeksPerYear: weeks!,
            overtimeHoursPerWeek: ot,
            overtimeMultiplier: multiplier,
            monthlyDeductions: deductions,
          );
    final invalidPay = _pay.text.isNotEmpty && (pay == null || pay < 0);
    bool outside(int? value, int maximum) =>
        value == null || value <= 0 || value > maximum;
    return FeaturePage(
      title: 'Salary calculator',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'How much do you earn?',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<SalaryBasis>(
                  initialValue: _basis,
                  isExpanded: true,
                  decoration: _decoration(context, label: 'Pay period'),
                  items: SalaryBasis.values
                      .map(
                        (basis) => DropdownMenuItem(
                          value: basis,
                          child: Text(basis.label),
                        ),
                      )
                      .toList(),
                  onChanged: (basis) {
                    if (basis != null) setState(() => _basis = basis);
                  },
                ),
                const SizedBox(height: 12),
                _field(
                  context,
                  _pay,
                  'Gross pay',
                  'salary-pay',
                  suffix: code,
                  error: invalidPay ? 'Enter a valid amount' : null,
                ),
                const SizedBox(height: 18),
                Text('Paid work schedule', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                _pair(
                  _field(
                    context,
                    _days,
                    'Days/week',
                    'salary-days',
                    error: outside(days, 700) ? 'Use 0–7 days' : null,
                  ),
                  _field(
                    context,
                    _hours,
                    'Hours/day',
                    'salary-hours',
                    error: outside(hours, 2400) ? 'Use 0–24 hours' : null,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showWeeks = !_showWeeks),
                    icon: Icon(
                      _showWeeks ? Icons.expand_less : Icons.expand_more,
                    ),
                    label: Text('Paid weeks/year: ${_weeks.text}'),
                  ),
                ),
                if (_showWeeks) ...[
                  _field(
                    context,
                    _weeks,
                    'Paid weeks/year',
                    'salary-weeks',
                    error: outside(weeks, 5300) ? 'Use 1–53 weeks' : null,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Exclude unpaid weeks off.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            featured: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Regular gross pay', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (regular == null)
                  Text(
                    'Enter gross pay and a valid paid work schedule.',
                    style: theme.textTheme.bodyMedium,
                  )
                else ...[
                  Text(
                    _basis == SalaryBasis.monthly
                        ? 'Per hour'
                        : 'Average monthly',
                    style: theme.textTheme.bodyMedium,
                  ),
                  MoneyAmountText(
                    money(
                      _basis == SalaryBasis.monthly
                          ? regular.hourly
                          : regular.monthly,
                    ),
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_basis != SalaryBasis.hourly &&
                      _basis != SalaryBasis.monthly)
                    _amountRow(context, 'Per hour', money(regular.hourly)),
                  _amountRow(context, 'Per working day', money(regular.daily)),
                  if (_basis != SalaryBasis.weekly)
                    _amountRow(context, 'Per paid week', money(regular.weekly)),
                  if (_basis != SalaryBasis.annual)
                    _amountRow(context, 'Per year', money(regular.annual)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _showAdjustments = !_showAdjustments),
                  icon: Icon(_showAdjustments ? Icons.expand_less : Icons.add),
                  label: Text(
                    _showAdjustments
                        ? 'Overtime & deductions'
                        : 'Add overtime or deductions',
                  ),
                ),
                if (_showAdjustments) ...[
                  const SizedBox(height: 8),
                  _pair(
                    _field(
                      context,
                      _overtime,
                      'Overtime hours/week',
                      'salary-ot',
                      error: ot == null || ot > 16800 ? 'Invalid hours' : null,
                    ),
                    _field(
                      context,
                      _multiplier,
                      'Overtime rate',
                      'salary-multiplier',
                      suffix: '×',
                      error: ot != 0 && (multiplier == null || multiplier <= 0)
                          ? 'Use a rate above 0'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _field(
                    context,
                    _deductions,
                    'Monthly deductions',
                    'salary-deductions',
                    suffix: code,
                    error: deductions == null || deductions < 0
                        ? 'Enter a valid amount'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '1.5× means time and a half. Enter the deductions from your payslip.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (_showAdjustments &&
              regular != null &&
              (ot != 0 || deductions != 0)) ...[
            const SizedBox(height: 16),
            MoneyCard(
              featured: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Adjusted earnings', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (adjusted == null)
                    Text(
                      'Check overtime hours, pay multiplier and deductions.',
                      style: theme.textTheme.bodyMedium,
                    )
                  else ...[
                    Text(
                      'Monthly take-home estimate',
                      style: theme.textTheme.bodyMedium,
                    ),
                    MoneyAmountText(
                      money(adjusted.netMonthly),
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (adjusted.netMonthly < 0)
                      const Text(
                        'Monthly deductions exceed estimated gross pay.',
                      ),
                    const SizedBox(height: 14),
                    if (ot != 0)
                      _amountRow(
                        context,
                        'Monthly overtime',
                        money(adjusted.overtimeMonthly),
                      ),
                    if (deductions != 0)
                      _amountRow(
                        context,
                        'Monthly deductions',
                        money(deductions!),
                      ),
                    if (ot != 0)
                      _amountRow(
                        context,
                        'Monthly before deductions',
                        money(adjusted.grossMonthly),
                      ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Estimates based on your schedule. Taxes and benefits are not calculated.',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 270 ||
          MediaQuery.textScalerOf(context).scale(14) > 18) {
        return Column(children: [a, const SizedBox(height: 12), b]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 12),
          Expanded(child: b),
        ],
      );
    },
  );

  Widget _field(
    BuildContext context,
    TextEditingController controller,
    String label,
    String id, {
    String? suffix,
    String? error,
  }) => TextField(
    key: ValueKey(id),
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.done,
    inputFormatters: [LengthLimitingTextInputFormatter(15)],
    decoration: _decoration(
      context,
      label: label,
      suffix: suffix,
      error: error,
    ).copyWith(hintText: '0'),
    onChanged: (_) => setState(() {}),
  );

  InputDecoration _decoration(
    BuildContext context, {
    required String label,
    String? suffix,
    String? error,
  }) {
    final colors = SheetColors.of(context);
    OutlineInputBorder border(Color c, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: width),
        );
    return InputDecoration(
      labelText: label,
      suffixText: suffix,
      errorText: error,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      isDense: true,
      filled: true,
      fillColor: colors.card,
      contentPadding: const EdgeInsets.fromLTRB(12, 15, 12, 14),
      border: border(colors.outline),
      enabledBorder: border(colors.outline),
      focusedBorder: border(colors.primary, 1.5),
    );
  }

  Widget _amountRow(BuildContext context, String label, String amount) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 10),
            Expanded(
              child: MoneyAmountText(
                amount,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}
