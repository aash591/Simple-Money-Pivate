import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/account.dart';
import '../../../domain/savings_planner.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';

enum _SavingsMode { deadline, contribution, work }

class SavingsPlannerScreen extends StatefulWidget {
  const SavingsPlannerScreen({super.key, this.today});

  /// Optional fixed planning date for deterministic UI tests.
  final DateTime? today;

  @override
  State<SavingsPlannerScreen> createState() => _SavingsPlannerScreenState();
}

class _SavingsPlannerScreenState extends State<SavingsPlannerScreen> {
  final _target = TextEditingController();
  final _saved = TextEditingController();
  final _contribution = TextEditingController();
  final _hourly = TextEditingController();
  _SavingsMode _mode = _SavingsMode.deadline;
  SavingsFrequency _frequency = SavingsFrequency.monthly;

  DateTime get _today => widget.today ?? DateTime.now();

  late DateTime _deadline = DateTime(
    _today.year,
    _today.month,
    _today.day + 30,
  );

  @override
  void dispose() {
    for (final controller in [_target, _saved, _contribution, _hourly]) {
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
    final hourly = parseAccountAmount(_hourly.text, digits);
    bool validPositive(int? value) =>
        value != null && value > 0 && value <= maxSavingsMinor;
    final targetValid = validPositive(target);
    final savedValid = saved != null && saved >= 0 && saved <= maxSavingsMinor;
    final contributionValid = validPositive(contribution);
    final hourlyValid = validPositive(hourly);
    final dateValid = !savingsDate(_deadline).isBefore(savingsDate(_today));
    final goal = targetValid && savedValid
        ? SavingsGoal(goalMinor: target!, savedMinor: saved)
        : null;
    String money(int amount) =>
        formatAccountMoney(amount, digits: digits, currency: code);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return FeaturePage(
      title: 'Savings planner',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          SegmentedPill<_SavingsMode>(
            segments: const [
              PillSegment(_SavingsMode.deadline, 'Deadline'),
              PillSegment(_SavingsMode.contribution, 'Save rate'),
              PillSegment(_SavingsMode.work, 'Work time'),
            ],
            value: _mode,
            onChanged: (mode) {
              FocusScope.of(context).unfocus();
              setState(() => _mode = mode);
            },
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(
                  _mode == _SavingsMode.work
                      ? 'Purchase amount'
                      : 'Savings goal',
                  _target,
                  code,
                  digits,
                  error: _target.text.isNotEmpty && !targetValid
                      ? 'Enter a positive amount'
                      : null,
                ),
                const SizedBox(height: 12),
                _field(
                  'Saved already (optional)',
                  _saved,
                  code,
                  digits,
                  error: !savedValid ? 'Enter zero or more' : null,
                ),
                const SizedBox(height: 14),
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
                ] else
                  _field(
                    'Take-home hourly pay',
                    _hourly,
                    code,
                    digits,
                    error: _hourly.text.isNotEmpty && !hourlyValid
                        ? 'Enter a positive amount'
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: goal == null
                ? Text(
                    _mode == _SavingsMode.work
                        ? 'Enter a purchase amount and take-home hourly pay.'
                        : 'Enter your goal to start planning.',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        goal.reached ? 'Goal reached' : 'Remaining to save',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 4),
                      MoneyAmountText(
                        money(goal.remainingMinor),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          minHeight: 7,
                          value: goal.progress,
                          semanticsLabel: 'Goal progress',
                          semanticsValue: '${(goal.progress * 100).floor()}%',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${(goal.progress * 100).floor()}% saved',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (_mode == _SavingsMode.work) ...[
                        const Divider(height: 28),
                        if (hourlyValid)
                          ..._workRows(goal, hourly!, theme)
                        else
                          const Text(
                            'Enter your hourly pay to estimate paid work time.',
                          ),
                      ] else if (!goal.reached) ...[
                        const Divider(height: 28),
                        if (_mode == _SavingsMode.deadline)
                          if (dateValid)
                            ..._deadlineRows(goal, money, theme)
                          else
                            const Text('Choose a valid target date.')
                        else if (contributionValid)
                          ..._contributionRows(
                            goal,
                            contribution!,
                            money,
                            theme,
                          )
                        else
                          const Text(
                            'Enter a planned contribution to see your target date.',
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
            _SavingsMode.work =>
              'Work time assumes all take-home hourly earnings can go towards '
                  'this purchase; living costs are not included. Time is rounded up to the minute.',
          }, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 6),
          Text(
            'Estimates only. No interest is assumed and nothing is added to your accounts.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  List<Widget> _deadlineRows(
    SavingsGoal goal,
    String Function(int) money,
    ThemeData theme,
  ) {
    final estimate = estimateSavingsByDate(
      goal: goal,
      today: _today,
      deadline: _deadline,
    );
    if (estimate.daysLeft == 0) {
      return [const Text('Due today. Save the remaining amount today.')];
    }
    return [
      Text(
        '${estimate.daysLeft} ${estimate.daysLeft == 1 ? 'day' : 'days'} left',
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      _row(
        'Daily',
        MoneyAmountText(money(estimate.dailyMinor), textAlign: TextAlign.end),
        detail: _depositCount(estimate.dailyDeposits),
      ),
      _row(
        'Weekly',
        MoneyAmountText(money(estimate.weeklyMinor), textAlign: TextAlign.end),
        detail: _depositCount(estimate.weeklyDeposits),
      ),
      _row(
        'Monthly',
        MoneyAmountText(money(estimate.monthlyMinor), textAlign: TextAlign.end),
        detail: _depositCount(estimate.monthlyDeposits),
      ),
    ];
  }

  List<Widget> _contributionRows(
    SavingsGoal goal,
    int contribution,
    String Function(int) money,
    ThemeData theme,
  ) {
    final estimate = estimateSavingsWithContribution(
      goal: goal,
      contributionMinor: contribution,
      frequency: _frequency,
      today: _today,
    );
    return [
      const Text('Estimated completion'),
      const SizedBox(height: 4),
      Text(
        estimate.completionDate == null
            ? 'Over 100 years'
            : DateFormat('d MMM yyyy').format(estimate.completionDate!),
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _row(
        'Contributions needed',
        Text(
          NumberFormat.decimalPattern().format(estimate.deposits),
          textAlign: TextAlign.end,
        ),
      ),
      if (estimate.lastDepositMinor < contribution)
        _row(
          'Final contribution',
          MoneyAmountText(
            money(estimate.lastDepositMinor),
            textAlign: TextAlign.end,
          ),
        ),
    ];
  }

  List<Widget> _workRows(SavingsGoal goal, int hourly, ThemeData theme) {
    final estimate = estimateSavingsWorkTime(
      goal: goal,
      netHourlyMinor: hourly,
    );
    return [
      const Text('Paid work for this purchase'),
      const SizedBox(height: 4),
      Text(
        _workTime(estimate.totalMinutes),
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      if (goal.savedMinor > 0)
        _row(
          'Work still needed',
          Text(_workTime(estimate.remainingMinutes), textAlign: TextAlign.end),
        ),
    ];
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
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: digits > 0),
    decoration: InputDecoration(
      labelText: label,
      prefixText: '$code ',
      errorText: error,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _row(String label, Widget value, {String? detail}) => Padding(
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
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
