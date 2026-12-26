import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../domain/account.dart';
import '../../domain/recurring_payment.dart'
    show dateToStorage, dateFromStorage;
import '../../domain/saved_savings_goal.dart';
import '../db/app_database.dart';

/// Goals only describe a plan or earmarked balance; never move ledger money.
class SavingsGoalRepository {
  SavingsGoalRepository(this.database);
  final AppDatabase database;
  static bool eligible(Account a) =>
      !a.isArchived && !a.isBroker && a.type != AccountType.creditCard;

  Future<List<SavedSavingsGoal>> load() async {
    final rows = await database.customSelect("""
      SELECT g.*, a.name AS current_account_name, a.balance_minor AS linked_balance,
        a.id AS existing_account, a.currency AS account_currency, a.digits AS account_digits,
        a.archived_at, a.broker, a.type AS account_type, c.goal_id AS claimant,
        (SELECT count(*) FROM savings_goals r WHERE r.status='active'
          AND r.funding='reserved' AND r.account_id=g.account_id
          AND r.currency=g.currency AND r.digits=g.digits) AS reservation_count,
        (SELECT coalesce(sum(r.saved_minor),0) FROM savings_goals r WHERE r.status='active'
          AND r.funding='reserved' AND r.account_id=g.account_id
          AND r.currency=g.currency AND r.digits=g.digits) AS reserved_total,
        (SELECT coalesce(sum(r.saved_minor),0) FROM savings_goals r WHERE r.status='active'
          AND r.funding='reserved' AND r.account_id=g.account_id AND r.id<g.id
          AND r.currency=g.currency AND r.digits=g.digits) AS reserved_before
      FROM savings_goals g LEFT JOIN accounts a ON a.id=g.account_id
      LEFT JOIN savings_goal_links c ON c.account_id=g.account_id
      ORDER BY CASE g.status WHEN 'active' THEN 0 WHEN 'completed' THEN 1 ELSE 2 END,
        g.created_at DESC,g.id DESC
    """).get();
    return [for (final row in rows) _goal(row)];
  }

  SavedSavingsGoal _goal(QueryRow r) {
    final funding = GoalFunding.values.byName(r.read<String>('funding'));
    final status = GoalStatus.values.byName(r.read<String>('status'));
    final id = r.read<int>('id'), accountId = r.readNullable<int>('account_id');
    final validAccount =
        r.readNullable<int>('existing_account') != null &&
        r.readNullable<String>('account_currency') ==
            r.read<String>('currency') &&
        r.readNullable<int>('account_digits') == r.read<int>('digits') &&
        r.readNullable<int>('archived_at') == null &&
        r.readNullable<int>('broker') == 0 &&
        ['bank', 'cash'].contains(r.readNullable<String>('account_type'));
    final state = funding == GoalFunding.manual
        ? GoalLinkState.manual
        : status != GoalStatus.active
        ? GoalLinkState.historic
        : accountId == null || !validAccount
        ? GoalLinkState.unavailable
        : funding == GoalFunding.linked &&
              (r.readNullable<int>('claimant') != id ||
                  r.read<int>('reservation_count') > 0)
        ? GoalLinkState.conflict
        : GoalLinkState.available;
    final balance = math.max(0, r.readNullable<int>('linked_balance') ?? 0);
    final reserved = r.read<int>('reserved_total');
    final funded = math.min(
      r.read<int>('saved_minor'),
      math.max(0, balance - r.read<int>('reserved_before')),
    );
    return SavedSavingsGoal(
      id: id,
      name: r.read<String>('name'),
      icon: r.read<String>('icon'),
      currency: r.read<String>('currency'),
      digits: r.read<int>('digits'),
      targetMinor: r.read<int>('target_minor'),
      recordedMinor: r.read<int>('saved_minor'),
      deadline: r.readNullable<String>('deadline') == null
          ? null
          : dateFromStorage(r.read<String>('deadline')),
      funding: funding,
      status: status,
      linkState: state,
      createdAt: r.read<int>('created_at'),
      updatedAt: r.read<int>('updated_at'),
      accountId: accountId,
      accountLabel: status == GoalStatus.active
          ? r.readNullable<String>('current_account_name') ??
                r.readNullable<String>('account_label')
          : r.readNullable<String>('account_label'),
      accountReservedMinor: reserved,
      accountShortfallMinor: math.max(0, reserved - balance),
      unfundedMinor: funding == GoalFunding.reserved
          ? math.max(0, r.read<int>('saved_minor') - funded)
          : 0,
      linkedBalance: state == GoalLinkState.available
          ? r.readNullable<int>('linked_balance')
          : null,
    );
  }

