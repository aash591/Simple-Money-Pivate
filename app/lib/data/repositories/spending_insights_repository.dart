import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../domain/budget.dart';
import '../../domain/currency_scope.dart';
import '../../domain/recurring_payment.dart';
import '../../domain/transaction.dart';
import 'transaction_repository.dart';
import '../db/app_database.dart';
import 'budget_repository.dart';
import 'ledger_scope.dart';
import 'recurring_payment_repository.dart';

typedef InsightWindow = ({DateTime start, DateTime end, int days});
typedef CategoryTrend = ({
  int id,
  String name,
  int current,
  int previous,
  int count,
});
typedef RepeatSpend = ({
  int categoryId,
  String title,
  String label,
  int amount,
  int count,
  int days,
});
typedef BudgetPace = ({
  BudgetLine line,
  String name,
  int daysRemaining,
  bool ahead,
});
typedef RecurringCost = ({RecurringPayment payment, int monthly});

/// Local reports compare complete calendar days, not partially recorded today.
class SpendingInsights {
  const SpendingInsights({
    required this.current,
    required this.previous,
    required this.completeHistory,
    required this.currentTotal,
    required this.previousTotal,
    required this.trends,
    required this.repeats,
    required this.budgets,
    required this.recurring,
    required this.recurringMissing,
    required this.missing,
  });

  final InsightWindow current, previous;
  final bool completeHistory;
  final int currentTotal, previousTotal;
  final List<CategoryTrend> trends;
  final List<RepeatSpend> repeats;
  final List<BudgetPace> budgets;
  final List<RecurringCost> recurring;
  final Set<String> missing, recurringMissing;
  int get recurringMonthly =>
      recurring.fold(0, (sum, row) => sum + row.monthly);
  bool get comparable => completeHistory && missing.isEmpty;
}

class SpendingInsightsRepository {
  SpendingInsightsRepository(this.database);
  final AppDatabase database;

  /// Use the same number of calendar days, regardless of DST or month length.
  /// Early in a month, compare the previous two completed months over the
  /// shorter month's day count. Both displayed dates are always explicit.
  static (InsightWindow, InsightWindow) windows(DateTime now) {
    final latest = now.day >= 8
        ? DateTime(now.year, now.month)
        : DateTime(now.year, now.month - 1);
    final older = DateTime(latest.year, latest.month - 1);
    final last = DateTime(latest.year, latest.month + 1, 0).day;
    final before = DateTime(older.year, older.month + 1, 0).day;
    final completed = now.day >= 8 ? now.day - 1 : last;
    final days = math.min(completed, before);
    return (
      (
        start: latest,
        end: DateTime(latest.year, latest.month, days + 1),
        days: days,
      ),
      (
        start: older,
        end: DateTime(older.year, older.month, days + 1),
        days: days,
      ),
    );
  }

  Future<List<MoneyTransaction>> entries(
    CurrencyScope scope,
    InsightWindow window, {
    int? parentId,
    int? categoryId,
    String? label,
  }) => database.transaction(() async {
    final matching = await database
        .customSelect(
          """
      SELECT t.id, a.currency, a.digits $ledgerSource
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE ${ledgerFilter(scope)} AND t.type='expense'
      ${parentId != null ? 'AND COALESCE(p.id,c.id,0)=?' : ''}
      ${categoryId != null ? 'AND COALESCE(c.id,0)=?' : ''}
      ${label != null ? "AND LOWER(TRIM(COALESCE(t.title,'')))=?" : ''}
    """,
          variables: [
            ...ledgerArgs(scope, window.start, window.end),
            if (parentId != null) Variable(parentId),
            if (categoryId != null) Variable(categoryId),
            if (label != null) Variable(label),
          ],
        )
        .get();
    final ids = {
      for (final row in matching)
        if (scope.hasRateFor(row.read<String>('currency'))) row.read<int>('id'),
    };
    if (ids.isEmpty) return [];
    final transactions = await TransactionRepository(database).load(
      start: window.start,
      end: window.end,
      currency: scope is SingleCurrency ? scope.code : null,
      digits: scope is SingleCurrency ? scope.digits : null,
    );
    return transactions.where((t) => ids.contains(t.id)).toList();
  });

