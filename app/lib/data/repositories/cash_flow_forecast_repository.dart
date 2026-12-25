import 'package:drift/drift.dart';

import '../../domain/account.dart';
import '../../domain/currency_scope.dart';
import '../../domain/loan.dart';
import '../../domain/recurring_payment.dart';
import '../db/app_database.dart';
import 'account_repository.dart';
import 'loan_repository.dart';
import 'recurring_payment_repository.dart';

enum CashFlowKind { recorded, recurring, loan }

typedef ForecastMovement = ({
  DateTime date,
  String title,
  String account,
  int amount,
  CashFlowKind kind,
  int sourceId,
  bool overdue,
});
typedef ForecastPoint = ({DateTime date, int known, int? estimated});

class CashFlowForecast {
  const CashFlowForecast({
    required this.today,
    required this.days,
    required this.scope,
    required this.accountCount,
    required this.opening,
    required this.storedBalance,
    required this.movements,
    required this.points,
    required this.estimatedWeekly,
    required this.historyWeeks,
    required this.missingCurrencies,
    required this.estimateMissing,
    required this.skippedLoans,
    required this.skippedRecurring,
    required this.linkedDuplicates,
    required this.exactMatches,
    required this.overdueCount,
    required this.overdueIncomingSkipped,
    required this.futureRecordedCount,
  });
  final DateTime today;
  final int days, accountCount, opening, storedBalance;
  final CurrencyScope scope;
  final List<ForecastMovement> movements;

  /// First point is opening now. Subsequent points close today and each future day.
  final List<ForecastPoint> points;
  final int? estimatedWeekly;
  final int historyWeeks,
      skippedLoans,
      skippedRecurring,
      linkedDuplicates,
      exactMatches,
      overdueCount,
      overdueIncomingSkipped,
      futureRecordedCount;
  final Set<String> missingCurrencies, estimateMissing;
  bool get available => accountCount > 0 && missingCurrencies.isEmpty;
  int get knownIn =>
      movements.where((m) => m.amount > 0).fold(0, (sum, m) => sum + m.amount);
  int get knownOut =>
      movements.where((m) => m.amount < 0).fold(0, (sum, m) => sum - m.amount);
  int get estimatedOut =>
      estimatedWeekly == null ? 0 : estimatedWeekly! * days ~/ 7;
  ForecastPoint lowest(bool estimates) => points.reduce(
    (a, b) =>
        (estimates ? a.estimated ?? a.known : a.known) <=
            (estimates ? b.estimated ?? b.known : b.known)
        ? a
        : b,
  );
}

/// A read-only cash position, not expense reporting. Real cash movements
/// affect this projection even when their categories are excluded from reports.
class CashFlowForecastRepository {
  CashFlowForecastRepository(this.database);
  final AppDatabase database;

  static bool spendable(Account a) =>
      !a.isArchived && !a.isBroker && a.type != AccountType.creditCard;

  static DateTime shift(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);
  static int dayDifference(DateTime a, DateTime b) => DateTime.utc(
    a.year,
    a.month,
    a.day,
  ).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

