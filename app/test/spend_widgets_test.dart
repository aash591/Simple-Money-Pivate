import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/spend_widgets.dart';
import 'package:simple_money/data/widget_theme.dart';
import 'package:simple_money/domain/currency_scope.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customStatement(
      "INSERT INTO accounts (id, name, type, balance_minor, currency, digits, sort_order) "
      "VALUES (1, 'Bank', 'bank', 0, 'INR', 2, 0)",
    );
  });
  tearDown(() => db.close());

  Future<void> add(DateTime date, int rupees, [String type = 'expense']) =>
      db.customInsert(
        'INSERT INTO transactions (account_id, type, amount_minor, date, created_at) '
        'VALUES (1, ?, ?, ?, 0)',
        variables: [
          Variable(type),
          Variable(rupees * 100),
          Variable(date.millisecondsSinceEpoch),
        ],
      );

  // A Wednesday, so the week reaches back into the previous month.
  final now = DateTime(2026, 7, 1, 15);

  test(
    'counts spending for today, the week from Monday and the month',
    () async {
      await add(DateTime(2026, 7, 1, 9), 618);
      await add(DateTime(2026, 6, 29), 1000); // Monday
      await add(DateTime(2026, 6, 28), 5000); // Sunday, last week
      await add(DateTime(2026, 7, 1, 10), 900, 'income');
      await add(DateTime(2026, 7, 2), 70); // dated tomorrow

      final snapshot = await loadSpendSnapshot(
        db,
        const SingleCurrency('INR', 2),
        masked: false,
        now: now,
      );

      expect(snapshot.today, '₹618');
      expect(snapshot.week, '₹1,618');
      expect(snapshot.month, '₹618');
      expect(snapshot.zero, '₹0');
      expect(snapshot.todayEnds, DateTime(2026, 7, 2));
      expect(snapshot.weekEnds, DateTime(2026, 7, 6));
      expect(snapshot.monthEnds, DateTime(2026, 8));
    },
  );

  test('widgets follow the phone, whatever mode the app is set to', () async {
    Future<Map<String, int>> themeFor(String mode) async {
      SharedPreferences.setMockInitialValues({'theme_mode': mode});
      return savedWidgetTheme(await SharedPreferences.getInstance());
    }

    final light = await themeFor('light');

    expect(light, await themeFor('dark'));
    expect(light['day_surface'], isNot(light['night_surface']));
  });

  test('shows dots for every amount when masked', () async {
    await add(DateTime(2026, 7, 1, 9), 618);

    final snapshot = await loadSpendSnapshot(
      db,
      const SingleCurrency('INR', 2),
      masked: true,
      now: now,
    );

    expect(
      [snapshot.today, snapshot.week, snapshot.month, snapshot.zero],
      ['₹•••', '₹•••', '₹•••', '₹•••'],
    );
  });
}
