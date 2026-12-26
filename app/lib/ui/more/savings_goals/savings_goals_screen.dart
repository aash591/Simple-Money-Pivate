import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/repositories/savings_goal_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/currency.dart';
import '../../../domain/saved_savings_goal.dart';
import '../../../domain/savings_planner.dart';
import '../../components/app_back_button.dart';
import '../../components/page_slider.dart';
import '../../components/secondary_header.dart';
import '../../../state/account_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../../state/pro_controller.dart';
import '../../components/app_form_controls.dart';
import '../../components/action_buttons.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_icon.dart';
import '../../components/detail_page.dart';
import '../../components/empty_state.dart';
import '../../components/more_popup_button.dart';
import '../../components/skeleton.dart';
import '../../theme/sheet_colors.dart';
import '../../components/app_toast.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/confirmation_alert.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/number_keypad.dart';
import '../../transactions/amount_typing.dart';
import '../../components/segmented_pill.dart';
import '../../components/settled_progress.dart';
import '../../components/select_icon_screen.dart';
import '../../components/transactions/filter_sheets.dart';
import '../../transactions/transaction_widgets.dart';
import '../accounts/currency_screen.dart';
import '../loans/loan_widgets.dart' show LoanNote;
import '../pro/pro_screen.dart';
import '../pro/pro_feature_intro.dart';

String _money(SavedSavingsGoal goal, int value) =>
    formatAccountMoney(value, currency: goal.currency, digits: goal.digits);
String _date(DateTime? day) =>
    day == null ? 'No target date' : DateFormat.yMMMd().format(day);