  Future<CashFlowForecast> load(
    CurrencyScope scope,
    int days, {
    DateTime? now,
  }) => database.transaction(() async {
    if (![30, 60, 90].contains(days))
      throw ArgumentError('Choose 30, 60 or 90 days.');
    final today = dateOnly(now ?? DateTime.now());
    final tomorrow = shift(today, 1), end = shift(today, days);
    final historicalStart = shift(today, -42);
    final accounts = await AccountRepository(database).load();
    final selected = {
      for (final account in accounts)
        if (spendable(account) &&
            scope.includes(account.currency, account.digits))
          account.id: account,
    };
    final nativeOpening = {
      for (final account in selected.values) account.id: account.balanceMinor,
    };

    final recurring = await RecurringPaymentRepository(database).load();
    final loans = await LoanRepository(database).load();
    final eligibleRecurring = recurring
        .where(
          (p) =>
              selected[p.accountId]?.currency == p.currency &&
              selected[p.accountId]?.digits == p.digits,
        )
        .toList();
    final scheduledLoanLinks = {
      for (final l in loans)
        for (final e in l.events)
          if (e.kind == LoanEventKind.emi && e.transactionId != null)
            e.transactionId!: l.id,
    };
    final loanCategory =
        (await database
                .customSelect(
                  "SELECT id FROM categories WHERE name='Loan EMI' AND type='expense' ORDER BY id LIMIT 1",
                )
                .getSingleOrNull())
            ?.read<int>('id');
    final loanLinks = {
      for (final l in loans)
        for (final id in [
          ...l.events.map((e) => e.transactionId),
          l.disbursalId,
          l.chargesId,
        ])
          if (id != null) id: l.id,
    };
    final recurringLinks = {
      for (final row
          in await database
              .customSelect(
                'SELECT transaction_id,recurring_payment_id FROM recurring_payment_history',
              )
              .get())
        row.read<int>('transaction_id'): row.read<int>('recurring_payment_id'),
    };

    // One bounded historical scan and all future-dated rows, including those
    // outside the visible horizon because they already changed today's balance.
    final rows = await database
        .customSelect(
          '''
      SELECT t.id,t.type,t.account_id,t.to_account_id,t.amount_minor,
             t.to_amount_minor,t.title,t.date,t.category_id,c.type AS category_type,
             c.name AS category_name
      FROM transactions t LEFT JOIN categories c ON c.id=t.category_id
      WHERE t.date>=? ORDER BY t.date,t.id
    ''',
          variables: [Variable(historicalStart.millisecondsSinceEpoch)],
        )
        .get();
    final knownFx = CurrencyTotals(scope), estimateFx = CurrencyTotals(scope);
    int? convert(CurrencyTotals fx, int amount, Account account) =>
        amount == 0 ? 0 : fx.convert(amount, account.currency, account.digits);

    final movements = <ForecastMovement>[];
    final exactRecorded =
        <(int, DateTime, String, int, bool, int?), List<int>>{};
    final exactUsed = <int>{};
    final actualLoanIds = <int>{};
    final weeklyNative = List.generate(6, (_) => <int, int>{});
    final historyDays = List.generate(6, (_) => <DateTime>{});
    var futureCount = 0;
    for (final row in rows) {
      final id = row.read<int>('id');
      final source = row.read<int>('account_id'),
          dest = row.readNullable<int>('to_account_id');
      final type = row.read<String>('type');
      final amount = row.read<int>('amount_minor');
      final at = dateOnly(
        DateTime.fromMillisecondsSinceEpoch(row.read<int>('date')),
      );
      final title = row.readNullable<String>('title')?.trim() ?? '';
      final label = title.toLowerCase();
      final categoryId = row.readNullable<int>('category_id');
      final categoryName = row.readNullable<String>('category_name') ?? '';
      final categoryType = row.readNullable<String>('category_type');
      final effects = <int, int>{
        if (selected.containsKey(source))
          source: type == 'income' ? amount : -amount,
      };
      if (type == 'transfer' && dest != null && selected.containsKey(dest)) {
        effects.update(
          dest,
          (v) => v + (row.readNullable<int>('to_amount_minor') ?? amount),
          ifAbsent: () => row.readNullable<int>('to_amount_minor') ?? amount,
        );
      }
      if (effects.isEmpty) continue;
      if (!at.isBefore(today) && type != 'transfer' && title.isNotEmpty) {
        // A unique, exact unlinked recording can already be the due payment.
        // Use account/category/name/date/amount/direction, never amount alone.
        if (!loanLinks.containsKey(id) && !recurringLinks.containsKey(id)) {
          exactRecorded
              .putIfAbsent((
                source,
                at,
                label,
                amount,
                type == 'income',
                categoryId,
              ), () => [])
              .add(id);
        }
      }
      if (!at.isBefore(tomorrow)) {
        futureCount++;
        for (final effect in effects.entries) {
          nativeOpening[effect.key] = nativeOpening[effect.key]! - effect.value;
        }
        if (at.isAfter(end)) continue;
        var net = 0;
        for (final effect in effects.entries) {
          net += convert(knownFx, effect.value, selected[effect.key]!) ?? 0;
        }
        if (net != 0)
          movements.add((
            date: at,
            title: title.isEmpty
                ? (type == 'transfer'
                      ? 'Recorded transfer'
                      : type == 'income'
                      ? 'Recorded income'
                      : 'Recorded expense')
                : title,
            account:
                selected[source]?.name ?? selected[dest]?.name ?? 'Account',
            amount: net,
            kind: CashFlowKind.recorded,
            sourceId: id,
            overdue: false,
          ));
      } else if (at.isBefore(today)) {
        final index = dayDifference(at, historicalStart) ~/ 7;
        if (index < 0 || index >= 6) continue;
        // Non-adjustment activity supports a history-coverage estimate; the
        // variable-spend total still only uses ordinary recorded expenses.
        if (categoryType != 'debt_loan') historyDays[index].add(at);
        if (type != 'expense' ||
            !selected.containsKey(source) ||
            categoryType == 'debt_loan' ||
            loanLinks.containsKey(id) ||
            recurringLinks.containsKey(id) ||
            categoryName == 'Loan EMI' ||
            categoryName == 'Loan charges')
          continue;
        final matchesConfigured = eligibleRecurring.any(
          (p) =>
              !p.incoming &&
              p.accountId == source &&
              p.name.trim().toLowerCase() == label &&
              p.amountMinor == amount &&
              (p.categoryId == null || p.categoryId == categoryId),
        );
        if (matchesConfigured) continue;
        weeklyNative[index].update(
          source,
          (v) => v + amount,
          ifAbsent: () => amount,
        );
      }
    }
    var opening = 0, stored = 0;
    for (final account in selected.values) {
      opening += convert(knownFx, nativeOpening[account.id]!, account) ?? 0;
      stored += convert(knownFx, account.balanceMinor, account) ?? 0;
    }

    var skippedLoans = 0,
        skippedRecurring = 0,
        overdue = 0,
        overdueIncoming = 0,
        duplicates = 0,
        exactMatches = 0;
    final candidates =
        <
          ({
            ForecastMovement movement,
            int accountId,
            int nativeAmount,
            int? categoryId,
            bool incoming,
          })
        >[];
    for (final loan in loans) {
      if (loan.outstanding <= 0 &&
          (!loan.terms.tracked || (loan.unpaidInterestAt(today) ?? 0) == 0))
        continue;
      final account = selected[loan.accountId];
      // Loans outside the selected currency are simply out of scope.
      if (!scope.includes(loan.terms.currency, loan.terms.digits)) continue;
      final lastEmi = loan.events
          .where((e) => e.kind == LoanEventKind.emi)
          .lastOrNull;
      final lastPayment =
          lastEmi ??
          loan.events
              .where((e) => e.kind != LoanEventKind.rateChange && e.amount > 0)
              .lastOrNull;
      if (account == null ||
          account.currency != loan.terms.currency ||
          account.digits != loan.terms.digits ||
          lastPayment?.offLedger == true ||
          (lastPayment != null && lastPayment.transactionId == null)) {
        skippedLoans++;
        continue;
      }
      if (loan.nextDue.isAfter(end)) {
        if (loan.canEstimateCurrent &&
            loan.terms.mode != LoanRepaymentMode.flexible)
          actualLoanIds.add(loan.id);
        continue;
      }
      final schedule = loan.terms.tracked
          ? loan.projectedSchedule(today, through: end)
          : loan.schedule;
      if (schedule.isEmpty) {
        skippedLoans++;
        continue;
      }
      actualLoanIds.add(loan.id);
      for (final payment in schedule) {
        if (payment.amount <= 0) continue;
        final missed =
            payment.due.isBefore(today) ||
            loan.nextDue.isBefore(today) && payment == schedule.first;
        final due = payment.due.isBefore(today) ? today : dateOnly(payment.due);
        if (due.isAfter(end)) break;
        final value = convert(knownFx, -payment.amount, account);
        if (value == null) continue;
        candidates.add((
          movement: (
            date: due,
            title: loan.title,
            account: account.name,
            amount: value,
            kind: CashFlowKind.loan,
            sourceId: loan.id,
            overdue: missed,
          ),
          accountId: account.id,
          nativeAmount: payment.amount,
          categoryId: loanCategory,
          incoming: false,
        ));
      }
    }
    final linkedRecurringToLoan = <int>{};
    for (final entry in recurringLinks.entries) {
      if (actualLoanIds.contains(scheduledLoanLinks[entry.key]))
        linkedRecurringToLoan.add(entry.value);
    }
    for (final p in recurring) {
      if (p.paused || !scope.includes(p.currency, p.digits)) continue;
      final account = selected[p.accountId];
      if (account == null ||
          account.currency != p.currency ||
          account.digits != p.digits) {
        skippedRecurring++;
        continue;
      }
      if (!p.incoming && linkedRecurringToLoan.contains(p.id)) {
        duplicates++;
        continue;
      }
      var due = dateOnly(p.nextDue);
      void add(DateTime at, bool late) {
        final amount = convert(
          knownFx,
          p.incoming ? p.amountMinor : -p.amountMinor,
          account,
        );
        if (amount == null) return;
        candidates.add((
          movement: (
            date: at,
            title: p.name,
            account: account.name,
            amount: amount,
            kind: CashFlowKind.recurring,
            sourceId: p.id,
            overdue: late,
          ),
          accountId: account.id,
          nativeAmount: p.amountMinor,
          categoryId: p.categoryId,
          incoming: p.incoming,
        ));
      }

      if (due.isBefore(today)) {
        // One unpaid renewal only, same as the existing recurring chart.
        // An overdue incoming bill is not confirmed future cash; do not
        // assume a late receipt arrives today.
        if (p.incoming) {
          overdueIncoming++;
        } else {
          add(today, true);
        }
        // Jump over old calendar cycles without fabricating historical bills.
        var guard = 0;
        while (due.isBefore(today) && guard++ < 4000)
          due = p.cycle.after(due, p.day);
      }
      var guard = 0;
      while (!due.isAfter(end) && !due.isBefore(today) && guard++ < 400) {
        add(due, false);
        due = p.cycle.after(due, p.day);
      }
    }
    // Only uniquely matching, unlinked recorded payments satisfy a due item,
    // and only when both sides have an explicit category. This never edits
    // records or assumes unrelated equal amounts are the same payment.
    final candidateCounts = <(int, DateTime, String, int, bool, int?), int>{};
    for (final c in candidates) {
      final k = (
        c.accountId,
        c.movement.date,
        c.movement.title.trim().toLowerCase(),
        c.nativeAmount,
        c.incoming,
        c.categoryId,
      );
      candidateCounts.update(k, (v) => v + 1, ifAbsent: () => 1);
    }
    for (final c in candidates) {
      final k = (
        c.accountId,
        c.movement.date,
        c.movement.title.trim().toLowerCase(),
        c.nativeAmount,
        c.incoming,
        c.categoryId,
      );
      final match = exactRecorded[k];
      if (c.categoryId != null &&
          candidateCounts[k] == 1 &&
          match?.length == 1 &&
          exactUsed.add(match!.single)) {
        exactMatches++;
        continue;
      }
      movements.add(c.movement);
      if (c.movement.overdue) overdue++;
    }
    movements.sort((a, b) {
      final d = a.date.compareTo(b.date);
      if (d != 0) return d;
      // Same-day spending before receipts gives a consistent review ordering;
      // the chart represents daily closing balances, not intraday liquidity.
      final v = a.amount.compareTo(b.amount);
      return v != 0 ? v : a.title.compareTo(b.title);
    });

    final weeks = <int>[];
    for (var i = 0; i < 6; i++) {
      if (historyDays[i].length < 3) continue;
      var total = 0;
      for (final e in weeklyNative[i].entries) {
        total += convert(estimateFx, e.value, selected[e.key]!) ?? 0;
      }
      weeks.add(total);
    }
    weeks.sort();
    // Median of observed weeks rather than extrapolating an outlier or
    // treating missing history as zero. Require recent recording too.
    final weekly =
        weeks.length < 4 ||
            historyDays.last.length < 3 ||
            estimateFx.missing.isNotEmpty
        ? null
        : weeks.length.isOdd
        ? weeks[weeks.length ~/ 2]
        : (weeks[weeks.length ~/ 2 - 1] + weeks[weeks.length ~/ 2]) ~/ 2;
    final flows = <DateTime, int>{};
    for (final m in movements) {
      flows.update(m.date, (v) => v + m.amount, ifAbsent: () => m.amount);
    }
    var balance = opening;
    final points = <ForecastPoint>[
      (date: today, known: opening, estimated: weekly == null ? null : opening),
    ];
    for (var i = 0; i <= days; i++) {
      final date = shift(today, i);
      balance += flows[date] ?? 0;
      // Today is partly recorded already; variable estimate begins tomorrow.
      points.add((
        date: date,
        known: balance,
        estimated: weekly == null ? null : balance - weekly * i ~/ 7,
      ));
    }
    return CashFlowForecast(
      today: today,
      days: days,
      scope: scope,
      accountCount: selected.length,
      opening: opening,
      storedBalance: stored,
      movements: movements,
      points: points,
      estimatedWeekly: weekly,
      historyWeeks: weeks.length,
      missingCurrencies: knownFx.missing,
      estimateMissing: estimateFx.missing,
      skippedLoans: skippedLoans,
      skippedRecurring: skippedRecurring,
      linkedDuplicates: duplicates,
      exactMatches: exactMatches,
      overdueCount: overdue,
      overdueIncomingSkipped: overdueIncoming,
      futureRecordedCount: futureCount,
    );
  });
}
