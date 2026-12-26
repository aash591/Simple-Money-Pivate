import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/account.dart';
import '../../domain/currency_scope.dart';
import '../../domain/transaction.dart';
import '../db/app_database.dart';
import 'account_repository.dart';

/// Calendar ranges use local midnight and an exclusive end, including dates
/// across daylight-saving boundaries without assuming a day lasts 24 hours.
class ReportRange {
  const ReportRange(this.start, this.end);
  final DateTime start, end;
  static DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime shift(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);
  int get days => DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
  ReportRange get previous => ReportRange(shift(start, -days), start);
  DateTime get last => shift(end, -1);

  static ReportRange month(DateTime now) {
    final today = day(now);
    return ReportRange(DateTime(today.year, today.month), shift(today, 1));
  }
}

typedef ReportCategory = ({String name, int amount, int count});
typedef ReportEntry = ({
  DateTime date,
  String kind,
  String category,
  int amount,
});
typedef _AccountKey = ({int id, String currency, int digits});

class ReportPeriod {
  int income = 0,
      expense = 0,
      debt = 0,
      debtIn = 0,
      debtOut = 0,
      adjustments = 0,
      transferIn = 0,
      transferOut = 0,
      transferVariance = 0,
      loanPrincipal = 0,
      loanInterest = 0,
      loanFees = 0,
      loanUnsplit = 0;
  int count = 0, internalTransfers = 0;
  int _absolute = 0;
  final missing = <String>{};
  bool invalid = false;
  final days = <DateTime>{};
  final _categoryIncome = <int, ReportCategory>{};
  final _categoryExpense = <int, ReportCategory>{};
  final entries = <ReportEntry>[];
  int get netIncome => income - expense;

  /// Gross recorded movements excluding balance corrections and internal
  /// transfer/FX differences. The latter are reconciled separately.
  int get cashIn => income + debtIn + transferIn;
  int get cashOut => expense + debtOut + transferOut;
  int get netCashFlow => cashIn - cashOut;
  int get netMovement =>
      netIncome +
      debt +
      adjustments +
      transferIn -
      transferOut +
      transferVariance;
  int get loanPayments => loanPrincipal + loanInterest + loanFees + loanUnsplit;
  bool get complete => !invalid && missing.isEmpty;
  List<ReportCategory> get categories => _sorted(_categoryExpense);
  List<ReportCategory> get incomeCategories => _sorted(_categoryIncome);

  static List<ReportCategory> _sorted(Map<int, ReportCategory> groups) =>
      groups.values.toList()..sort((a, b) {
        final n = b.amount.compareTo(a.amount);
        return n == 0 ? a.name.compareTo(b.name) : n;
      });

  void category(bool credit, int id, String name, int value) {
    final map = credit ? _categoryIncome : _categoryExpense;
    final old = map[id];
    map[id] = (
      name: name,
      amount: (old?.amount ?? 0) + value,
      count: (old?.count ?? 0) + 1,
    );
  }

  bool covered(ReportRange range) {
    final middle = ReportRange.shift(range.start, range.days ~/ 2);
    return days.length >= 4 &&
        days.any((d) => d.isBefore(middle)) &&
        days.any((d) => !d.isBefore(middle));
  }
}

class FinancialReport {
  const FinancialReport({
    required this.range,
    required this.scope,
    required this.account,
    required this.current,
    required this.previous,
    required this.comparable,
    required this.comparisonNote,
    required this.includesEntries,
  });
  final ReportRange range;
  final CurrencyScope scope;

  /// Name deliberately omitted from the export scope. The picker shows it
  /// locally; generated documents never expose account identifiers or names.
  final Account? account;
  final ReportPeriod current, previous;
  final bool comparable, includesEntries;
  final String comparisonNote;
  String get scopeLabel => account == null
      ? (scope is CombinedCurrency
            ? 'All accounts, combined in ${scope.code}'
            : 'All accounts in ${scope.code}')
      : 'Selected ${account!.type.label.toLowerCase()} in ${scope.code}';
}

class FinancialReportRepository {
  FinancialReportRepository(this.database);
  final AppDatabase database;

