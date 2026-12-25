import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/account.dart';
import '../../domain/app_icons.dart';
import '../../domain/category.dart';
import '../db/app_database.dart';
import '../repositories/category_repository.dart';
import 'agent_suggestion_repository.dart';

/// A single approval for creating/reusing a category path and assigning an
/// explicit set of existing transactions. The enclosing repository transaction
/// makes both category creation and reassignment all-or-nothing.
class AgentCategoryAssignments {
  AgentCategoryAssignments(this.database);
  final AppDatabase database;
  static const maxTransactions = 500;

  String _name(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 40) {
      throw ArgumentError('Category names must be 1-40 characters.');
    }
    return clean;
  }

  Category? _find(
    List<Category> categories,
    CategoryType type,
    String name,
    int? parentId,
  ) {
    final matches = categories
        .where(
          (c) =>
              c.type == type &&
              c.parentId == parentId &&
              c.name.toLowerCase() == name.toLowerCase(),
        )
        .toList();
    if (matches.length > 1)
      throw ArgumentError(
        'More than one category is named "$name" in this path. Rename the duplicate first.',
      );
    return matches.firstOrNull;
  }

  // One bounded query for the exact ids, including locks on loan/debt
  // movements. Recurring-payment categories are editable, as in edit().
  Future<List<QueryRow>> _rows(List<int> ids) => database
      .customSelect(
        '''
      SELECT t.id, t.type, t.category_id, t.amount_minor, t.date, t.title,
        t.account_id, a.name AS account_name, a.currency, a.digits,
        c.name AS category_name, c.type AS category_type, p.name AS parent_name,
        (EXISTS(SELECT 1 FROM loan_events e WHERE e.transaction_id = t.id)
         OR EXISTS(SELECT 1 FROM loans l WHERE l.disbursal_id = t.id OR l.charges_id = t.id)
         OR EXISTS(SELECT 1 FROM debt_entries d WHERE d.transaction_id = t.id)) AS managed
      FROM transactions t JOIN accounts a ON a.id = t.account_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE t.id IN (${List.filled(ids.length, '?').join(',')})
      ORDER BY t.date DESC, t.id DESC
    ''',
        variables: [for (final id in ids) Variable(id)],
      )
      .get();

  void _check(QueryRow row, CategoryType type) {
    final id = row.read<int>('id');
    if (row.read<String>('type') != type.storageValue) {
      throw ArgumentError(
        'Transaction $id is not ${type.label.toLowerCase()}. Use matching transactions only.',
      );
    }
    if (row.read<bool>('managed') ||
        row.readNullable<String>('category_type') == 'debt_loan') {
      throw ArgumentError(
        'Transaction $id is managed by a loan, debt or balance adjustment. Change it there.',
      );
    }
  }

  Map<String, Object?> _snapshot(QueryRow row) {
    final name = row.readNullable<String>('category_name');
    final parent = row.readNullable<String>('parent_name');
    return {
      'id': row.read<int>('id'),
      'categoryId': row.readNullable<int>('category_id'),
      'categoryType': row.readNullable<String>('category_type'),
      'category': name == null
          ? 'Uncategorized'
          : parent == null
          ? name
          : '$parent > $name',
      'title': row.readNullable<String>('title'),
      'amountMinor': row.read<int>('amount_minor'),
      'accountId': row.read<int>('account_id'),
      'account': row.read<String>('account_name'),
      'currency': row.read<String>('currency'),
      'digits': row.read<int>('digits'),
      'date': row.read<int>('date'),
    };
  }

  Future<AgentSuggestionDraft> prepare({
    required CategoryType type,
    required String parentName,
    String? subcategoryName,
    String? parentIcon,
    String? subcategoryIcon,
    required List<int> transactionIds,
    String? reason,
  }) => database.transaction(() async {
    if (type == CategoryType.debtLoan)
      throw ArgumentError('Choose expense or income.');
    final parent = _name(parentName);
    final child = subcategoryName == null ? null : _name(subcategoryName);
    if (transactionIds.isEmpty ||
        transactionIds.length > maxTransactions ||
        transactionIds.any((id) => id <= 0)) {
      throw ArgumentError('Give 1-$maxTransactions saved transaction ids.');
    }
    final ids = transactionIds.toSet().toList()..sort();
    final categories = await CategoryRepository(database).load();
    final existingParent = _find(categories, type, parent, null);
    final existingChild = child == null || existingParent == null
        ? null
        : _find(categories, type, child, existingParent.id);
    final existingTarget = child == null ? existingParent : existingChild;
    final rows = await _rows(ids);
    if (rows.length != ids.length) {
      final found = rows.map((r) => r.read<int>('id')).toSet();
      throw ArgumentError(
        'No saved transaction has id ${ids.firstWhere((i) => !found.contains(i))}.',
      );
    }
    final assignments = <Map<String, Object?>>[];
    final totals = <(String, int), int>{};
    for (final r in rows) {
      _check(r, type);
      if (existingTarget != null &&
          r.readNullable<int>('category_id') == existingTarget.id)
        continue;
      final item = _snapshot(r);
      assignments.add(item);
      final key = (r.read<String>('currency'), r.read<int>('digits'));
      totals[key] = (totals[key] ?? 0) + r.read<int>('amount_minor');
    }
    if (assignments.isEmpty)
      throw ArgumentError('These transactions are already in this category.');
    final path = child == null
        ? existingParent?.name ?? parent
        : '${existingParent?.name ?? parent} > ${existingChild?.name ?? child}';
    return AgentSuggestionDraft(
      // This is a local-only suggestion extension. Keeping the existing
      // stored kind avoids needlessly changing the sync schema version.
      // Older app versions cannot apply it: there is no standalone name.
      kind: AgentSuggestionKind.newCategory,
      target: jsonEncode([
        'assign',
        type.storageValue,
        parent.toLowerCase(),
        child?.toLowerCase(),
        ids,
      ]),
      payload: {
        'type': type.storageValue,
        'parentName': existingParent?.name ?? parent,
        'subcategoryName': child == null ? null : existingChild?.name ?? child,
        'parentId': existingParent?.id,
        'subcategoryId': existingChild?.id,
        'parentIcon':
            existingParent?.icon ??
            (appIconKeys.contains(parentIcon) ? parentIcon : null),
        'subcategoryIcon':
            existingChild?.icon ??
            (appIconKeys.contains(subcategoryIcon) ? subcategoryIcon : null),
        'assignments': assignments,
        'totals': [
          for (final entry in totals.entries)
            {
              'currency': entry.key.$1,
              'digits': entry.key.$2,
              'amountMinor': entry.value,
            },
        ],
      },
      summary:
          'Categorize ${assignments.length} ${assignments.length == 1 ? 'transaction' : 'transactions'}',
      detail: [
        path,
        '${assignments.length} transaction(s); ${existingParent == null ? 'create parent' : 'reuse parent'}${child == null
            ? ''
            : existingChild == null
            ? ', create subcategory'
            : ', reuse subcategory'}',
        'Approval changes categories only. Undo restores assignments; categories stay.',
      ],
      reason: reason == null || reason.trim().isEmpty
          ? null
          : reason.trim().substring(
              0,
              reason.trim().length > 280 ? 280 : reason.trim().length,
            ),
    );
  });

  Future<Map<String, Object?>> apply(Map<String, Object?> payload) async {
    final type = CategoryTypeStorage.fromStorage(payload['type'] as String);
    final parentName = payload['parentName'] as String;
    final childName = payload['subcategoryName'] as String?;
    final assignments = (payload['assignments'] as List).cast<Map>();
    final ids = assignments.map((r) => r['id'] as int).toList();
    final rows = await _rows(ids);
    if (rows.length != ids.length)
      throw StateError(
        'A selected transaction no longer exists. Suggest again.',
      );
    final byId = {for (final row in rows) row.read<int>('id'): row};
    // Recheck the exact preview, not just the ids; a concurrent category or
    // amount edit must not be silently overwritten by an old suggestion.
    for (final item in assignments) {
      final row = byId[item['id']]!;
      _check(row, type);
      final now = _snapshot(row);
      for (final key in [
        'categoryId',
        'categoryType',
        'amountMinor',
        'date',
        'accountId',
        'title',
        'currency',
        'digits',
      ]) {
        if (item[key] != now[key])
          throw StateError(
            'Transaction ${item['id']} changed since review. Suggest again.',
          );
      }
    }
    final repo = CategoryRepository(database);
    var categories = await repo.load();
    var parent = _find(categories, type, parentName, null);
    if (payload['parentId'] != null && parent?.id != payload['parentId']) {
      throw StateError('The parent category changed. Suggest again.');
    }
    if (parent == null) {
      await repo.save(
        name: parentName,
        type: type,
        icon: payload['parentIcon'] as String?,
      );
      categories = await repo.load();
      parent = _find(categories, type, parentName, null)!;
    }
    var target = parent;
    if (childName != null) {
      var child = _find(categories, type, childName, parent.id);
      if (payload['subcategoryId'] != null &&
          child?.id != payload['subcategoryId']) {
        throw StateError('The subcategory changed. Suggest again.');
      }
      if (child == null) {
        await repo.save(
          name: childName,
          type: type,
          parentId: parent.id,
          icon: payload['subcategoryIcon'] as String?,
        );
        child = _find(await repo.load(), type, childName, parent.id)!;
      }
      target = child;
    }
    // Only the category changes: account balances, SMS history and all
    // other details are untouched. The per-row ledger sync trigger still runs.
    await database.customUpdate(
      'UPDATE transactions SET category_id = ? WHERE id IN (${List.filled(ids.length, '?').join(',')})',
      variables: [Variable(target.id), for (final id in ids) Variable(id)],
    );
    return {
      'assignmentCategoryId': target.id,
      'type': type.storageValue,
      'rows': [
        for (final item in assignments)
          {
            'id': item['id'],
            'categoryId': item['categoryId'],
            'categoryType': item['categoryType'],
          },
      ],
    };
  }

  Future<void> undo(Map<String, Object?> before) async {
    final entries = (before['rows'] as List).cast<Map>();
    final ids = entries.map((e) => e['id'] as int).toList();
    final type = CategoryTypeStorage.fromStorage(before['type'] as String);
    final rows = await _rows(ids);
    if (rows.length != entries.length)
      throw StateError('A transaction no longer exists. Nothing was undone.');
    final categories = await CategoryRepository(database).load();
    for (final row in rows) {
      _check(row, type);
      if (row.readNullable<int>('category_id') !=
          before['assignmentCategoryId']) {
        throw StateError(
          'A transaction was recategorized later. Nothing was undone.',
        );
      }
    }
    for (final e in entries) {
      final id = e['categoryId'] as int?;
      if (id != null &&
          !categories.any(
            (c) => c.id == id && c.type.storageValue == e['categoryType'],
          )) {
        throw StateError(
          'An original category no longer exists. Nothing was undone.',
        );
      }
    }
    for (final entry in entries) {
      await database.customUpdate(
        'UPDATE transactions SET category_id = ? WHERE id = ?',
        variables: [
          Variable(entry['categoryId'] as int?),
          Variable(entry['id'] as int),
        ],
      );
    }
    // Keep the created categories. Other transactions, budgets or devices
    // may already use them, so deletion would be a separate operation.
  }
}
