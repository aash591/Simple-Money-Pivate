import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/state/onboarding.dart';
import 'package:simple_money/state/pro_promotion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  final start = DateTime(2026, 12, 1);
  DateTime at(int days) => start.add(Duration(days: days));
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    await AccountRepository(db).ensureDefaultCashAccount();
  });
  tearDown(() => db.close());
  Future<void> add(int i, {bool normal = true, DateTime? date}) async {
    await db.customInsert(
      '''
      INSERT INTO transactions
      (id,type,amount_minor,account_id,category_id,date,created_at)
      VALUES (?, 'expense',100, (SELECT id FROM accounts LIMIT 1),
      (SELECT id FROM categories WHERE type = ? LIMIT 1), ?, ?)
    ''',
      variables: [
        Variable(i),
        Variable(normal ? 'expense' : 'debt_loan'),
        Variable((date ?? at(1)).millisecondsSinceEpoch),
        Variable(at(1).millisecondsSinceEpoch),
      ],
    );
  }

  Future<void> mark() async => ProPromotion.recordOnboardingCompleted(
    await SharedPreferences.getInstance(),
    now: start,
  );
  test('empty default cash counts as fresh; old ledger does not', () async {
    expect(await ProPromotion.isFreshDatabase(db), isTrue);
    await add(1);
    expect(await ProPromotion.isFreshDatabase(db), isFalse);
  });
  test('existing install never gets a marker retroactively', () async {
    SharedPreferences.setMockInitialValues({Onboarding.doneKey: true});
    await Onboarding.finish(sawBackup: false, freshForPromotion: true);
    expect(
      (await SharedPreferences.getInstance()).containsKey(
        ProPromotion.completedKey,
      ),
      isFalse,
    );
    for (var i = 1; i <= 5; i++) await add(i);
    expect(await ProPromotion.qualify(db, now: at(10)), isNull);
  });
  test('wait 48 hours and five genuine entries, ignore adjustments and old imports', () async {
    await mark();
    for (var i = 1; i <= 4; i++) await add(i);
    await add(5, normal: false);
    await add(6, date: start.subtract(const Duration(days: 1)));
    expect(await ProPromotion.qualify(db, now: at(2)), isNull);
    await add(7);
    expect(await ProPromotion.qualify(db, now: at(1)), isNull);
    expect(await ProPromotion.qualify(db, now: at(2)), isNotNull);
  });
  test(
    'only actual viewed offers count, cooldown starts at dismissal, cap two',
    () async {
      await mark();
      for (var i = 1; i <= 5; i++) await add(i);
      final ignored = await ProPromotion.qualify(db, now: at(2));
      expect(ignored, isNotNull);
      final visit = (await ProPromotion.qualify(db, now: at(2)))!;
      await visit.shown(now: at(2));
      await visit.shown(now: at(2));
      await visit.dismissed(now: at(3));
      for (var i = 6; i <= 8; i++) await add(i);
      expect(await ProPromotion.qualify(db, now: at(9)), isNull);
      final second = (await ProPromotion.qualify(db, now: at(10)))!;
      await second.shown(now: at(10));
      for (var i = 9; i <= 11; i++) await add(i);
      expect(await ProPromotion.qualify(db, now: at(18)), isNull);
    },
  );
}
