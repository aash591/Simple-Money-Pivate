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
        a.archived_at, a.broker, a.type AS account_type, c.goal_id AS claimant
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
        : r.readNullable<int>('claimant') != id
        ? GoalLinkState.conflict
        : GoalLinkState.available;
    return SavedSavingsGoal(
      id: id,
      name: r.read<String>('name'),
      currency: r.read<String>('currency'),
      digits: r.read<int>('digits'),
      targetMinor: r.read<int>('target_minor'),
      recordedMinor: r.read<int>('saved_minor'),
      deadline: dateFromStorage(r.read<String>('deadline')),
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
      linkedBalance: state == GoalLinkState.available
          ? r.readNullable<int>('linked_balance')
          : null,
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
      SELECT name FROM accounts WHERE id=? AND currency=? AND digits=?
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
      SELECT id FROM savings_goals WHERE status='active' AND funding='linked'
        AND account_id=? AND id IS NOT ? LIMIT 1
    """,
          variables: [Variable(draft.accountId), Variable(goalId)],
        )
        .getSingleOrNull();
    if (taken != null) {
      // In a sync conflict, the one effective claim may keep its existing
      // account while being edited; every other goal must choose a new source.
      final winner = await database
          .customSelect(
            'SELECT goal_id FROM savings_goal_links WHERE account_id=?',
            variables: [Variable(draft.accountId)],
          )
          .getSingleOrNull();
      if (winner?.read<int>('goal_id') != goalId || goalId == null)
        throw ArgumentError(
          'This account is already linked to an active goal.',
        );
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
    final saved = draft.funding == GoalFunding.manual ? draft.savedMinor : 0;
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
      Variable(dateToStorage(draft.deadline)),
      Variable(draft.funding.name),
      Variable(draft.accountId),
      Variable(label),
    ];
    if (old == null)
      return database.customInsert(
        """
        INSERT INTO savings_goals(id,name,currency,digits,target_minor,saved_minor,
          deadline,funding,account_id,account_label,created_at,updated_at)
        VALUES (${newRowId('savings_goals')},?,?,?,?,?,?,?,?,?,?,?)
      """,
        variables: [...values, Variable(at), Variable(at)],
      );
    await database.customUpdate(
      """
        UPDATE savings_goals SET name=?,currency=?,digits=?,target_minor=?,saved_minor=?,
          deadline=?,funding=?,account_id=?,account_label=?,updated_at=? WHERE id=?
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
