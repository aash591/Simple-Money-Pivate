import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/repositories/savings_goal_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/currency.dart';
import '../../../domain/saved_savings_goal.dart';
import '../../../state/account_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../../state/pro_controller.dart';
import '../../components/app_form_controls.dart';
import '../../components/app_toast.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/confirmation_alert.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';
import '../../components/settled_progress.dart';
import '../accounts/currency_screen.dart';
import '../pro/pro_screen.dart';

String _money(SavedSavingsGoal goal, int value) =>
    formatAccountMoney(value, currency: goal.currency, digits: goal.digits);
String _date(DateTime day) => DateFormat.yMMMd().format(day);
String _time(SavedSavingsGoal goal, DateTime now) {
  if (!goal.active)
    return goal.status == GoalStatus.completed ? 'Completed' : 'Archived';
  final days = goal.daysLeft(now);
  return days < 0
      ? '${-days} ${-days == 1 ? 'day' : 'days'} overdue'
      : days == 0
      ? 'Due today'
      : '$days ${days == 1 ? 'day' : 'days'} left';
}

String _source(SavedSavingsGoal goal) => switch (goal.linkState) {
  GoalLinkState.manual => 'Manual saving',
  GoalLinkState.available => goal.accountLabel ?? 'Linked account',
  GoalLinkState.historic => goal.accountLabel ?? 'Previously linked account',
  GoalLinkState.unavailable => 'Linked account unavailable',
  GoalLinkState.conflict => 'Account linked to another goal',
};

class SavingsGoalsScreen extends StatefulWidget {
  const SavingsGoalsScreen({
    super.key,
    required this.accounts,
    required this.repository,
    this.now,
  });
  final AccountStore accounts;
  final SavingsGoalRepository repository;
  final DateTime? now;
  @override
  State<SavingsGoalsScreen> createState() => _SavingsGoalsScreenState();
}

class _SavingsGoalsScreenState extends State<SavingsGoalsScreen> {
  final _pro = ProController.instance;
  late Future<List<SavedSavingsGoal>> _goals = widget.repository.load();
  Timer? _reloadTimer;
  DateTime get now => widget.now ?? DateTime.now();
  void _reload() {
    if (mounted)
      setState(() {
        _goals = widget.repository.load();
      });
  }

