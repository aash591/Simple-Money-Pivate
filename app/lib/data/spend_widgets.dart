import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/account.dart';
import '../domain/currency_scope.dart';
import '../state/main_currency_controller.dart';
import '../state/security_controller.dart';
import 'db/app_database.dart';
import 'rates/exchange_rates.dart';
import 'repositories/ledger_scope.dart';
import 'widget_theme.dart';

/// The home screen widgets SimpleMoney offers. [name] is what the native side
/// knows each one by.
enum HomeWidgetKind {
  today('Spent today'),
  week('Spent this week'),
  month('Spent this month'),
  scan('Scan UPI'),
  entry('Add entry');

  const HomeWidgetKind(this.title);
  final String title;
  bool get isSpend => index <= month.index;
}

/// The sizes each widget is offered at, in home screen cells.
enum HomeWidgetSize {
  large('2×2', ''),
  wide('2×1', '_wide'),
  small('1×1', '_small');

  const HomeWidgetSize(this.label, this.suffix);
  final String label, suffix;
}

/// What the spending widgets show. The amounts arrive formatted: the native
/// side only draws them. Each carries when its period ends, so a widget left
/// alone past then can tell its figure is over and show [zero] without
/// knowing how days, weeks or months are cut.
@immutable
class SpendSnapshot {
  const SpendSnapshot({
    required this.today,
    required this.week,
    required this.month,
    required this.zero,
    required this.todayEnds,
    required this.weekEnds,
    required this.monthEnds,
  });
  final String today, week, month, zero;
  final DateTime todayEnds, weekEnds, monthEnds;

  String amount(HomeWidgetKind kind) => switch (kind) {
    HomeWidgetKind.today => today,
    HomeWidgetKind.week => week,
    HomeWidgetKind.month => month,
    _ => '',
  };

  Map<String, Object> toMap() => {
    'today': today,
    'week': week,
    'month': month,
    'zero': zero,
    'todayEnds': todayEnds.millisecondsSinceEpoch,
    'weekEnds': weekEnds.millisecondsSinceEpoch,
    'monthEnds': monthEnds.millisecondsSinceEpoch,
  };

  List<Object> get _figures => [
    today,
    week,
    month,
    zero,
    todayEnds,
    weekEnds,
    monthEnds,
  ];

  @override
  bool operator ==(Object other) =>
      other is SpendSnapshot && listEquals(other._figures, _figures);

  @override
  int get hashCode => Object.hashAll(_figures);
}

