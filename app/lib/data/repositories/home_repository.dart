import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/loan.dart';

import '../../domain/category.dart';
import '../../state/balance_adjustment_settings.dart';
import '../../domain/transaction.dart';
import '../../domain/currency_scope.dart';
import '../db/app_database.dart';
import 'ledger_scope.dart';
import 'transaction_repository.dart';

/// What one category took in a month. [id] is 0 and [icon] null for
/// uncategorized spending.
typedef CategorySpend = ({
  int id,
  String name,
  String? icon,
  int amount,
  int count,
});

class HomeSummary {
  const HomeSummary({
    required this.income,
    required this.spent,
    required this.previousSpent,
    this.previousIncome = 0,
    required this.dailyIncome,
    required this.dailyExpenses,
    required this.categories,
    this.incomeCategories = const [],
    required this.recent,
    this.missingCurrencies = const {},
  });
  final int income, spent, previousSpent, previousIncome;
  final Set<String> missingCurrencies;
  final List<int> dailyIncome, dailyExpenses;

  /// Spending per top-level category, biggest first, with the parent's icon.
  final List<CategorySpend> categories, incomeCategories;
  final List<MoneyTransaction> recent;
}

/// Bounded, database-side aggregates. Transfers never count as spending/income.
class HomeRepository {
  HomeRepository(this.database);
  final AppDatabase database;

  Future<HomeSummary> load(DateTime month, String currency, int digits) =>
      loadScope(month, SingleCurrency(currency, digits));

  Future<HomeSummary> loadScope(DateTime month, CurrencyScope scope) =>
      database.transaction(() async {
        final conversion = CurrencyTotals(scope);
        int? amount(QueryRow row) => conversion.convert(
          row.read<int>('amount'),
          row.read<String>('currency'),
          row.read<int>('digits'),
        );
        final start = DateTime(month.year, month.month);
        final end = DateTime(month.year, month.month + 1);
        final previous = DateTime(month.year, month.month - 1);
        const source = ledgerSource;
        final filter = ledgerFilter(scope);
        List<Variable> args(DateTime from, DateTime to) =>
            ledgerArgs(scope, from, to);
        final daily = await database.customSelect(
          '''
      SELECT CAST(strftime('%d', t.date / 1000, 'unixepoch', 'localtime') AS INTEGER) AS day,
        t.type, a.currency, a.digits, SUM(t.amount_minor) AS amount
      $source WHERE $filter AND t.type IN ('expense', 'income')
      GROUP BY day, t.type, a.currency, a.digits''',
          variables: args(start, end),
        ).get();
        final income = List<int>.filled(
          DateTime(month.year, month.month + 1, 0).day,
          0,
        );
        final expenses = List<int>.filled(income.length, 0);
        for (final row in daily) {
          final values = row.read<String>('type') == 'income'
              ? income
              : expenses;
          final converted = amount(row);
          if (converted != null) values[row.read<int>('day') - 1] += converted;
        }
        final categories = await database.customSelect(
          '''
      SELECT COALESCE(p.id, c.id, 0) AS id, COALESCE(p.name, c.name, 'Uncategorized') AS name,
        COALESCE(p.icon, c.icon) AS icon, t.type AS transaction_type, a.currency, a.digits, SUM(t.amount_minor) AS amount,
        COUNT(*) AS count
      $source LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE $filter AND t.type IN ('expense', 'income')
      GROUP BY COALESCE(p.id, c.id), t.type, a.currency, a.digits''',
          variables: args(start, end),
        ).get();
        final before = await database.customSelect(
          '''
      SELECT t.type, a.currency, a.digits, SUM(t.amount_minor) AS amount $source
      WHERE $filter AND t.type IN ('expense','income') GROUP BY t.type,a.currency,a.digits''',
          variables: args(previous, start),
        ).get();
        var previousSpent = 0;
        var previousIncome = 0;
        for (final row in before) {
          final converted = amount(row);
          if (converted != null) {
            if (row.read<String>('type') == 'income') {
              previousIncome += converted;
            } else {
              previousSpent += converted;
            }
          }
        }
        final categoryTotals = _byCategory(
          categories
              .where((r) => r.read<String>('transaction_type') == 'expense')
              .toList(),
          conversion,
        );
        final incomeCategoryTotals = _byCategory(
          categories
              .where((r) => r.read<String>('transaction_type') == 'income')
              .toList(),
          conversion,
        );
        return HomeSummary(
          income: income.fold(0, (a, b) => a + b),
          spent: expenses.fold(0, (a, b) => a + b),
          previousSpent: previousSpent,
          previousIncome: previousIncome,
          missingCurrencies: Set.unmodifiable(conversion.missing),
          dailyIncome: income,
          dailyExpenses: expenses,
          categories: categoryTotals,
          incomeCategories: incomeCategoryTotals,
          recent: await TransactionRepository(database).load(
            start: start,
            end: end,
            currency: scope is SingleCurrency ? scope.code : null,
            digits: scope is SingleCurrency ? scope.digits : null,
            limit: 5,
            includeBalanceAdjustments:
                !BalanceAdjustmentSettings.instance.historyOnly,
          ),
        );
      });