  Future<FinancialReport> load(
    ReportRange range,
    CurrencyScope scope, {
    int? accountId,
    bool includeEntries = false,
    DateTime? now,
  }) => database.transaction(() async {
    final today = ReportRange.day(now ?? DateTime.now());
    if (range.days < 1 ||
        range.days > 366 ||
        range.start != ReportRange.day(range.start) ||
        range.end != ReportRange.day(range.end) ||
        range.end.isAfter(ReportRange.shift(today, 1))) {
      throw ArgumentError(
        'Choose a date range of 1 to 366 days, through today.',
      );
    }
    if (scope.digits < 0 ||
        scope.digits > 4 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(scope.code)) {
      throw ArgumentError('Choose a valid currency.');
    }
    final accounts = await AccountRepository(database).load();
    final selected = accounts.where((a) => a.id == accountId).firstOrNull;
    if (accountId != null &&
        (selected == null ||
            scope is! SingleCurrency ||
            !scope.includes(selected.currency, selected.digits))) {
      throw StateError('The selected account or currency has changed.');
    }
    final previous = range.previous;
    final result = ReportPeriod(), before = ReportPeriod();
    // Read only fields needed for reporting. No title, note, SMS or bank
    // identifiers reach the result. Every transaction is processed once.
    final rows = await database
        .customSelect(
          '''
      SELECT t.id,t.type,t.amount_minor,t.to_amount_minor,t.date,
        t.account_id,t.to_account_id,a.currency AS source_currency,a.digits AS source_digits,
        b.currency AS dest_currency,b.digits AS dest_digits,
        COALESCE(p.id,c.id,0) AS category_id,
        COALESCE(p.name,c.name,'Uncategorized') AS category,
        c.name AS leaf,c.type AS category_type
      FROM transactions t
      LEFT JOIN accounts a ON a.id=t.account_id
      LEFT JOIN accounts b ON b.id=t.to_account_id
      LEFT JOIN categories c ON c.id=t.category_id
      LEFT JOIN categories p ON p.id=c.parent_id
      WHERE t.date >= ? AND t.date < ?
      ORDER BY t.date,t.id
    ''',
          variables: [
            Variable(previous.start.millisecondsSinceEpoch),
            Variable(range.end.millisecondsSinceEpoch),
          ],
        )
        .get();
    // Links are only used when a genuine included expense exactly matches
    // the recorded split. Ambiguous or malformed links remain unsplit.
    final links = await database
        .customSelect(
          '''
      SELECT e.transaction_id AS tid,e.payload AS event,l.payload AS terms
      FROM loan_events e JOIN loans l ON l.id=e.loan_id
      JOIN transactions t ON t.id=e.transaction_id
      WHERE t.date>=? AND t.date<?
      UNION ALL
      SELECT l.charges_id AS tid,NULL AS event,l.payload AS terms
      FROM loans l JOIN transactions t ON t.id=l.charges_id
      WHERE t.date>=? AND t.date<?
    ''',
          variables: [
            Variable(range.start.millisecondsSinceEpoch),
            Variable(range.end.millisecondsSinceEpoch),
            Variable(range.start.millisecondsSinceEpoch),
            Variable(range.end.millisecondsSinceEpoch),
          ],
        )
        .get();
    final linkMap = <int, List<QueryRow>>{};
    for (final link in links) {
      (linkMap[link.read<int>('tid')] ??= []).add(link);
    }
    bool includes(_AccountKey? key) =>
        key != null &&
        (accountId == null || key.id == accountId) &&
        scope.includes(key.currency, key.digits);
    _AccountKey? key(QueryRow row, String side, String id) {
      final n = row.readNullable<int>(id);
      final currency = row.readNullable<String>('${side}_currency');
      final digits = row.readNullable<int>('${side}_digits');
      return n == null || currency == null || digits == null
          ? null
          : (id: n, currency: currency, digits: digits);
    }

    int? convert(ReportPeriod period, int value, _AccountKey key) {
      if (value < 0 ||
          key.digits < 0 ||
          key.digits > 4 ||
          !RegExp(r'^[A-Z]{3}$').hasMatch(key.currency)) {
        period.invalid = true;
        return null;
      }
      final amount = scope.convert(value, key.currency, key.digits);
      if (amount == null) period.missing.add(key.currency);
      return amount;
    }

    for (final row in rows) {
      final date = DateTime.fromMillisecondsSinceEpoch(row.read<int>('date'));
      final period = date.isBefore(range.start) ? before : result;
      final source = key(row, 'source', 'account_id');
      final dest = key(row, 'dest', 'to_account_id');
      final kind = row.read<String>('type');
      final src = includes(source), dst = kind == 'transfer' && includes(dest);
      if (!src && !dst) {
        if (accountId == null &&
            (source == null || (kind == 'transfer' && dest == null))) {
          period.invalid = true;
        }
        continue;
      }
      if (source == null || (kind == 'transfer' && dest == null)) {
        period.invalid = true;
        continue;
      }
      final raw = row.read<int>('amount_minor');
      final sent = src ? convert(period, raw, source) : 0;
      final received = dst
          ? convert(
              period,
              row.readNullable<int>('to_amount_minor') ?? raw,
              dest!,
            )
          : 0;
      if (sent == null || received == null) continue;
      // Keep all derived sums exact and representable across native and Web.
      // Refuse out-of-range FX conversions, never wrap or silently clamp.
      const maxSafe = 9007199254740991;
      if (sent > maxSafe - period._absolute ||
          received > maxSafe - period._absolute - sent) {
        period.invalid = true;
        continue;
      }
      period._absolute += sent + received;
      period.count++;
      final category = row.read<String>('category');
      final categoryType = row.readNullable<String>('category_type');
      final leaf = row.readNullable<String>('leaf');
      String label;
      int movement;
      if (kind == 'transfer') {
        movement = received - sent;
        if (src && dst) {
          period.internalTransfers++;
          period.transferVariance += movement;
          label = 'Internal transfer difference';
        } else if (dst) {
          period.transferIn += received;
          label = 'Transfer in';
        } else {
          period.transferOut += sent;
          label = 'Transfer out';
        }
      } else if (kind == 'income' || kind == 'expense') {
        final credit = kind == 'income';
        movement = credit ? sent : -sent;
        if (categoryType == 'debt_loan') {
          if (leaf == balanceAdjustmentCategory) {
            period.adjustments += movement;
            label = 'Balance correction';
          } else {
            period.debt += movement;
            if (credit) {
              period.debtIn += sent;
            } else {
              period.debtOut += sent;
            }
            label = 'Debt / loan movement';
          }
        } else {
          if (credit) {
            period.income += sent;
            label = 'Income';
          } else {
            period.expense += sent;
            label = 'Expense';
          }
          period.days.add(ReportRange.day(date));
          period.category(credit, row.read<int>('category_id'), category, sent);
          if (!credit && identical(period, result)) {
            final linked = linkMap[row.read<int>('id')];
            if (linked != null ||
                leaf == 'Loan EMI' ||
                leaf == 'Loan charges') {
              final split = linked?.length == 1
                  ? _split(linked!.single, raw, source)
                  : null;
              if (split == null) {
                period.loanUnsplit += sent;
              } else {
                final portions = _allocate(sent, raw, split);
                period.loanPrincipal += portions[0];
                period.loanInterest += portions[1];
                period.loanFees += portions[2];
              }
            }
          }
        }
      } else {
        period.invalid = true;
        continue;
      }
      if (includeEntries && identical(period, result)) {
        period.entries.add((
          date: ReportRange.day(date),
          kind: label,
          category: kind == 'transfer' ? 'Transfer' : category,
          amount: movement,
        ));
      }
    }
    final comparable =
        !range.end.isAfter(today) &&
        result.complete &&
        before.complete &&
        result.covered(range) &&
        before.covered(previous);
    return FinancialReport(
      range: range,
      scope: scope,
      account: selected,
      current: result,
      previous: before,
      comparable: comparable,
      comparisonNote: range.end.isAfter(today)
          ? 'Today is not complete yet.'
          : !before.complete
          ? 'Previous period has unavailable rates or records.'
          : 'Not enough recorded history in both periods.',
      includesEntries: includeEntries,
    );
  });