/// Today's, this week's (from Monday, as Transactions cuts weeks) and this
/// month's spending, counted as Home counts it: expenses only, without
/// transfers or debts. With [masked], the amounts are dots.
Future<SpendSnapshot> loadSpendSnapshot(
  AppDatabase database,
  CurrencyScope scope, {
  required bool masked,
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  final today = DateTime(at.year, at.month, at.day);
  final tomorrow = DateTime(at.year, at.month, at.day + 1);
  final weekStart = DateTime(at.year, at.month, at.day - (at.weekday - 1));
  final monthStart = DateTime(at.year, at.month);

  final approximate = scope is CombinedCurrency ? '≈' : '';
  final prefix = currencyPrefix(scope.code);
  // Whole units: a widget is glanced at, not reconciled against.
  final unit = math.pow(10, scope.digits).toInt();
  String format(int minor) {
    if (masked) return '$prefix•••';
    return '$approximate${formatAccountMoney((minor / unit).round() * unit, digits: scope.digits, currency: scope.code)}';
  }

  Future<String> spent(DateTime from) async {
    final rows = await database
        .customSelect(
          'SELECT a.currency, a.digits, SUM(t.amount_minor) AS amount '
          '$ledgerSource WHERE ${ledgerFilter(scope)} '
          "AND t.type = 'expense' GROUP BY a.currency, a.digits",
          variables: ledgerArgs(scope, from, tomorrow),
        )
        .get();
    final totals = CurrencyTotals(scope);
    for (final row in rows) {
      totals.add(
        row.read<int>('amount'),
        row.read<String>('currency'),
        row.read<int>('digits'),
      );
    }
    return format(totals.total);
  }

  final [todaySpent, weekSpent, monthSpent] = await Future.wait([
    spent(today),
    spent(weekStart),
    spent(monthStart),
  ]);
  return SpendSnapshot(
    today: todaySpent,
    week: weekSpent,
    month: monthSpent,
    zero: format(0),
    todayEnds: tomorrow,
    weekEnds: DateTime(weekStart.year, weekStart.month, weekStart.day + 7),
    monthEnds: DateTime(at.year, at.month + 1),
  );
}

/// The scope Home opens on, worked out from what is saved so that background
/// SMS work, which has no controllers, reaches the same one: the inputs are
/// loaded here, and [MainCurrencyController.scopeFor] decides.
Future<CurrencyScope> _savedScope(
  AppDatabase database,
  SharedPreferences prefs,
) async {
  final accounts = [
    for (final r
        in await database
            .customSelect(
              'SELECT currency, digits FROM accounts WHERE archived_at IS NULL '
              'ORDER BY sort_order, id',
            )
            .get())
      (r.read<String>('currency'), r.read<int>('digits')),
  ];
  // As HoldingStore.foreignCurrencies: held in a currency not its place's.
  final extra = {
    for (final r
        in await database
            .customSelect(
              'SELECT DISTINCT h.currency FROM holdings h '
              'JOIN accounts a ON a.id = h.account_id '
              'WHERE h.archived_at IS NULL AND h.currency IS NOT NULL '
              'AND h.currency <> a.currency',
            )
            .get())
      r.read<String>('currency'),
  };
  // Before a choice is saved, the controller takes the first account's.
  final main =
      MainCurrencyController.savedCurrency(prefs) ??
      accounts.firstOrNull ??
      ('INR', 2);
  final multiple = {...accounts.map((a) => a.$1), ...extra}.length >= 2;
  ExchangeRateTable? table;
  if (multiple) {
    final client = http.Client();
    try {
      table = await ExchangeRates(database, client).cached(main.$1);
    } finally {
      client.close();
    }
  }
  return MainCurrencyController.scopeFor(
    accounts,
    main: main,
    extra: extra,
    table: table,
  );
}

/// Keeps the home screen widgets in step with the ledger, and asks Android to
/// add one.
class SpendWidgets {
  SpendWidgets._();
  static const channel = MethodChannel('simple_money/widgets');

  /// The latest figures, for the previews on Home.
  static final latest = ValueNotifier<SpendSnapshot?>(null);

  static Future<void>? _running;
  static AppDatabase? _requested;

  /// Recounts and redraws the widgets. Calls made while one is under way are
  /// folded into a single pass after it.
  static Future<void> refresh(AppDatabase database) {
    _requested = database;
    return _running ??= _drain();
  }

  /// Waits for any recount under way; none means nothing changed.
  static Future<void> idle() => _running ?? Future<void>.value();

  /// Closes a database opened for background work (an SMS, a notification
  /// pill), recounting the widgets first when that work wrote anything, so
  /// no background path has to remember to. Only where the native side has
  /// attached the widgets channel to this engine.
  static Future<void> closeAfterWork(AppDatabase? database) async {
    if (database == null) return;
    try {
      final changes = await database
          .customSelect('SELECT total_changes() AS n')
          .getSingle();
      if (changes.read<int>('n') > 0) await refresh(database);
    } catch (_) {
      // As in _push: the ledger is what matters.
    } finally {
      await database.close();
    }
  }

  static Future<void> _drain() async {
    try {
      while (_requested != null) {
        final database = _requested!;
        _requested = null;
        await _push(database);
      }
    } finally {
      _running = null;
    }
  }

  static Future<void> _push(AppDatabase database) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final snapshot = await loadSpendSnapshot(
        database,
        await _savedScope(database, prefs),
        // Anyone holding the phone can read a widget, app lock or not.
        masked: prefs.getBool(SecurityController.preferenceKey) ?? false,
      );
      latest.value = snapshot;
      // The theme is read last, so a colour still being saved is caught.
      await channel.invokeMethod<void>('update', {
        ...snapshot.toMap(),
        'theme': savedWidgetTheme(prefs),
      });
    } catch (_) {
      // A widget left a little behind never gets in the way of the ledger.
    }
  }

  /// Whether Android showed its "add to home screen" prompt. False where the
  /// launcher can't, so the caller can say how to add it by hand.
  static Future<bool> pin(HomeWidgetKind kind, HomeWidgetSize size) async {
    try {
      return await channel.invokeMethod<bool>(
            'pin',
            '${kind.name}${size.suffix}',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
