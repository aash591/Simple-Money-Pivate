import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/account.dart';
import '../../../domain/savings_planner.dart';
import '../../../domain/salary_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/app_form_controls.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/tool_result_value.dart';
import '../../components/segmented_pill.dart';

enum _SavingsMode { deadline, contribution, work }

/// Finds how much a person needs to save before a specific date.
class SavingsPlannerScreen extends StatelessWidget {
  const SavingsPlannerScreen({super.key, this.today});
  final DateTime? today;

  @override
  Widget build(BuildContext context) =>
      _SavingsEditor(mode: _SavingsMode.deadline, today: today);
}

/// Finds the completion date for a recurring savings contribution.
class SavingsTimelineScreen extends StatelessWidget {
  const SavingsTimelineScreen({super.key, this.today});
  final DateTime? today;

  @override
  Widget build(BuildContext context) =>
      _SavingsEditor(mode: _SavingsMode.contribution, today: today);
}

/// Estimates paid work time, without mixing it with date-based savings.
class WorkTimeToAffordScreen extends StatelessWidget {
  const WorkTimeToAffordScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SavingsEditor(mode: _SavingsMode.work);
}

class _SavingsEditor extends StatefulWidget {
  const _SavingsEditor({required this.mode, this.today});
  final _SavingsMode mode;
  final DateTime? today;

  @override
  State<_SavingsEditor> createState() => _SavingsEditorState();
}

class _SavingsEditorState extends State<_SavingsEditor> {
  final _target = TextEditingController();
  final _saved = TextEditingController();
  final _contribution = TextEditingController();
  final _pay = TextEditingController();
  final _days = TextEditingController(text: '5');
  final _hours = TextEditingController(text: '8');
  final _weeks = TextEditingController(text: '52');
  SalaryBasis _payBasis = SalaryBasis.monthly;
  bool _showWeeks = false;
  _SavingsMode get _mode => widget.mode;
  SavingsFrequency _frequency = SavingsFrequency.monthly;

  DateTime get _today => widget.today ?? DateTime.now();

  late DateTime _deadline = DateTime(
    _today.year,
    _today.month,
    _today.day + 30,
  );