  /// The month's money lent and debts paid back, which spending leaves out,
  /// per Debt/Loan category.
  Future<List<CategorySpend>> debtPayments(
    DateTime month,
    CurrencyScope scope,
  ) async {
    final rows = await database
        .customSelect(
          '''
      SELECT c.id, c.name, c.icon, a.currency, a.digits,
        SUM(t.amount_minor) AS amount, COUNT(*) AS count
      $ledgerSource JOIN categories c ON c.id = t.category_id
      WHERE ${ledgerRangeFilter(scope)} AND t.type = 'expense'
        AND c.type = 'debt_loan' AND c.name IN (?, ?)
      GROUP BY c.id, a.currency, a.digits''',
          variables: [
            ...ledgerArgs(
              scope,
              DateTime(month.year, month.month),
              DateTime(month.year, month.month + 1),
            ),
            const Variable(moneyLentCategory),
            const Variable(repaymentCategory),
          ],
        )
        .get();
    return _byCategory(rows, CurrencyTotals(scope));
  }

  /// Breaks down the *already counted* spending by the loan that owns each
  /// EMI, part-payment, settlement or separate fee. Loan-only payments have
  /// no ledger transaction, so they never appear in this breakdown.
  Future<List<CategorySpend>> loanPayments(
    DateTime month,
    CurrencyScope scope,
  ) async {
    final rows = await database.customSelect(
      '''
      WITH owned AS (
        SELECT loan_id, transaction_id FROM loan_events WHERE transaction_id IS NOT NULL
        UNION
        SELECT id AS loan_id, charges_id AS transaction_id FROM loans WHERE charges_id IS NOT NULL
      )
      SELECT l.id, l.payload, a.currency, a.digits, SUM(t.amount_minor) AS amount,
        COUNT(*) AS count
      $ledgerSource JOIN owned o ON o.transaction_id = t.id
      JOIN loans l ON l.id = o.loan_id
      WHERE ${ledgerFilter(scope)} AND t.type = 'expense'
      GROUP BY l.id, a.currency, a.digits''',
      variables: ledgerArgs(
        scope,
        DateTime(month.year, month.month),
        DateTime(month.year, month.month + 1),
      ),
    ).get();
    final conversion = CurrencyTotals(scope);
    final grouped = <int, CategorySpend>{};
    for (final row in rows) {
      final value = conversion.convert(
        row.read<int>('amount'),
        row.read<String>('currency'),
        row.read<int>('digits'),
      );
      if (value == null) continue;
      final id = row.read<int>('id');
      final loan = Loan(
        id: id,
        terms: LoanTerms.fromJson(jsonDecode(row.read<String>('payload'))),
        accountId: null,
      );
      grouped[id] = (
        id: id,
        name: loan.title,
        icon: loan.icon,
        amount: (grouped[id]?.amount ?? 0) + value,
        count: (grouped[id]?.count ?? 0) + row.read<int>('count'),
      );
    }
    return grouped.values.toList()..sort((a, b) {
      final order = b.amount.compareTo(a.amount);
      return order == 0 ? a.name.compareTo(b.name) : order;
    });
  }

  /// [rows] of per-currency totals as one converted total per category,
  /// biggest first.
  static List<CategorySpend> _byCategory(
    List<QueryRow> rows,
    CurrencyTotals conversion,
  ) {
    final grouped = <int, CategorySpend>{};
    for (final row in rows) {
      final converted = conversion.convert(
        row.read<int>('amount'),
        row.read<String>('currency'),
        row.read<int>('digits'),
      );
      if (converted == null) continue;
      final id = row.read<int>('id');
      grouped[id] = (
        id: id,
        name: row.read<String>('name'),
        icon: row.readNullable<String>('icon'),
        amount: (grouped[id]?.amount ?? 0) + converted,
        count: (grouped[id]?.count ?? 0) + row.read<int>('count'),
      );
    }
    return grouped.values.toList()..sort((a, b) {
      final order = b.amount.compareTo(a.amount);
      return order == 0 ? a.name.compareTo(b.name) : order;
    });
  }
}