  Future<({int reserved, int available, int shortfall, int count})>
  allocationFor(Account account) async {
    final goals = (await load()).where(
      (g) =>
          g.active &&
          g.accountId == account.id &&
          g.linkState == GoalLinkState.available,
    );
    final reserved = goals.fold<int>(
      0,
      (sum, g) => sum + (g.reserved ? g.recordedMinor : g.savedMinor),
    );
    final balance = math.max(0, account.balanceMinor);
    return (
      reserved: reserved,
      available: math.max(0, balance - reserved),
      shortfall: math.max(0, reserved - balance),
      count: goals.length,
    );
  }

  Future<SavedSavingsGoal> _current(SavedSavingsGoal goal) async {
    final current = (await load()).where((g) => g.id == goal.id).firstOrNull;
    if (current == null || current.updatedAt != goal.updatedAt)
      throw StateError('The goal changed. Open it again.');
    return current;
  }

  Future<String?> _claim(SavingsGoalDraft draft, int? goalId) async {
    if (draft.funding == GoalFunding.manual) return null;
    final row = await database
        .customSelect(
          """
      SELECT name, balance_minor FROM accounts WHERE id=? AND currency=? AND digits=?
        AND archived_at IS NULL AND broker=0 AND type IN ('bank','cash')
    """,
          variables: [
            Variable(draft.accountId),
            Variable(draft.currency),
            Variable(draft.digits),
          ],
        )
        .getSingleOrNull();
    if (row == null)
      throw ArgumentError(
        'Choose an active cash or bank account in the goal currency.',
      );
    final taken = await database
        .customSelect(
          """
      SELECT id, funding FROM savings_goals WHERE status='active'
        AND account_id=? AND id IS NOT ?
        AND (funding='linked' OR (funding='reserved' AND ?='linked'))
        LIMIT 1
    """,
          variables: [
            Variable(draft.accountId),
            Variable(goalId),
            Variable(draft.funding.name),
          ],
        )
        .getSingleOrNull();
    final existing = goalId == null
        ? null
        : (await load()).where((g) => g.id == goalId).firstOrNull;
    final maintainingReservation =
        existing?.funding == GoalFunding.reserved &&
        existing?.accountId == draft.accountId &&
        existing?.currency == draft.currency &&
        existing?.digits == draft.digits &&
        draft.funding == GoalFunding.reserved;
    if (taken != null && !maintainingReservation) {
      // In a sync conflict, the one effective claim may keep its existing
      // account while being edited; every other goal must choose a new source.
      final winner = await database
          .customSelect(
            'SELECT goal_id FROM savings_goal_links WHERE account_id=?',
            variables: [Variable(draft.accountId)],
          )
          .getSingleOrNull();
      if (draft.funding == GoalFunding.reserved ||
          taken.read<String>('funding') == 'reserved' ||
          winner?.read<int>('goal_id') != goalId ||
          goalId == null)
        throw ArgumentError(
          'This account is already in use by a goal with incompatible funding.',
        );
    }
    if (draft.funding == GoalFunding.reserved) {
      final total = await database
          .customSelect(
            """SELECT coalesce(sum(saved_minor),0) AS total FROM savings_goals
          WHERE status='active' AND funding='reserved' AND account_id=?
            AND currency=? AND digits=? AND id IS NOT ?""",
            variables: [
              Variable(draft.accountId),
              Variable(draft.currency),
              Variable(draft.digits),
              Variable(goalId),
            ],
          )
          .getSingle();
      final previous = existing;
      final oldAmount =
          previous?.funding == GoalFunding.reserved &&
              previous?.accountId == draft.accountId &&
              previous?.currency == draft.currency &&
              previous?.digits == draft.digits
          ? previous!.recordedMinor
          : 0;
      // A real transaction or another offline device can create a shortfall.
      // Permit reductions and unchanged amounts, but never increase it locally.
      final available = math.max(
        0,
        row.read<int>('balance_minor') - total.read<int>('total'),
      );
      if (draft.savedMinor > oldAmount && draft.savedMinor > available) {
        throw ArgumentError('Not enough unallocated money in this account.');
      }
    }
    return row.read<String>('name');
  }