  void _changed() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 100), _reload);
  }

  @override
  void initState() {
    super.initState();
    widget.accounts.addListener(_changed);
    _pro.addListener(_changed);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    widget.accounts.removeListener(_changed);
    _pro.removeListener(_changed);
    super.dispose();
  }

  Future<void> _create(List<SavedSavingsGoal> existing) async {
    if (!_pro.featuresUnlocked) {
      await Navigator.of(context).push(FeatureRoute<void>(const ProScreen()));
      return;
    }
    await Navigator.of(context).push(
      FeatureRoute<void>(
        _GoalEditor(
          accounts: widget.accounts,
          repository: widget.repository,
          allGoals: existing,
          now: now,
        ),
      ),
    );
    _reload();
  }

  Future<void> _open(SavedSavingsGoal goal) async {
    await Navigator.of(context).push(
      FeatureRoute<void>(
        _GoalDetails(
          accounts: widget.accounts,
          repository: widget.repository,
          id: goal.id,
          now: now,
        ),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'Savings goals',
    child: FutureBuilder<List<SavedSavingsGoal>>(
      future: _goals,
      builder: (context, snapshot) {
        final goals = snapshot.data;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (snapshot.hasError)
              MoneyCard(
                child: Column(
                  children: [
                    const Text('Could not load savings goals.'),
                    TextButton(
                      onPressed: _reload,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              )
            else if (goals == null)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_pro.featuresUnlocked)
                FilledButton.icon(
                  onPressed: () => _create(goals),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New goal'),
                )
              else
                MoneyCard(
                  featured: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Save toward what matters',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'Pro creates persistent goals with exact contributions to help reach a deadline. Existing goals and records remain available.',
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () => _create(goals),
                        child: const Text('Explore Pro'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              if (goals.isEmpty)
                const MoneyCard(
                  child: Text(
                    'No savings goals yet. Track an amount manually or link an existing savings account. No money moves.',
                  ),
                )
              else ...[
                if (goals.any((g) => g.active)) ...[
                  Text(
                    'Active',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final g in goals.where((g) => g.active)) ...[
                    _GoalCard(goal: g, now: now, onTap: () => _open(g)),
                    const SizedBox(height: 10),
                  ],
                ],
                if (goals.any((g) => !g.active)) ...[
                  Text(
                    'Completed & archived',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final g in goals.where((g) => !g.active)) ...[
                    _GoalCard(goal: g, now: now, onTap: () => _open(g)),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
              Text(
                'Goals only track your plan. Manually earmarked amounts do not reserve or transfer money. A linked account can fund only one active goal.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({required this.goal, required this.now, this.onTap});
  final SavedSavingsGoal goal;
  final DateTime now;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return MoneyCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(appCardRadius),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    goal.status == GoalStatus.completed
                        ? Icons.check_circle_rounded
                        : Icons.savings_rounded,
                    color: colors.primary,
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      goal.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (onTap != null) const Icon(Icons.chevron_right_rounded),
                ],
              ),
              const SizedBox(height: 10),
              MoneyAmountText(
                _money(goal, goal.savedMinor),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'of ${_money(goal, goal.targetMinor)}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              SettledProgress(
                value: goal.progress,
                builder: (context, value) => LinearProgressIndicator(
                  value: value,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(6),
                  backgroundColor: colors.onSurface.withValues(alpha: .10),
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _source(goal),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: goal.needsRecovery
                            ? colors.error
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _time(goal, now),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              if (goal.needsRecovery) ...[
                const SizedBox(height: 6),
                Text(
                  'Choose a different account or record savings manually.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalDetails extends StatefulWidget {
  const _GoalDetails({
    required this.accounts,
    required this.repository,
    required this.id,
    required this.now,
  });
  final AccountStore accounts;
  final SavingsGoalRepository repository;
  final int id;
  final DateTime now;
  @override
  State<_GoalDetails> createState() => _GoalDetailsState();
}

class _GoalDetailsState extends State<_GoalDetails> {
  late Future<List<SavedSavingsGoal>> _goals = widget.repository.load();
  final _pro = ProController.instance;
  bool _busy = false;
  void _reload() {
    if (mounted)
      setState(() {
        _goals = widget.repository.load();
      });
  }

  @override
  void initState() {
    super.initState();
    widget.accounts.addListener(_reload);
    _pro.addListener(_reload);
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_reload);
    _pro.removeListener(_reload);
    super.dispose();
  }

  Future<void> _act(SavedSavingsGoal g, String action) async {
    if (_busy) return;
    final confirmed = await showConfirmationAlert(
      context,
      title: switch (action) {
        'complete' => 'Complete this goal?',
        'archive' => 'Archive this goal?',
        _ => 'Delete this goal?',
      },
      message: switch (action) {
        'complete' => 'Keep the saved amount as a completed goal. A linked account becomes available for a new goal. No money moves.',
        'archive' => 'Keep the goal and its current progress in history. A linked account becomes available for a new goal.',
        _ => 'Remove the saved goal from your list and backup. Your account balance and transactions stay unchanged.',
      },
      confirmLabel: switch (action) {
        'complete' => 'Complete',
        'archive' => 'Archive',
        _ => 'Delete',
      },
      destructive: action == 'delete',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      if (action == 'delete') {
        await widget.repository.delete(g);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      await widget.repository.finish(
        g,
        completed: action == 'complete',
        now: widget.now,
      );
      _reload();
    } catch (e) {
      if (mounted)
        showAppToast(
          context,
          e is ArgumentError
              ? e.message.toString()
              : e is StateError
              ? e.message
              : 'Could not update the goal.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'Savings goal',
    child: FutureBuilder<List<SavedSavingsGoal>>(
      future: _goals,
      builder: (context, snapshot) {
        final g = snapshot.data?.where((g) => g.id == widget.id).firstOrNull;
        final theme = Theme.of(context);
        final estimate = g == null || !_pro.featuresUnlocked
            ? null
            : g.estimate(widget.now);
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (snapshot.hasError)
              const MoneyCard(child: Text('Could not load goal.'))
            else if (g == null)
              MoneyCard(
                child: Text(
                  snapshot.connectionState == ConnectionState.waiting
                      ? 'Loading goal...'
                      : 'This goal no longer exists.',
                ),
              )
            else ...[
              _GoalCard(goal: g, now: widget.now),
              const SizedBox(height: 12),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _row('Target date', _date(g.deadline)),
                    const SizedBox(height: 12),
                    _row('Remaining', _money(g, g.remainingMinor)),
                    if (g.active && g.funding == GoalFunding.linked) ...[
                      const SizedBox(height: 8),
                      Text(
                        g.needsRecovery
                            ? 'No account balance counts until the link is recovered.'
                            : 'Uses the current nonnegative balance of this account. This is not a reserved amount.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              if (g.active) ...[
                const SizedBox(height: 12),
                MoneyCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Plan contributions',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      if (g.reached && !g.needsRecovery)
                        const Text(
                          'Target reached. You can mark the goal complete.',
                        )
                      else if (g.needsRecovery)
                        const Text(
                          'Resolve the link before calculating a contribution.',
                        )
                      else if (!_pro.featuresUnlocked) ...[
                        const Text(
                          'Pro shows recommended contributions to meet this deadline. Your saved progress remains available.',
                        ),
                        TextButton(
                          onPressed: () =>
                              Navigator.of(context)
                                  .push(FeatureRoute<void>(const ProScreen())),
                          child: const Text('Explore Pro'),
                        ),
                      ] else if (estimate == null)
                        const Text(
                          'The deadline has passed. Edit the date to make a new plan.',
                        )
                      else ...[
                        _row('Per day', _money(g, estimate.dailyMinor)),
                        const SizedBox(height: 10),
                        _row('Per week', _money(g, estimate.weeklyMinor)),
                        const SizedBox(height: 10),
                        _row('Per month', _money(g, estimate.monthlyMinor)),
                        const SizedBox(height: 8),
                        Text(
                          estimate.daysLeft == 0
                              ? 'Due today; this is the remaining amount to save today.'
                              : 'Rounded up to the smallest currency unit. Assumes you save regularly from tomorrow; no interest or income is assumed.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await Navigator.of(context).push(
                            FeatureRoute<void>(
                              _GoalEditor(
                                accounts: widget.accounts,
                                repository: widget.repository,
                                allGoals: snapshot.data!,
                                existing: g,
                                now: widget.now,
                              ),
                            ),
                          );
                          _reload();
                        },
                  child: Text(g.needsRecovery ? 'Recover link' : 'Edit goal'),
                ),
                if (g.reached && !g.needsRecovery)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _act(g, 'complete'),
                    child: const Text('Mark complete'),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _act(g, 'archive'),
                  child: const Text('Archive goal'),
                ),
              ],
              TextButton(
                onPressed: _busy ? null : () => _act(g, 'delete'),
                child: Text(
                  'Delete goal',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
  Widget _row(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 12),
      Expanded(
        child: MoneyAmountText(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({
    required this.accounts,
    required this.repository,
    required this.allGoals,
    required this.now,
    this.existing,
  });
  final AccountStore accounts;
  final SavingsGoalRepository repository;
  final List<SavedSavingsGoal> allGoals;
  final DateTime now;
  final SavedSavingsGoal? existing;
  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _target = TextEditingController();
  late final _saved = TextEditingController();
  late DateTime _deadline =
      widget.existing?.deadline ??
      DateTime(widget.now.year, widget.now.month, widget.now.day + 30);
  late GoalFunding _funding = widget.existing?.funding ?? GoalFunding.manual;
  int? _account;
  late String _currency;
  late int _digits;
  String? _territory, _error;
  bool _initialized = false, _saving = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final main = MainCurrencyScope.maybeOf(context);
    final g = widget.existing;
    _currency =
        g?.currency ??
        main?.code ??
        widget.accounts.accounts.firstOrNull?.currency ??
        'INR';
    _digits =
        g?.digits ??
        main?.digits ??
        widget.accounts.accounts.firstOrNull?.digits ??
        2;
    _territory = main?.territory;
    if (g != null) {
      _target.text = formatAccountAmount(
        g.targetMinor,
        digits: g.digits,
        currency: g.currency,
      ).replaceAll(',', '');
      _saved.text = g.funding == GoalFunding.manual
          ? formatAccountAmount(
              g.recordedMinor,
              digits: g.digits,
              currency: g.currency,
            ).replaceAll(',', '')
          : '';
      _account = g.needsRecovery ? null : g.accountId;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    super.dispose();
  }

  Future<void> _pickCurrency() async {
    FocusScope.of(context).unfocus();
    final c = await Navigator.of(context).push<Currency>(
      FeatureRoute<Currency>(
        CurrencyScreen(selectedCode: _currency, selectedTerritory: _territory),
      ),
    );
    if (c == null || !mounted) return;
    if (c.code == _currency && c.digits == _digits) return;
    if (_target.text.trim().isNotEmpty || _saved.text.trim().isNotEmpty) {
      final confirmed = await showConfirmationAlert(
        context,
        title: 'Change currency?',
        message: 'Enter the target and saved amount again in the new currency. No amount is automatically converted.',
        confirmLabel: 'Change',
        destructive: false,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _currency = c.code;
      _digits = c.digits;
      _territory = c.territory;
      _account = null;
      _target.clear();
      _saved.clear();
    });
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final date = await showDatePickerSheet(context, initialDate: _deadline);
    if (date != null && mounted) setState(() => _deadline = date);
  }

  bool _taken(int id) {
    final other = widget.allGoals.any(
      (g) =>
          g.active &&
          g.funding == GoalFunding.linked &&
          g.accountId == id &&
          g.id != widget.existing?.id,
    );
    // The winner of a merge conflict may retain its existing claim.
    return other &&
        !(widget.existing?.accountId == id &&
            widget.existing?.linkState == GoalLinkState.available);
  }

  List<Account> get _eligible => widget.accounts.accounts
      .where(
        (a) =>
            SavingsGoalRepository.eligible(a) &&
            a.currency == _currency &&
            a.digits == _digits,
      )
      .toList();
  Future<void> _save() async {
    if (_saving) return;
    if (widget.existing == null && !ProController.instance.featuresUnlocked) {
      setState(() => _error = 'Creating a savings goal requires Pro.');
      return;
    }
    final target = parseAccountAmount(_target.text, _digits);
    final saved = _funding == GoalFunding.linked || _saved.text.trim().isEmpty
        ? 0
        : parseAccountAmount(_saved.text, _digits);
    if (target == null || saved == null) {
      setState(() => _error = 'Enter valid amounts.');
      return;
    }
    final draft = SavingsGoalDraft(
      name: _name.text,
      currency: _currency,
      digits: _digits,
      targetMinor: target,
      savedMinor: saved,
      deadline: _deadline,
      funding: _funding,
      accountId: _funding == GoalFunding.linked ? _account : null,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.save(
        draft,
        existing: widget.existing,
        now: widget.now,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted)
        setState(
          () => _error = e is ArgumentError
              ? e.message.toString()
              : e is StateError
              ? e.message
              : 'Could not save the goal. Try again.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _selector(String label, String value, VoidCallback callback) =>
      InkWell(
        onTap: callback,
        borderRadius: BorderRadius.circular(14),
        child: InputDecorator(
          decoration: appFormDecoration(
            context,
            InputDecoration(labelText: label),
          ),
          child: Row(
            children: [
              Expanded(child: Text(value)),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FeaturePage(
      title: widget.existing == null ? 'New savings goal' : 'Edit savings goal',
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                appFormField(
                  context,
                  key: const Key('goal-name'),
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Goal name',
                    hintText: 'e.g. Emergency fund',
                  ),
                  textInputAction: TextInputAction.next,
                  maxLength: 40,
                ),
                const SizedBox(height: 12),
                _selector('Currency', _currency, _pickCurrency),
                const SizedBox(height: 12),
                appFormField(
                  context,
                  key: const Key('goal-target'),
                  controller: _target,
                  decoration: InputDecoration(
                    labelText: 'Target amount',
                    prefixText: currencyPrefix(_currency),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 12),
                _selector('Save by', _date(_deadline), _pickDate),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'How to track savings',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                SegmentedPill<GoalFunding>(
                  segments: const [
                    PillSegment(GoalFunding.manual, 'Manual'),
                    PillSegment(GoalFunding.linked, 'Linked account'),
                  ],
                  value: _funding,
                  onChanged: (v) => setState(() => _funding = v),
                ),
                const SizedBox(height: 14),
                if (_funding == GoalFunding.manual) ...[
                  appFormField(
                    context,
                    key: const Key('goal-saved'),
                    controller: _saved,
                    decoration: InputDecoration(
                      labelText: 'Already saved',
                      hintText: '0',
                      prefixText: currencyPrefix(_currency),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Record an amount you have put aside. This does not move or reserve money in an account.',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else ...[
                  AppChoiceField<int>(
                    label: 'Account',
                    value: _account,
                    placeholder: 'Choose a cash or bank account',
                    items: [
                      for (final a in _eligible)
                        ChoiceItem(
                          value: a.id,
                          icon: const Icon(
                            Icons.account_balance_wallet_outlined,
                          ),
                          label: a.name,
                          subtitle: _taken(a.id)
                              ? 'Already linked to a goal'
                              : a.formattedBalance,
                          enabled: !_taken(a.id),
                        ),
                    ],
                    onChanged: (v) => setState(() => _account = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Uses the current nonnegative account balance as progress. Only one active goal may use it. No money is moved.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_eligible.isEmpty)
                    const Text(
                      'No eligible account in this currency. Use manual tracking or choose another currency.',
                    ),
                  if (widget.existing?.needsRecovery == true)
                    Text(
                      'The old link cannot count toward this goal. Choose an available account.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('save-savings-goal'),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save goal'),
          ),
        ],
      ),
    );
  }
}