  static List<int>? _split(QueryRow link, int value, _AccountKey account) {
    try {
      final terms = jsonDecode(link.read<String>('terms')) as Map;
      if (terms['currency'] != account.currency ||
          terms['digits'] != account.digits)
        return null;
      final payload = link.readNullable<String>('event');
      final List<dynamic> fields;
      if (payload == null) {
        fields = [0, 0, terms['charges']];
      } else {
        final event = jsonDecode(payload) as Map;
        if (event['offLedger'] == true) return null;
        fields = [event['principal'], event['interest'], event['fee']];
      }
      if (fields.any((v) => v is! int || v < 0)) return null;
      final split = fields.cast<int>();
      return split.fold<int>(0, (a, b) => a + b) == value ? split : null;
    } catch (_) {
      return null;
    }
  }

  /// Allocate the rounded converted total in exact proportions. The last
  /// minor-unit residual goes to the largest fractional remainder; no
  /// negative fee or phantom penny is created by independent FX rounding.
  static List<int> _allocate(int converted, int native, List<int> split) {
    if (native == 0) return [0, 0, 0];
    final denominator = BigInt.from(native);
    final products = split
        .map((n) => BigInt.from(n) * BigInt.from(converted))
        .toList();
    final output = products.map((n) => (n ~/ denominator).toInt()).toList();
    final order = [0, 1, 2]
      ..sort((a, b) {
        final cmp = (products[b] % denominator).compareTo(
          products[a] % denominator,
        );
        return cmp == 0 ? a.compareTo(b) : cmp;
      });
    final remain = converted - output.fold<int>(0, (a, b) => a + b);
    for (var i = 0; i < remain; i++) {
      output[order[i]]++;
    }
    return output;
  }
}