  Future<int> save(
    SavingsGoalDraft draft, {
    SavedSavingsGoal? existing,
    DateTime? now,
  }) => database.transaction(() async {
    final today = now ?? DateTime.now();
    final old = existing == null ? null : await _current(existing);
    if (old != null && !old.active)
      throw StateError('Only active goals can be edited.');
    draft.validate(today, previousDeadline: old?.deadline);
    final label = await _claim(draft, old?.id);
    final saved = draft.funding == GoalFunding.linked ? 0 : draft.savedMinor;
    final at = math.max(
      today.millisecondsSinceEpoch,
      (old?.updatedAt ?? 0) + 1,
    );
    final values = [
      Variable(draft.name.trim()),
      Variable(draft.currency),
      Variable(draft.digits),
      Variable(draft.targetMinor),
      Variable(saved),
      Variable(draft.deadline == null ? null : dateToStorage(draft.deadline!)),
      Variable(draft.funding.name),
      Variable(draft.accountId),
      Variable(label),
      Variable(draft.icon ?? old?.icon ?? 'deposit'),
    ];
    if (old == null)
      return database.customInsert(
        """
        INSERT INTO savings_goals(id,name,currency,digits,target_minor,saved_minor,
          deadline,funding,account_id,account_label,icon,created_at,updated_at)
        VALUES (${newRowId('savings_goals')},?,?,?,?,?,?,?,?,?,?,?,?)
      """,
        variables: [...values, Variable(at), Variable(at)],
      );
    await database.customUpdate(
      """
        UPDATE savings_goals SET name=?,currency=?,digits=?,target_minor=?,saved_minor=?,
          deadline=?,funding=?,account_id=?,account_label=?,icon=?,updated_at=? WHERE id=?
      """,
      variables: [...values, Variable(at), Variable(old.id)],
    );
    return old.id;
  });

  Future<void> finish(
    SavedSavingsGoal goal, {
    required bool completed,
    DateTime? now,
  }) => database.transaction(() async {
    final current = await _current(goal);
    if (!current.active) throw StateError('This goal is already closed.');
    if (completed && (!current.reached || current.needsRecovery))
      throw StateError('Reach your target before marking this goal complete.');
    final at = math.max(
      (now ?? DateTime.now()).millisecondsSinceEpoch,
      current.updatedAt + 1,
    );
    // Freeze what was actually counted, not a stale account balance.
    await database.customUpdate(
      """
        UPDATE savings_goals SET status=?,saved_minor=?,account_label=?,updated_at=? WHERE id=?
      """,
      variables: [
        Variable(completed ? 'completed' : 'archived'),
        Variable(current.savedMinor),
        Variable(current.accountLabel),
        Variable(at),
        Variable(current.id),
      ],
    );
  });

  Future<void> delete(SavedSavingsGoal goal) => database.transaction(() async {
    final current = await _current(goal);
    await database.customUpdate(
      'DELETE FROM savings_goals WHERE id=?',
      variables: [Variable(current.id)],
    );
  });
}