String _time(SavedSavingsGoal goal, DateTime now) {
  if (!goal.active)
    return goal.status == GoalStatus.completed ? 'Completed' : 'Archived';
  final days = goal.daysLeft(now);
  if (days == null) return 'No target date';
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
  GoalLinkState.conflict => 'Account already in use',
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
  late bool _unlocked = _pro.featuresUnlocked;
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

  void _entitlementChanged() {
    final unlocked = _pro.featuresUnlocked;
    if (mounted && unlocked != _unlocked) {
      setState(() => _unlocked = unlocked);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.accounts.addListener(_changed);
    _unlocked = _pro.featuresUnlocked;
    _pro.addListener(_entitlementChanged);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    widget.accounts.removeListener(_changed);
    _pro.removeListener(_entitlementChanged);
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
  Widget build(BuildContext context) => FutureBuilder<List<SavedSavingsGoal>>(
    future: _goals,
    builder: (context, snapshot) {
      final goals = snapshot.data;
      final canAdd = _unlocked && goals != null && !snapshot.hasError;
      return FeaturePage(
        title: 'Savings goals',
        floatingActionButton: canAdd && goals.isNotEmpty
            ? AddFab(tooltip: 'New goal', onPressed: () => _create(goals))
            : null,
        child: snapshot.hasError
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load savings goals.'),
                    TextButton(
                      onPressed: _reload,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              )
            : goals == null
            ? const SkeletonList()
            : goals.isEmpty && canAdd
            ? EmptyState(
                icon: Icons.savings_outlined,
                title: 'Save for something special',
                message:
                    'Set money aside in an account for something you want.',
                actionLabel: 'New goal',
                onAction: () => _create(goals),
              )
            : _list(goals),
      );
    },
  );

  Widget _list(List<SavedSavingsGoal> goals) {
    final active = goals.where((g) => g.active).toList()
      ..sort((a, b) {
        if (a.needsRecovery != b.needsRecovery) return a.needsRecovery ? -1 : 1;
        if (a.reached != b.reached) return a.reached ? -1 : 1;
        final aEnd = a.deadline, bEnd = b.deadline;
        if (aEnd == null && bEnd == null)
          return b.createdAt.compareTo(a.createdAt);
        if (aEnd == null) return 1;
        if (bEnd == null) return -1;
        return aEnd.compareTo(bEnd);
      });
    final closed = goals.where((g) => !g.active);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 100),
      children: [
        if (!_unlocked) ...[
          const ProFeatureIntro(
            icon: Icons.savings_outlined,
            title: 'Save toward what matters',
            description: 'Set a target, optionally add a date, and reserve money from an existing account.',
            example: 'Plan a holiday, emergency fund or a new phone and see how much to set aside each week.',
            freeNote: 'Existing goals and saved contributions remain available. Goals never move money.',
          ),
          const SizedBox(height: 18),
        ],
        if (active.isNotEmpty) ...[
          DetailSectionHeading(
            'Active goals',
            status: Text(
              '${active.length} active',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 10),
          for (final g in active) ...[
            _GoalCard(
              key: ValueKey(g.id),
              goal: g,
              now: now,
              onTap: () => _open(g),
            ),
            const SizedBox(height: 12),
          ],
        ],
        if (closed.isNotEmpty) ...[
          const SizedBox(height: 8),
          const DetailSectionHeading('Completed & archived'),
          const SizedBox(height: 10),
          for (final g in closed) ...[
            _GoalCard(
              key: ValueKey(g.id),
              goal: g,
              now: now,
              onTap: () => _open(g),
            ),
            const SizedBox(height: 12),
          ],
        ],
        if (goals.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Money set aside stays in your account. Nothing is transferred.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

Color _statusColor(BuildContext context, SavedSavingsGoal g, DateTime now) {
  final c = SheetColors.of(context);
  if (g.needsRecovery || g.shortfallMinor > 0) return c.expense;
  if (g.status == GoalStatus.completed || (g.active && g.reached))
    return c.income;
  if (g.active && (g.daysLeft(now) ?? 0) < 0) return c.expense;
  return c.muted;
}

String _status(SavedSavingsGoal g, DateTime now) => g.needsRecovery
    ? 'Link unavailable'
    : g.shortfallMinor > 0
    ? 'Short by ${_money(g, g.shortfallMinor)}'
    : g.active && g.reached
    ? 'Target reached'
    : _time(g, now);

class _GoalProgress extends StatelessWidget {
  const _GoalProgress({required this.goal});
  final SavedSavingsGoal goal;
  @override
  Widget build(BuildContext context) {
    final c = SheetColors.of(context);
    if (goal.needsRecovery) {
      return Text(
        'Progress unavailable until the account link is recovered.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: c.expense),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Progress',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Text(
              '${(goal.progress * 100).floor()}%',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: goal.reached ? c.income : c.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        SettledProgress(
          value: goal.progress,
          builder: (context, value) => LinearProgressIndicator(
            value: value,
            minHeight: 9,
            borderRadius: BorderRadius.circular(8),
            backgroundColor: Theme.of(context).colorScheme.onSurface
                .withValues(alpha: .09),
            color: goal.reached && !goal.needsRecovery ? c.income : c.primary,
          ),
        ),
      ],
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    super.key,
    required this.goal,
    required this.now,
    required this.onTap,
  });
  final SavedSavingsGoal goal;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = SheetColors.of(context);
    final statusColor = _statusColor(context, goal, now);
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
                  AppIcon(goal.icon, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _source(goal),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: goal.needsRecovery
                                ? colors.expense
                                : colors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: colors.muted),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _AmountLabel(
                      'Saved',
                      goal.needsRecovery
                          ? 'Unavailable'
                          : _money(goal, goal.savedMinor),
                      prominent: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _AmountLabel(
                      'Target',
                      _money(goal, goal.targetMinor),
                      end: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _GoalProgress(goal: goal),
              const SizedBox(height: 13),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _AmountLabel(
                      'Remaining',
                      goal.needsRecovery
                          ? '—'
                          : _money(goal, goal.remainingMinor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _status(goal, now),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: statusColor,
                          ),
                        ),
                        if (goal.deadline != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            _date(goal.deadline),
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountLabel extends StatelessWidget {
  const _AmountLabel(
    this.label,
    this.amount, {
    this.end = false,
    this.prominent = false,
  });
  final String label, amount;
  final bool end, prominent;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 3),
        MoneyAmountText(
          amount,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style:
              (prominent
                      ? theme.textTheme.titleLarge
                      : theme.textTheme.titleMedium)
                  ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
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
  late bool _unlocked = _pro.featuresUnlocked;
  bool _busy = false, _planOpen = false;
  void _reload() {
    if (mounted)
      setState(() {
        _goals = widget.repository.load();
      });
  }

  void _entitlementChanged() {
    final unlocked = _pro.featuresUnlocked;
    if (mounted && unlocked != _unlocked) {
      setState(() => _unlocked = unlocked);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.accounts.addListener(_reload);
    _unlocked = _pro.featuresUnlocked;
    _pro.addListener(_entitlementChanged);
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_reload);
    _pro.removeListener(_entitlementChanged);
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
        'archive' =>
          g.needsRecovery
              ? 'The linked balance is unavailable, so no savings can be counted. Archive the goal without changing any account?'
              : 'Keep the goal and its current progress in history. A linked account becomes available for a new goal.',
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

  Future<void> _edit(SavedSavingsGoal g, List<SavedSavingsGoal> all) async {
    if (_busy) return;
    await Navigator.of(context).push(
      FeatureRoute<void>(
        _GoalEditor(
          accounts: widget.accounts,
          repository: widget.repository,
          allGoals: all,
          existing: g,
          now: widget.now,
        ),
      ),
    );
    _reload();
  }

  Future<void> _record(SavedSavingsGoal g, {bool adding = true}) async {
    if (_busy ||
        !g.active ||
        g.funding == GoalFunding.linked ||
        g.needsRecovery)
      return;
    final changed = await showAdaptiveSheet<bool>(
      context,
      builder: (_) => _RecordSavingsSheet(
        goal: g,
        adding: adding,
        now: widget.now,
        repository: widget.repository,
      ),
      dismissible: false,
    );
    if (changed == true && mounted) {
      _reload();
      showAppToast(context, 'Savings progress updated. No money moved.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SavedSavingsGoal>>(
    future: _goals,
    builder: (context, snapshot) {
      final g = snapshot.data?.where((g) => g.id == widget.id).firstOrNull;
      final colors = SheetColors.of(context);
      if (snapshot.hasError || g == null) {
        return FeaturePage(
          title: 'Savings goal',
          child: snapshot.hasError
              ? Center(
                  child: TextButton(
                    onPressed: _reload,
                    child: const Text('Could not load goal. Try again'),
                  ),
                )
              : snapshot.connectionState == ConnectionState.waiting
              ? const SkeletonList(cards: 2, rows: 3)
              : const Center(child: Text('This goal no longer exists.')),
        );
      }
      final estimate = _unlocked ? g.estimate(widget.now) : null;
      final statusColor = _statusColor(context, g, widget.now);
      final manual = g.active && g.funding == GoalFunding.manual;
      final reserve = g.active && g.reserved && !g.needsRecovery;
      final canComplete = g.active && g.reached && !g.needsRecovery;
      return FeaturePage(
        title: 'Savings goal',
        actions: [
          MorePopupButton<String>(
            tooltip: 'Goal options',
            items: [
              if (g.active && reserve)
                const MorePopupItem(
                  value: 'edit',
                  label: 'Edit goal',
                  icon: Icons.edit_outlined,
                ),
              if (g.active)
                const MorePopupItem(
                  value: 'archive',
                  label: 'Archive goal',
                  icon: Icons.archive_outlined,
                ),
              const MorePopupItem(
                value: 'delete',
                label: 'Delete goal',
                icon: Icons.delete_outline_rounded,
                dividerBefore: true,
              ),
            ],
            onSelected: (action) =>
                action == 'edit' ? _edit(g, snapshot.data!) : _act(g, action),
          ),
        ],
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
          children: [
            DetailHero(
              leading: AppIcon(g.icon, size: 56),
              title: g.name,
              subtitle: _source(g),
              amount: g.needsRecovery ? 'Unavailable' : _money(g, g.savedMinor),
              caption: g.needsRecovery
                  ? 'Linked savings unavailable'
                  : g.reserved && g.active
                  ? 'Money set aside'
                  : 'Saved so far',
              amountColor: g.reached && !g.needsRecovery ? colors.income : null,
              banner:
                  g.active &&
                      g.deadline == null &&
                      !g.reached &&
                      !g.needsRecovery &&
                      g.shortfallMinor == 0
                  ? null
                  : DetailBanner(
                      icon: g.needsRecovery
                          ? Icons.warning_amber_rounded
                          : canComplete || g.status == GoalStatus.completed
                          ? Icons.check_circle_outline_rounded
                          : g.status == GoalStatus.archived
                          ? Icons.archive_outlined
                          : Icons.event_available_outlined,
                      color: statusColor,
                      text: g.active && g.deadline != null
                          ? '${_date(g.deadline)} • ${_status(g, widget.now)}'
                          : _status(g, widget.now),
                    ),
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GoalProgress(goal: g),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _AmountLabel('Target', _money(g, g.targetMinor)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _AmountLabel(
                          'Remaining',
                          g.needsRecovery ? '—' : _money(g, g.remainingMinor),
                          end: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (g.active) ...[
              const SizedBox(height: 14),
              if (reserve && !canComplete)
                ActionButtonBar(
                  padding: EdgeInsets.zero,
                  secondaryLabel: 'Release',
                  onSecondary: _busy ? null : () => _record(g, adding: false),
                  primaryLabel: 'Set aside',
                  onPrimary: _busy ? null : () => _record(g),
                )
              else
                DetailActions(
                  primaryLabel: canComplete
                      ? 'Mark complete'
                      : reserve
                      ? 'Set aside'
                      : manual
                      ? 'Record savings'
                      : g.needsRecovery
                      ? 'Recover link'
                      : 'Edit goal',
                  primaryIcon: canComplete
                      ? Icons.check_circle_outline_rounded
                      : manual || reserve
                      ? Icons.add_rounded
                      : Icons.edit_outlined,
                  onPrimary: _busy
                      ? null
                      : canComplete
                      ? () => _act(g, 'complete')
                      : manual || reserve
                      ? () => _record(g)
                      : () => _edit(g, snapshot.data!),
                  secondaryLabel: reserve
                      ? 'Release'
                      : canComplete || manual
                      ? 'Edit goal'
                      : null,
                  secondaryIcon: reserve
                      ? Icons.remove_rounded
                      : Icons.edit_outlined,
                  onSecondary: _busy
                      ? null
                      : reserve
                      ? () => _record(g, adding: false)
                      : () => _edit(g, snapshot.data!),
                ),
              if ((manual || reserve) && canComplete)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: PillButton(
                    label: reserve ? 'Set aside' : 'Record savings',
                    primary: false,
                    onPressed: _busy ? null : () => _record(g),
                  ),
                ),
            ],
            if (reserve) ...[
              const SizedBox(height: 14),
              DetailFacts(
                facts: [
                  if (g.shortfallMinor > 0)
                    DetailFact('Reserved amount', _money(g, g.recordedMinor)),
                  DetailFact(
                    'Available to spend',
                    _money(g, g.accountAvailableMinor),
                    emphasized: true,
                  ),
                  if (g.accountShortfallMinor > 0 &&
                      g.accountShortfallMinor != g.shortfallMinor)
                    DetailFact(
                      'Total account shortfall',
                      _money(g, g.accountShortfallMinor),
                    ),
                ],
              ),
              if (g.accountShortfallMinor > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Top up the account or release reservations. Older goals have priority.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.expense),
                  ),
                ),
            ],
            if (estimate != null) ...[
              const SizedBox(height: 14),
              MoneyCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _planOpen = !_planOpen),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Plan contributions',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                if (!_planOpen) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    estimate.daysLeft == 0
                                        ? 'Due today'
                                        : '${_money(g, estimate.daysLeft < 7
                                              ? estimate.dailyMinor
                                              : estimate.daysLeft < 30
                                              ? estimate.weeklyMinor
                                              : estimate.monthlyMinor)} / ${estimate.daysLeft < 7
                                              ? 'day'
                                              : estimate.daysLeft < 30
                                              ? 'week'
                                              : 'month'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(color: colors.primary),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Icon(
                            _planOpen
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: colors.muted,
                          ),
                        ],
                      ),
                    ),
                    if (_planOpen) ...[
                      const Divider(height: 20),
                      for (final row in [
                        ('Per day', estimate.dailyMinor),
                        if (estimate.daysLeft > 0)
                          ('Per week', estimate.weeklyMinor),
                        if (estimate.daysLeft > 0)
                          ('Per month', estimate.monthlyMinor),
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(child: Text(row.$1)),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: MoneyAmountText(
                                    _money(g, row.$2),
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Text(
                        'Estimated from the remaining amount and target date.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// Update the existing manually tracked total. It is not a transaction, and
/// there is deliberately no fabricated entry history: the saved-goal model
/// stores the cumulative amount and last update, not dated contributions.
class _RecordSavingsSheet extends StatefulWidget {
  const _RecordSavingsSheet({
    required this.goal,
    required this.repository,
    required this.now,
    this.adding = true,
  });
  final SavedSavingsGoal goal;
  final bool adding;
  final SavingsGoalRepository repository;
  final DateTime now;
  @override
  State<_RecordSavingsSheet> createState() => _RecordSavingsSheetState();
}

class _RecordSavingsSheetState extends State<_RecordSavingsSheet> {
  final _amount = TextEditingController();
  late bool _adding = widget.adding;
  bool _saving = false;
  String? _error;
  int? get _minor => parseAccountAmount(_amount.text, widget.goal.digits);
  int? get _next {
    final amount = _minor;
    if (amount == null || amount <= 0) return null;
    return widget.goal.recordedMinor + (_adding ? amount : -amount);
  }

  Future<void> _save() async {
    if (_saving) return;
    final next = _next;
    if (next == null || next < 0) {
      setState(
        () => _error =
            'Enter a positive amount. Recorded savings cannot be negative.',
      );
      return;
    }
    final g = widget.goal;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.save(
        SavingsGoalDraft(
          name: g.name,
          currency: g.currency,
          digits: g.digits,
          targetMinor: g.targetMinor,
          savedMinor: next,
          deadline: g.deadline,
          funding: g.funding,
          accountId: g.accountId,
        ),
        existing: g,
        now: widget.now,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = e is ArgumentError
              ? e.message.toString()
              : e is StateError
              ? e.message
              : 'Could not update savings. Try again.';
        });
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.goal;
    final next = _next;
    return SheetPage(
      header: SheetHeader(
        g.reserved
            ? (_adding ? 'Set aside money' : 'Release money')
            : 'Record savings',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!g.reserved)
            SegmentedPill<bool>(
              segments: [
                PillSegment(true, g.reserved ? 'Set aside' : 'Add'),
                PillSegment(false, g.reserved ? 'Release' : 'Reduce'),
              ],
              value: _adding,
              onChanged: _saving
                  ? null
                  : (v) => setState(() {
                      _adding = v;
                      _error = null;
                    }),
            ),
          if (!g.reserved) const SizedBox(height: 16),
          appFormField(
            context,
            key: const Key('goal-contribution'),
            enabled: !_saving,
            controller: _amount,
            decoration: InputDecoration(
              labelText: 'Amount',
              prefixText: currencyPrefix(g.currency),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 12),
          DetailFacts(
            facts: [
              DetailFact(
                g.reserved ? 'Currently reserved' : 'Current savings',
                _money(g, g.recordedMinor),
              ),
              if (g.reserved && _adding)
                DetailFact(
                  'Available to set aside',
                  _money(g, g.accountAvailableMinor),
                ),
              DetailFact(
                g.reserved ? 'New reservation' : 'New savings total',
                next == null || next < 0 ? '—' : _money(g, next),
                emphasized: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            g.reserved
                ? 'Money stays in ${g.accountLabel ?? 'the account'}. ${_adding
                      ? 'No money is transferred.'
                      : g.accountShortfallMinor > 0
                      ? 'Releasing money first reduces any shortfall.'
                      : 'Releasing it makes it available to spend.'}'
                : 'Only this goal’s recorded total changes. No account balance or transaction changes.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: SheetColors.of(context).expense),
            ),
          ],
        ],
      ),
      actions: ActionButtonBar(
        secondaryLabel: 'Cancel',
        onSecondary: _saving ? null : () => Navigator.pop(context),
        primaryLabel: _saving
            ? 'Saving'
            : g.reserved
            ? (_adding ? 'Set aside' : 'Release')
            : 'Save',
        onPrimary: _saving ? null : _save,
      ),
    );
  }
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
  late String _icon = widget.existing?.icon ?? 'deposit';
  String _target = '';
  final _targetFocus = FocusNode();
  late final _saved = TextEditingController();
  late DateTime? _deadline = widget.existing?.deadline;
  late GoalFunding _funding = widget.existing?.funding ?? GoalFunding.reserved;
  int? _account;
  late String _currency;
  late int _digits;
  String? _territory, _error;
  bool _initialized = false, _saving = false, _cancelAlertOpen = false;
  int _step = 0;
  static const _stepTitles = ['Name', 'Target', 'Funding', 'Review'];

  String _format(int value) =>
      formatAccountMoney(value, currency: _currency, digits: _digits);
  int? get _targetMinor => parseAccountAmount(_target, _digits);
  int? get _savedMinor =>
      _funding == GoalFunding.linked || _saved.text.trim().isEmpty
      ? 0
      : parseAccountAmount(_saved.text, _digits);
  Account? get _selectedAccount =>
      _eligible.where((a) => a.id == _account).firstOrNull;

  SavingsGoalDraft _draft({bool detailsOnly = false}) => SavingsGoalDraft(
    name: _name.text,
    icon: _icon,
    currency: _currency,
    digits: _digits,
    targetMinor: _targetMinor ?? -1,
    savedMinor: detailsOnly ? 0 : _savedMinor ?? -1,
    deadline: _deadline,
    funding: detailsOnly ? GoalFunding.manual : _funding,
    accountId: detailsOnly || _funding == GoalFunding.manual ? null : _account,
  );

  String? _validation({bool detailsOnly = false}) {
    try {
      _draft(detailsOnly: detailsOnly)
          .validate(widget.now, previousDeadline: widget.existing?.deadline);
      if (detailsOnly || _funding == GoalFunding.manual) return null;
      final account = _selectedAccount;
      if (account == null || _taken(account.id))
        return 'Choose an available cash or bank account.';
      if (_funding == GoalFunding.reserved) {
        final old = widget.existing;
        final isReduction =
            old != null &&
            old.reserved &&
            old.accountId == account.id &&
            old.currency == _currency &&
            old.digits == _digits &&
            _savedMinor! <= old.recordedMinor;
        if (!isReduction && _savedMinor! > _available(account)) {
          return 'Not enough unallocated money in this account.';
        }
      }
      return null;
    } on ArgumentError catch (e) {
      return e.message.toString();
    }
  }

  void _advance() {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final error = _step == 0
        ? (_name.text.trim().isEmpty ? 'Give this goal a name.' : null)
        : _validation(detailsOnly: _step == 1);
    setState(() {
      _error = error;
      if (error == null) _step++;
    });
  }

  Future<void> _cancel() async {
    if (_saving || _cancelAlertOpen) return;
    _cancelAlertOpen = true;
    FocusScope.of(context).unfocus();
    final discard = await showConfirmationAlert(
      context,
      title: 'Are you sure?',
      message: widget.existing == null
          ? 'The goal details you entered will not be saved.'
          : 'Your changes to this goal will not be saved.',
      cancelLabel: 'Keep editing',
      confirmLabel: 'Discard',
    );
    _cancelAlertOpen = false;
    if (discard && mounted) Navigator.pop(context);
  }

  void _back() {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (_step == 0) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _step--;
        _error = null;
      });
    }
  }

  String get _fundingLabel => switch (_funding) {
    GoalFunding.reserved => 'Set aside from account',
    GoalFunding.linked => 'Dedicated savings account',
    GoalFunding.manual => 'Track manually',
  };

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
      _target = AmountTyping.fromMinor(g.targetMinor, _digits);
      _saved.text = g.funding != GoalFunding.linked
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
    _targetFocus.dispose();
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
    if (!mounted) return;
    _restoreTargetFocus();
    if (c == null) return;
    if (c.code == _currency && c.digits == _digits) {
      setState(() => _territory = c.territory);
      return;
    }
    if (_target.isNotEmpty || _saved.text.trim().isNotEmpty) {
      final confirmed = await showConfirmationAlert(
        context,
        title: 'Change currency?',
        message: 'Enter the target and saved amount again in the new currency. No amount is automatically converted.',
        confirmLabel: 'Change',
        destructive: false,
      );
      if (!mounted) return;
      _restoreTargetFocus();
      if (!confirmed) return;
    }
    setState(() {
      _currency = c.code;
      _digits = c.digits;
      _territory = c.territory;
      _account = null;
      _target = '';
      _saved.clear();
    });
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final date = await showDatePickerSheet(
      context,
      initialDate:
          _deadline ??
          DateTime(widget.now.year, widget.now.month, widget.now.day + 30),
    );
    if (!mounted) return;
    if (date != null)
      setState(() {
        _deadline = date;
        _error = null;
      });
    _restoreTargetFocus();
  }

  Future<void> _pickIcon() async {
    FocusScope.of(context).unfocus();
    final icon = await Navigator.of(context)
        .push(FeatureRoute<String>(SelectIconScreen(selectedKey: _icon)));
    if (icon != null && mounted) setState(() => _icon = icon);
  }

  Future<void> _pickFundingAccount() async {
    FocusScope.of(context).unfocus();
    final result = await pickAccountFilter(
      context,
      accounts: _eligible,
      selected: _account,
      includeAll: false,
      canSelect: (a) => !_taken(a.id),
      accountSubtitle: (a) => [
        ?a.maskedDigits,
        _taken(a.id)
            ? 'Already used by another goal'
            : _funding == GoalFunding.reserved
            ? '${formatAccountMoney(_available(a), currency: a.currency, digits: a.digits)} available'
            : a.formattedBalance,
      ].join(' • '),
    );
    final id = result?.id;
    if (!mounted ||
        id == null ||
        !_eligible.any((a) => a.id == id) ||
        _taken(id))
      return;
    setState(() {
      if (_account != id) _saved.clear();
      _account = id;
      _error = null;
    });
  }

  bool _taken(int id) {
    final other = widget.allGoals.any(
      (g) =>
          g.active &&
          (g.funding == GoalFunding.linked ||
              (_funding == GoalFunding.linked && g.reserved)) &&
          g.accountId == id &&
          g.id != widget.existing?.id,
    );
    // The winner of a merge conflict may retain its existing claim.
    return other &&
        !(widget.existing?.accountId == id &&
            widget.existing?.linkState == GoalLinkState.available);
  }

  int _available(Account a) {
    final total = widget.allGoals
        .where(
          (g) =>
              g.active &&
              g.reserved &&
              g.accountId == a.id &&
              g.id != widget.existing?.id &&
              g.currency == a.currency &&
              g.digits == a.digits,
        )
        .fold<int>(0, (sum, g) => sum + g.recordedMinor);
    return (a.balanceMinor - total).clamp(
      0,
      a.balanceMinor < 0 ? 0 : a.balanceMinor,
    );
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
    final error = _validation();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (widget.existing != null && widget.existing!.funding != _funding) {
      final confirmed = await showConfirmationAlert(
        context,
        title: 'Change how this goal is funded?',
        message: 'This replaces the previous tracking amount or reservation. No money moves between accounts.',
        confirmLabel: 'Change funding',
        destructive: false,
      );
      if (!confirmed || !mounted) return;
    }
    final draft = _draft();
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

  void _restoreTargetFocus() {
    if (_step == 1 && _targetFocus.context != null) {
      _targetFocus.requestFocus();
    }
  }

  void _changeTarget(String next) {
    if (_step != 1 || _saving) return;
    setState(() {
      _target = next;
      _error = null;
    });
  }

  Widget _heading(String title, String caption) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        caption,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 22),
    ],
  );

  Widget _namePage() => _page(0, [
    _heading(
      'Name your goal',
      'For example, "Emergency fund" or "New laptop".',
    ),
    TransactionDetailsCard(
      rows: [
        TransactionTextRow(
          key: const Key('goal-name'),
          controller: _name,
          icon: Icons.savings_outlined,
          label: 'Goal name',
          hintText: 'Type a name',
          maxLength: 40,
          onChanged: (_) => setState(() => _error = null),
          leading: SheetIconTile(child: AppIcon(_icon, size: 30)),
          onIconTap: _pickIcon,
          iconTooltip: 'Change goal icon',
        ),
      ],
    ),
    const LoanNote('Tap the icon to change it.'),
  ]);

  Widget _targetPage() => _page(1, [
    _heading('How much will you save?', _name.text.trim()),
    AmountDisplayCard(
      key: const Key('goal-target'),
      amount: AmountTyping.display(
        _target,
        currency: _currency,
        decimals: _digits,
      ),
      empty: _target.isEmpty,
    ),
    const SizedBox(height: 4),
    Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        TextButton.icon(
          onPressed: _pickCurrency,
          icon: const Icon(Icons.expand_more_rounded),
          iconAlignment: IconAlignment.end,
          label: Text(_currency),
        ),
        TextButton.icon(
          onPressed: _pickDate,
          icon: const Icon(Icons.calendar_today_rounded, size: 18),
          label: Text(_date(_deadline)),
        ),
        if (_deadline != null)
          TextButton(
            onPressed: () => setState(() {
              _deadline = null;
              _error = null;
            }),
            child: const Text('Remove date'),
          ),
      ],
    ),
    NumberKeypad(
      key: const Key('goal-target-keypad'),
      focusNode: _targetFocus,
      onDigit: (digit) => _changeTarget(
        AmountTyping.digit(
          _target,
          digit,
          _digits,
          wholeDigitLimit: maxSavingsMinor.toString().length - _digits,
        ),
      ),
      onDecimalPoint: () => _changeTarget(AmountTyping.point(_target, _digits)),
      onBackspace: () => _changeTarget(AmountTyping.backspace(_target)),
      onClear: () => _changeTarget(''),
      decimalEnabled: _digits > 0 && !_target.contains('.'),
      onSubmit: () {
        if (_step == 1) _advance();
      },
    ),
  ]);

  Widget _fundingPage() {
    final theme = Theme.of(context);
    return _page(2, [
      _heading(
        'Where will you save?',
        '${_name.text.trim()} • ${_format(_targetMinor ?? 0)} target',
      ),
      MoneyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppChoiceField<GoalFunding>(
              label: 'Funding',
              value: _funding,
              items: const [
                ChoiceItem(
                  value: GoalFunding.reserved,
                  icon: Icon(Icons.savings_outlined),
                  label: 'Set aside from account',
                  subtitle: 'Reserve part of an existing balance',
                ),
                ChoiceItem(
                  value: GoalFunding.linked,
                  icon: Icon(Icons.account_balance_outlined),
                  label: 'Dedicated savings account',
                  subtitle: 'Track the whole account balance',
                ),
                ChoiceItem(
                  value: GoalFunding.manual,
                  icon: Icon(Icons.edit_note_rounded),
                  label: 'Track manually',
                  subtitle: 'For savings outside your accounts',
                ),
              ],
              onChanged: (v) => setState(() {
                if (v == _funding) return;
                _funding = v;
                _saved.clear();
                _account = null;
              }),
            ),
            const SizedBox(height: 14),
            if (_funding == GoalFunding.manual) ...[
              appFormField(
                context,
                key: const Key('goal-saved'),
                controller: _saved,
                decoration: InputDecoration(
                  labelText: 'Already saved (optional)',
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
              InkWell(
                onTap: _pickFundingAccount,
                borderRadius: BorderRadius.circular(14),
                child: InputDecorator(
                  decoration: appFormDecoration(
                    context,
                    const InputDecoration(labelText: 'Account'),
                  ),
                  child: Row(
                    children: [
                      if (_selectedAccount case final account?) ...[
                        AppIcon(account.icon, size: 30),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          _selectedAccount?.name ??
                              'Choose a cash or bank account',
                        ),
                      ),
                      const Icon(Icons.unfold_more_rounded),
                    ],
                  ),
                ),
              ),
              if (_funding == GoalFunding.reserved) ...[
                if (widget.accounts.byId(_account) case final account?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${formatAccountMoney(_available(account), currency: account.currency, digits: account.digits)} available to allocate',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 12),
                appFormField(
                  context,
                  key: const Key('goal-saved'),
                  controller: _saved,
                  decoration: InputDecoration(
                    labelText: widget.existing == null
                        ? 'Set aside now (optional)'
                        : 'Reserved amount',
                    hintText: '0',
                    prefixText: currencyPrefix(_currency),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                _funding == GoalFunding.reserved
                    ? 'Reserve part of this account balance for your goal. No money is moved.'
                    : 'Automatically tracks the entire account balance. No money is moved.',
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
    ]);
  }

  Widget _reviewPage() {
    final target = _targetMinor ?? 0;
    final account = _selectedAccount;
    final saved = _funding == GoalFunding.linked
        ? (account?.balanceMinor ?? 0).clamp(0, maxSavingsMinor)
        : _savedMinor ?? 0;
    final remaining = (target - saved).clamp(0, maxSavingsMinor);
    final available = account == null
        ? 0
        : (_available(account) - saved).clamp(0, maxSavingsMinor);
    return _page(3, [
      _heading('Review your goal', 'Check the details before saving.'),
      MoneyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AppIcon(_icon, size: 54),
            const SizedBox(height: 8),
            Text(
              _name.text.trim(),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Text('Target amount', style: Theme.of(context).textTheme.bodySmall),
            MoneyAmountText(
              _format(target),
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      DetailFacts(
        facts: [
          if (_deadline != null) DetailFact('Save by', _date(_deadline)),
          if (account != null)
            DetailFact(
              _funding == GoalFunding.linked ? 'Dedicated account' : 'Account',
              account.name,
            )
          else
            DetailFact('Funding', _fundingLabel),
          DetailFact(
            _funding == GoalFunding.reserved
                ? 'Set aside now'
                : _funding == GoalFunding.linked
                ? 'Current balance'
                : 'Already saved',
            _format(saved),
          ),
          DetailFact('Remaining target', _format(remaining), emphasized: true),
          if (_funding == GoalFunding.reserved)
            DetailFact('Available after saving', _format(available)),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'Your account balance and transactions will stay unchanged.',
        style: Theme.of(context).textTheme.bodySmall,
        textAlign: TextAlign.center,
      ),
    ]);
  }

  Widget _page(int index, List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
    children: [
      ...children,
      if (_step == index && _error != null) ...[
        const SizedBox(height: 4),
        LoanNote(_error!, error: true),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = widget.existing == null
        ? 'New savings goal'
        : 'Edit savings goal';
    return PopScope(
      canPop: !_saving && _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _back();
      },
      child: FeaturePage(
        title: title,
        header: SecondaryHeader(
          title: title,
          leading: AppBackButton(onPressed: _back),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Step ${_step + 1} of ${_stepTitles.length}',
                          style: TextStyle(
                            color: SheetColors.of(context).muted,
                          ),
                        ),
                        TextSpan(
                          text: '  •  ${_stepTitles[_step]}',
                          style: TextStyle(
                            color: SheetColors.of(context).primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    style: theme.textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: (_step + 1) / _stepTitles.length),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AbsorbPointer(
                absorbing: _saving,
                child: PageSlider(
                  index: _step,
                  pages: [
                    Builder(builder: (_) => _namePage()),
                    Builder(builder: (_) => _targetPage()),
                    Builder(builder: (_) => _fundingPage()),
                    Builder(builder: (_) => _reviewPage()),
                  ],
                ),
              ),
            ),
            ActionButtonBar(
              secondaryLabel: 'Cancel',
              onSecondary: _saving ? null : _cancel,
              primaryButtonKey: _step == _stepTitles.length - 1
                  ? const Key('save-savings-goal')
                  : const Key('goal-continue'),
              onPrimary: _saving
                  ? null
                  : _step == _stepTitles.length - 1
                  ? _save
                  : _advance,
              primaryLabel: _saving
                  ? 'Saving...'
                  : _step == _stepTitles.length - 1
                  ? (widget.existing == null ? 'Create goal' : 'Save changes')
                  : 'Continue',
            ),
          ],
        ),
      ),
    );
  }
}