  Future<SpendingInsights> load(
    CurrencyScope scope, {
    DateTime? asOf,
  }) => database.transaction(() async {
    final now = asOf ?? DateTime.now();
    final (current, previous) = windows(now);
    final conversion = CurrencyTotals(scope);
    final amounts = <int, Map<int, ({String name, int amount, int count})>>{};
    final recordedDays = {0: <DateTime>{}, 1: <DateTime>{}};
    final repeats =
        <
          (int, String),
          ({String title, int amount, int count, Set<DateTime> days})
        >{};

    for (final (index, window) in [current, previous].indexed) {
      final rows = await database.customSelect('''
        SELECT COALESCE(p.id, c.id, 0) AS parent,
          COALESCE(p.name, c.name, 'Uncategorized') AS category,
          COALESCE(c.id, 0) AS category_id, TRIM(COALESCE(t.title, '')) AS title,
          LOWER(TRIM(COALESCE(t.title, ''))) AS label,
          t.type, a.currency, a.digits,
          strftime('%Y-%m-%d', t.date / 1000.0, 'unixepoch', 'localtime') AS day,
          SUM(t.amount_minor) AS amount, COUNT(*) AS count
        $ledgerSource
        LEFT JOIN categories c ON c.id = t.category_id
        LEFT JOIN categories p ON p.id = c.parent_id
        WHERE ${ledgerFilter(scope)} AND t.type IN ('income', 'expense')
        GROUP BY day, t.type, parent, category_id, label, a.currency, a.digits
      ''', variables: ledgerArgs(scope, window.start, window.end)).get();
      final groups = amounts[index] = {};
      for (final row in rows) {
        final day = DateTime.parse(row.read<String>('day'));
        recordedDays[index]!.add(day);
        // Foreign-currency income (including a refund) can establish that
        // records exist on a day, but cannot make expense FX incomplete.
        if (row.read<String>('type') != 'expense') continue;
        final converted = conversion.convert(
          row.read<int>('amount'),
          row.read<String>('currency'),
          row.read<int>('digits'),
        );
        if (converted == null) continue;
        final id = row.read<int>('parent');
        final count = row.read<int>('count');
        final was = groups[id];
        groups[id] = (
          name: row.read<String>('category'),
          amount: (was?.amount ?? 0) + converted,
          count: (was?.count ?? 0) + count,
        );
        final label = row.read<String>('label');
        if (index == 0 && label.isNotEmpty) {
          final key = (row.read<int>('category_id'), label);
          final old = repeats[key];
          repeats[key] = (
            title: old?.title ?? row.read<String>('title'),
            amount: (old?.amount ?? 0) + converted,
            count: (old?.count ?? 0) + count,
            days: {...?old?.days, day},
          );
        }
      }
    }
    // Some entries in each half of both windows are needed. No record of a
    // transaction is not a record of zero spending.
    bool covered(int index, InsightWindow w) {
      final days = recordedDays[index]!;
      final midpoint = DateTime(
        w.start.year,
        w.start.month,
        w.start.day + w.days ~/ 2,
      );
      return days.length >= 4 &&
          days.any((d) => d.isBefore(midpoint)) &&
          days.any((d) => !d.isBefore(midpoint));
    }

    final full = covered(0, current) && covered(1, previous);
    final a = amounts[0]!, b = amounts[1]!;
    final currentTotal = a.values.fold(0, (int sum, row) => sum + row.amount);
    final previousTotal = b.values.fold(0, (int sum, row) => sum + row.amount);
    final scale = math.pow(10, scope.digits).toInt();
    final significant = math.max(
      scale,
      math.max(currentTotal, previousTotal) ~/ 20,
    );
    final trends = <CategoryTrend>[];
    if (full && conversion.missing.isEmpty) {
      for (final id in {...a.keys, ...b.keys}) {
        final newValue = a[id]?.amount ?? 0, oldValue = b[id]?.amount ?? 0;
        final delta = newValue - oldValue;
        final larger = math.max(newValue, oldValue);
        if (delta.abs() < significant ||
            larger <= 0 ||
            delta.abs() * 5 < larger ||
            (a[id]?.count ?? 0) + (b[id]?.count ?? 0) < 2)
          continue;
        trends.add((
          id: id,
          name: (a[id] ?? b[id])!.name,
          current: newValue,
          previous: oldValue,
          count: (a[id]?.count ?? 0),
        ));
      }
      trends.sort(
        (a, b) => (b.current - b.previous).abs().compareTo(
          (a.current - a.previous).abs(),
        ),
      );
    }
    final repeatRows = <RepeatSpend>[
      if (conversion.missing.isEmpty)
        for (final entry in repeats.entries)
          if (entry.value.days.length >= 3 && entry.value.amount >= scale)
            (
              categoryId: entry.key.$1,
              title: entry.value.title,
              label: entry.key.$2,
              amount: entry.value.amount,
              count: entry.value.count,
              days: entry.value.days.length,
            ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));

    // Budget amounts are saved in a single currency. A combined scope shows
    // its main currency's configured budgets without mixing converted limits.
    final month = DateTime(now.year, now.month);
    final budget = await BudgetRepository(database)
        .loadMonth(month, scope.code, scope.digits, through: now);
    final days = DateTime(now.year, now.month + 1, 0).day;
    final remaining = days - now.day + 1;
    final names = {
      for (final row
          in await database
              .customSelect('SELECT id, name FROM categories')
              .get())
        row.read<int>('id'): row.read<String>('name'),
    };
    final budgetRows =
        <BudgetPace>[
          for (final line in [?budget.allSpending, ...budget.budgets])
            if (line.limit > 0 && line.spent > 0)
              (
                line: line,
                name:
                    line.name ??
                    (line.categoryIds.isEmpty
                        ? 'All spending'
                        : line.categoryIds
                              .map((id) => names[id] ?? 'Category')
                              .join(' + ')),
                daysRemaining: remaining,
                ahead:
                    line.spent > line.limit ||
                    (now.day >= 5 && line.fraction > now.day / days + .10),
              ),
        ]..sort(
          (a, b) => a.ahead != b.ahead
              ? (a.ahead ? -1 : 1)
              : b.line.fraction.compareTo(a.line.fraction),
        );

    final activeAccounts = {
      for (final row
          in await database
              .customSelect(
                'SELECT id, currency, digits FROM accounts WHERE archived_at IS NULL',
              )
              .get())
        row.read<int>('id'): (
          row.read<String>('currency'),
          row.read<int>('digits'),
        ),
    };
    final recurringConversion = CurrencyTotals(scope);
    final recurring = <RecurringCost>[];
    for (final payment in await RecurringPaymentRepository(database).load()) {
      if (payment.paused ||
          payment.incoming ||
          payment.amountMinor <= 0 ||
          activeAccounts[payment.accountId] !=
              (payment.currency, payment.digits) ||
          !scope.includes(payment.currency, payment.digits))
        continue;
      final amount = recurringConversion.convert(
        payment.monthlyAmount,
        payment.currency,
        payment.digits,
      );
      if (amount != null) recurring.add((payment: payment, monthly: amount));
    }
    recurring.sort((a, b) => b.monthly.compareTo(a.monthly));
    return SpendingInsights(
      current: current,
      previous: previous,
      completeHistory: full,
      currentTotal: currentTotal,
      previousTotal: previousTotal,
      trends: trends.take(4).toList(),
      repeats: repeatRows.take(4).toList(),
      budgets: budgetRows.take(4).toList(),
      recurring: recurring,
      recurringMissing: recurringConversion.missing,
      missing: conversion.missing,
    );
  });
}