  @override
  void dispose() {
    for (final controller in [
      _target,
      _saved,
      _contribution,
      _pay,
      _days,
      _hours,
      _weeks,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final picked = await showDatePickerSheet(context, initialDate: _deadline);
    if (picked != null && mounted) setState(() => _deadline = picked);
  }

  @override
  Widget build(BuildContext context) {
    final currency = MainCurrencyScope.maybeOf(context);
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    final target = parseAccountAmount(_target.text, digits);
    final saved = parseAccountAmount(_saved.text, digits);
    final contribution = parseAccountAmount(_contribution.text, digits);
    final pay = parseAccountAmount(_pay.text, digits);
    bool validPositive(int? value) =>
        value != null && value > 0 && value <= maxSavingsMinor;
    final targetValid = validPositive(target);
    final savedValid = saved != null && saved >= 0 && saved <= maxSavingsMinor;
    final contributionValid = validPositive(contribution);
    final payValid = validPositive(pay);
    final days = salaryQuantity(_days.text);
    final hours = salaryQuantity(_hours.text);
    final weeks = salaryQuantity(_weeks.text);
    final workRate = _mode == _SavingsMode.work && payValid
        ? WorkPayRate.calculate(
            pay: pay,
            basis: _payBasis,
            daysPerWeek: days,
            hoursPerDay: hours,
            weeksPerYear: weeks,
          )
        : null;
    final dateValid = !savingsDate(_deadline).isBefore(savingsDate(_today));
    final goal = targetValid && savedValid
        ? SavingsGoal(goalMinor: target!, savedMinor: saved)
        : null;
    String money(int amount) =>
        formatAccountMoney(amount, digits: digits, currency: code);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return FeaturePage(
      title: switch (_mode) {
        _SavingsMode.deadline => 'Save by a date',
        _SavingsMode.contribution => 'Savings timeline',
        _SavingsMode.work => 'Work time to afford',
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(
                  _mode == _SavingsMode.work
                      ? 'Purchase price'
                      : 'Savings goal',
                  _target,
                  code,
                  digits,
                  error: _target.text.isNotEmpty && !targetValid
                      ? 'Enter a positive amount'
                      : null,
                ),
                const SizedBox(height: 12),
                if (_mode != _SavingsMode.work) ...[
                  _field(
                    'Saved already (optional)',
                    _saved,
                    code,
                    digits,
                    error: !savedValid ? 'Enter zero or more' : null,
                  ),
                  const SizedBox(height: 14),
                ],
                if (_mode == _SavingsMode.deadline)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: _pickDate,
                        borderRadius: BorderRadius.circular(12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Target date',
                                    style: TextStyle(color: muted),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat('d MMM yyyy').format(_deadline),
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                      if (!dateValid)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Choose today or a future date.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  )
                else if (_mode == _SavingsMode.contribution) ...[
                  _field(
                    'Planned contribution',
                    _contribution,
                    code,
                    digits,
                    error: _contribution.text.isNotEmpty && !contributionValid
                        ? 'Enter a positive amount'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  SegmentedPill<SavingsFrequency>(
                    segments: [
                      for (final frequency in SavingsFrequency.values)
                        PillSegment(frequency, frequency.label),
                    ],
                    value: _frequency,
                    onChanged: (frequency) {
                      FocusScope.of(context).unfocus();
                      setState(() => _frequency = frequency);
                    },
                  ),
                ] else ...[
                  AppChoiceField<SalaryBasis>(
                    label: 'Pay period',
                    value: _payBasis,
                    items: [
                      for (final basis in [
                        SalaryBasis.monthly,
                        SalaryBasis.hourly,
                        SalaryBasis.daily,
                        SalaryBasis.weekly,
                        SalaryBasis.fortnightly,
                        SalaryBasis.twiceMonthly,
                        SalaryBasis.fourWeekly,
                        SalaryBasis.annual,
                      ])
                        ChoiceItem(
                          value: basis,
                          label: basis.label,
                          icon: const Icon(Icons.calendar_today_rounded),
                        ),
                    ],
                    onChanged: (basis) => setState(() => _payBasis = basis),
                  ),
                  const SizedBox(height: 12),
                  _field(
                    _payBasis.payLabel,
                    _pay,
                    code,
                    digits,
                    error: _pay.text.isNotEmpty && !payValid
                        ? 'Enter a positive amount'
                        : null,
                  ),
                  if (_payBasis.needsHours) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Typical work schedule',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final dayField = _scheduleField(
                          'Days/week',
                          _days,
                          700,
                        );
                        final hourField = _scheduleField(
                          'Paid hours/day',
                          _hours,
                          2400,
                        );
                        if (!_payBasis.needsDays) return hourField;
                        if (constraints.maxWidth < 270 ||
                            MediaQuery.textScalerOf(context).scale(14) > 18) {
                          return Column(
                            children: [
                              dayField,
                              const SizedBox(height: 12),
                              hourField,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: dayField),
                            const SizedBox(width: 12),
                            Expanded(child: hourField),
                          ],
                        );
                      },
                    ),
                    if (_payBasis.needsWeeks) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () =>
                              setState(() => _showWeeks = !_showWeeks),
                          icon: Icon(
                            _showWeeks ? Icons.expand_less : Icons.expand_more,
                          ),
                          label: Text('Working weeks/year: ${_weeks.text}'),
                        ),
                      ),
                      if (_showWeeks) ...[
                        _scheduleField('Working weeks/year', _weeks, 5300),
                        const SizedBox(height: 4),
                        Text(
                          'Exclude weeks off that you do not work.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ],
                  const SizedBox(height: 12),
                  _field(
                    'Already set aside (optional)',
                    _saved,
                    code,
                    digits,
                    error: !savedValid ? 'Enter zero or more' : null,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_mode == _SavingsMode.work)
                  ..._workRows(goal, workRate, hours, money, theme)
                else if (goal?.reached == true) ...[
                  Text('Goal reached', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  const Text('You have already saved enough.'),
                ] else if (_mode == _SavingsMode.deadline) ...[
                  Text('Remaining to save', style: TextStyle(color: muted)),
                  const SizedBox(height: 4),
                  toolResultMoney(
                    context,
                    toolMoney(goal?.remainingMinor, money),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                  ),
                  const Divider(height: 28),
                  ..._deadlineRows(dateValid ? goal : null, money, theme),
                ] else ...[
                  ..._contributionRows(
                    goal,
                    contributionValid ? contribution : null,
                    money,
                    theme,
                  ),
                  _row(
                    'Remaining to save',
                    toolResultMoney(
                      context,
                      toolMoney(goal?.remainingMinor, money),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(switch (_mode) {
            _SavingsMode.deadline =>
              'Estimates start after today (or today if the goal is due today). '
                  'Weekly and calendar-month plans include one final deposit on '
                  'the target date if it falls between regular deposits.',
            _SavingsMode.contribution =>
              'The first contribution is one interval from today. Monthly dates '
                  'keep the same day where possible. The final contribution may be smaller.',
            _SavingsMode.work => 'Work time uses your take-home pay and average paid work schedule. Unpaid breaks and living costs are not included. This is work effort, not a savings deadline; time is rounded up to the minute.',
          }, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 6),
          Text(
            _mode == _SavingsMode.work ? 'Nothing is added to your accounts.' : 'Estimates only. No interest is assumed and nothing is added to your accounts.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  List<Widget> _deadlineRows(
    SavingsGoal? goal,
    String Function(int) money,
    ThemeData theme,
  ) {
    final estimate = goal == null
        ? null
        : estimateSavingsByDate(goal: goal, today: _today, deadline: _deadline);
    if (estimate?.daysLeft == 0) {
      return [const Text('Due today. Save the remaining amount today.')];
    }
    return [
      toolResultText(
        context,
        estimate == null
            ? null
            : '${estimate.daysLeft} ${estimate.daysLeft == 1 ? 'day' : 'days'} left',
        placeholder: '00 days left',
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      _row(
        'Daily',
        toolResultMoney(
          context,
          toolMoney(estimate?.dailyMinor, money),
          textAlign: TextAlign.end,
        ),
        detail: estimate == null
            ? '00 deposits'
            : _depositCount(estimate.dailyDeposits),
        pendingDetail: estimate == null,
      ),
      _row(
        'Weekly',
        toolResultMoney(
          context,
          toolMoney(estimate?.weeklyMinor, money),
          textAlign: TextAlign.end,
        ),
        detail: estimate == null
            ? '00 deposits'
            : _depositCount(estimate.weeklyDeposits),
        pendingDetail: estimate == null,
      ),
      _row(
        'Monthly',
        toolResultMoney(
          context,
          toolMoney(estimate?.monthlyMinor, money),
          textAlign: TextAlign.end,
        ),
        detail: estimate == null
            ? '00 deposits'
            : _depositCount(estimate.monthlyDeposits),
        pendingDetail: estimate == null,
      ),
    ];
  }

  List<Widget> _contributionRows(
    SavingsGoal? goal,
    int? contribution,
    String Function(int) money,
    ThemeData theme,
  ) {
    final estimate = goal == null || contribution == null
        ? null
        : estimateSavingsWithContribution(
            goal: goal,
            contributionMinor: contribution,
            frequency: _frequency,
            today: _today,
          );
    return [
      const Text('Estimated completion'),
      const SizedBox(height: 4),
      toolResultText(
        context,
        estimate == null
            ? null
            : estimate.completionDate == null
            ? 'Over 100 years'
            : DateFormat('d MMM yyyy').format(estimate.completionDate!),
        placeholder: '00 / 00 / 0000',
        style: theme.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _row(
        'Contributions needed',
        toolResultText(
          context,
          estimate == null
              ? null
              : NumberFormat.decimalPattern().format(estimate.deposits),
          textAlign: TextAlign.end,
        ),
      ),
      if (estimate != null &&
          contribution != null &&
          estimate.lastDepositMinor < contribution)
        _row(
          'Final contribution',
          MoneyAmountText(
            money(estimate.lastDepositMinor),
            textAlign: TextAlign.end,
          ),
        ),
    ];
  }

  List<Widget> _workRows(
    SavingsGoal? goal,
    WorkPayRate? rate,
    int? paidHours,
    String Function(int) money,
    ThemeData theme,
  ) {
    final total = goal == null ? null : rate?.minutesFor(goal.goalMinor);
    final remaining = goal == null
        ? null
        : rate?.minutesFor(goal.remainingMinor);
    String? workdays(int? minutes) {
      if (minutes == null || paidHours == null || paidHours <= 0) return null;
      final days = minutes * 100 / (paidHours * 60);
      return days > 0 && days < .01
          ? '<0.01 days'
          : '${NumberFormat('#,##0.##').format(days)} days';
    }

    return [
      const Text('Paid work for this purchase'),
      const SizedBox(height: 4),
      toolResultText(
        context,
        total == null ? null : _workTime(total),
        placeholder: '00 h 00 min',
        style: theme.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      if (_payBasis.needsHours) ...[
        _row(
          'Equivalent workdays',
          toolResultText(
            context,
            workdays(total),
            placeholder: '00 days',
            textAlign: TextAlign.end,
          ),
        ),
        _row(
          'Equivalent hourly pay',
          toolResultMoney(
            context,
            toolMoney(rate?.hourlyMinor, money),
            textAlign: TextAlign.end,
          ),
        ),
      ],
      if ((goal?.savedMinor ?? 0) > 0)
        _row(
          'Work still needed',
          toolResultText(
            context,
            remaining == null ? null : _workTime(remaining),
            placeholder: '00 h 00 min',
            textAlign: TextAlign.end,
          ),
        ),
      if (goal != null && rate != null && total == null)
        Text(
          'This work-time estimate is too large.',
          style: TextStyle(color: theme.colorScheme.error),
        ),
    ];
  }

  Widget _scheduleField(
    String label,
    TextEditingController controller,
    int max,
  ) {
    final value = salaryQuantity(controller.text);
    return appFormField(
      context,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        hintText: '0',
        errorText: value == null || value <= 0 || value > max
            ? 'Use 0-${max ~/ 100} (above zero)'
            : null,
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  String _workTime(int minutes) {
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    final format = NumberFormat.decimalPattern();
    if (hours == 0) return '$rest min';
    if (rest == 0) return '${format.format(hours)} h';
    return '${format.format(hours)} h $rest min';
  }

  String _depositCount(int number) =>
      '${NumberFormat.decimalPattern().format(number)} ${number == 1 ? 'deposit' : 'deposits'}';

  Widget _field(
    String label,
    TextEditingController controller,
    String code,
    int digits, {
    String? error,
  }) => appFormField(
    context,
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: digits > 0),
    decoration: InputDecoration(
      labelText: label,
      hintText: '0',
      prefixText: '$code ',
      errorText: error,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _row(
    String label,
    Widget value, {
    String? detail,
    bool pendingDetail = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              if (detail != null)
                Text(
                  detail,
                  style: toolResultStyle(
                    context,
                    pendingDetail,
                    Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  semanticsLabel: pendingDetail ? 'Not calculated' : null,
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontWeight: FontWeight.w600),
            child: value,
          ),
        ),
      ],
    ),
  );
}
