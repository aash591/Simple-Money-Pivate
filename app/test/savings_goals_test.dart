import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/backup/data_transfer.dart';
import 'package:simple_money/data/backup/drive_client.dart';
import 'package:simple_money/data/backup/sync_engine.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/backup/sync_restore.dart';
import 'package:simple_money/data/backup/sync_schema.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/savings_goal_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/saved_savings_goal.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/more/savings_goals/savings_goals_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:simple_money/ui/components/glass_button.dart';

import 'multi_device_sync_test.dart' show MemoryDrive;
import 'preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SavingsGoalRepository repo;
  late AccountStore accounts;
  late CategoryStore categories;
  late TransactionStore transactions;
  late int cash;
  final now = DateTime(2026, 12, 25);
  final deadline = DateTime(2027, 1, 24);

  SavingsGoalDraft draft({
    String name = 'Emergency fund',
    int target = 120000,
    int saved = 30000,
    String code = 'INR',
    int digits = 2,
    int? account,
    DateTime? end,
  }) => SavingsGoalDraft(
    name: name,
    currency: code,
    digits: digits,
    targetMinor: target,
    savedMinor: saved,
    deadline: end ?? deadline,
    funding: account == null ? GoalFunding.manual : GoalFunding.linked,
    accountId: account,
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    repo = SavingsGoalRepository(db);
    accounts = AccountStore(AccountRepository(db));
    categories = CategoryStore(CategoryRepository(db));
    transactions = TransactionStore(TransactionRepository(db), accounts);
    await accounts.load();
    await categories.load();
    await transactions.load();
    await accounts.save(
      name: 'Savings bank',
      currency: 'INR',
      digits: 2,
      openingBalance: 45000,
    );
    cash = accounts.accounts.single.id;
    ProController.enforceLimits = true;
    ProController.instance.subscribed = false;
  });
  tearDown(() async {
    ProController.enforceLimits = true;
    ProController.instance.subscribed = false;
    accounts.dispose();
    categories.dispose();
    transactions.dispose();
    await db.close();
  });

  test('exact manual savings, calendar deadline, edit/complete/archive/delete without ledger changes', () async {
    final id = await repo.save(draft(), now: now);
    var g = (await repo.load()).single;
    expect(g.id, id);
    expect(g.savedMinor, 30000);
    expect(g.remainingMinor, 90000);
    expect(g.daysLeft(now), 30);
    expect(g.estimate(now)!.dailyMinor, 3000);
    expect(g.estimate(now)!.weeklyMinor, 18000);
    expect(g.estimate(now)!.monthlyMinor, 90000);
    await expectLater(
      repo.finish(g, completed: true, now: now),
      throwsStateError,
    );
    await repo.save(draft(saved: 120001), existing: g, now: now);
    g = (await repo.load()).single;
    expect(g.reached, isTrue);
    expect(g.progress, 1);
    await repo.finish(g, completed: true, now: now);
    g = (await repo.load()).single;
    expect(g.status, GoalStatus.completed);
    expect(g.savedMinor, 120001);
    expect(g.estimate(now), isNull);
    await repo.delete(g);
    expect(await repo.load(), isEmpty);
    final wallet = (await AccountRepository(db).load()).single;
    expect(wallet.balanceMinor, 45000);
    expect(await TransactionRepository(db).load(), isEmpty);
  });
  test(
    'validation, stale edit, overdue saved amounts and exact zero-digit math',
    () async {
      await expectLater(
        repo.save(draft(target: 0), now: now),
        throwsArgumentError,
      );
      await expectLater(
        repo.save(draft(saved: -1), now: now),
        throwsArgumentError,
      );
      await expectLater(
        repo.save(draft(end: now.subtract(const Duration(days: 1))), now: now),
        throwsArgumentError,
      );
      await expectLater(
        repo.save(draft(code: 'INR', digits: 5), now: now),
        throwsArgumentError,
      );
      await repo.save(
        draft(
          code: 'JPY',
          digits: 0,
          target: 101,
          saved: 0,
          end: now.add(const Duration(days: 3)),
        ),
        now: now,
      );
      final g = (await repo.load()).single;
      expect(g.estimate(now)!.dailyMinor, 34);
      final later = now.add(const Duration(days: 5));
      expect(g.estimate(later), isNull);
      await repo.save(
        draft(code: 'JPY', digits: 0, target: 101, saved: 25, end: g.deadline),
        existing: g,
        now: later,
      );
      expect((await repo.load()).single.savedMinor, 25);
      await expectLater(repo.delete(g), throwsStateError);
    },
  );
  test('reservations share real account money, reject overbooking, shortfall and release preserve ledger', () async {
    SavingsGoalDraft reserve(String name, int amount) => SavingsGoalDraft(
      name: name,
      currency: 'INR',
      digits: 2,
      targetMinor: 50000,
      savedMinor: amount,
      deadline: deadline,
      funding: GoalFunding.reserved,
      accountId: cash,
    );
    final first = await repo.save(reserve('Emergency', 20000), now: now);
    final second = await repo.save(reserve('Trip', 10000), now: now);
    var summary = await repo.allocationFor(accounts.byId(cash)!);
    expect(summary.reserved, 30000);
    expect(summary.available, 15000);
    await expectLater(
      repo.save(reserve('Too much', 15001), now: now),
      throwsArgumentError,
    );
    await expectLater(
      repo.save(draft(account: cash), now: now),
      throwsArgumentError,
    );
    await db.customUpdate(
      'UPDATE accounts SET balance_minor=25000 WHERE id=?',
      variables: [Variable(cash)],
    );
    final goals = await repo.load();
    expect(goals.firstWhere((g) => g.id == first).savedMinor, 20000);
    final trip = goals.firstWhere((g) => g.id == second);
    expect(trip.savedMinor, 5000);
    expect(trip.shortfallMinor, 5000);
    expect(trip.accountShortfallMinor, 5000);
    await expectLater(
      repo.save(reserve('Trip', 11000), existing: trip, now: now),
      throwsArgumentError,
    );
    await repo.save(reserve('Trip', 5000), existing: trip, now: now);
    final account = (await AccountRepository(db).load()).single;
    summary = await repo.allocationFor(account);
    expect(summary.reserved, 25000);
    expect(summary.shortfall, 0);
    expect(account.balanceMinor, 25000);
    expect(await TransactionRepository(db).load(), isEmpty);
    final backup = parseLedgerExport(await exportLedger(db));
    expect(backup.schemaVersion, 63);
    expect(
      backup.tables['savings_goals']!.every((r) => r['funding'] == 'reserved'),
      isTrue,
    );
    await repo.finish(
      (await repo.load()).firstWhere((g) => g.id == first),
      completed: false,
      now: now,
    );
    expect((await repo.allocationFor(account)).available, 20000);
  });

  test('linked balance updates, negative clamps, one live link, archive frees account', () async {
    await repo.save(draft(account: cash), now: now);
    var g = (await repo.load()).single;
    expect(g.savedMinor, 45000);
    expect(g.linkState, GoalLinkState.available);
    await expectLater(
      repo.save(
        draft(name: 'Second', account: cash),
        now: now,
      ),
      throwsArgumentError,
    );
    await expectLater(
      db.customInsert(
        """
      INSERT INTO savings_goals(name,currency,digits,target_minor,deadline,funding,account_id,created_at,updated_at)
      VALUES('Direct duplicate','INR',2,100,'2027-01-24','linked',?,1,1)
    """,
        variables: [Variable(cash)],
      ),
      throwsA(anything),
    );
    await db.customUpdate(
      'UPDATE accounts SET balance_minor=-200 WHERE id=?',
      variables: [Variable(cash)],
    );
    expect((await repo.load()).single.savedMinor, 0);
    await db.customUpdate(
      'UPDATE accounts SET balance_minor=55000 WHERE id=?',
      variables: [Variable(cash)],
    );
    g = (await repo.load()).single;
    await repo.finish(g, completed: false, now: now);
    await repo.save(
      draft(name: 'Next', account: cash),
      now: now,
    );
    await db.customUpdate(
      'UPDATE accounts SET balance_minor=70000 WHERE id=?',
      variables: [Variable(cash)],
    );
    final all = await repo.load();
    expect(all.first.savedMinor, 70000);
    expect(all.last.savedMinor, 55000);
    expect(all.last.status, GoalStatus.archived);
    expect(await TransactionRepository(db).load(), isEmpty);
  });
  test('archived/deleted/changed-currency account has no phantom progress; recover manually', () async {
    await repo.save(draft(account: cash), now: now);
    await db.customUpdate(
      'UPDATE accounts SET archived_at=? WHERE id=?',
      variables: [Variable(now.millisecondsSinceEpoch), Variable(cash)],
    );
    var g = (await repo.load()).single;
    expect(g.linkState, GoalLinkState.unavailable);
    expect(g.savedMinor, 0);
    expect(g.estimate(now), isNull);
    await db.customUpdate(
      'UPDATE accounts SET archived_at=NULL,currency=? WHERE id=?',
      variables: [const Variable('USD'), Variable(cash)],
    );
    expect((await repo.load()).single.savedMinor, 0);
    await db.customUpdate(
      'DELETE FROM accounts WHERE id=?',
      variables: [Variable(cash)],
    );
    g = (await repo.load()).single;
    expect(g.linkState, GoalLinkState.unavailable);
    await repo.save(draft(saved: 25000), existing: g, now: now);
    expect((await repo.load()).single.savedMinor, 25000);
  });
  test(
    'credit and broker links rejected, currency and precision exact',
    () async {
      Future<int> add(
        String name,
        AccountType type, {
        bool broker = false,
        String code = 'INR',
        int digits = 2,
      }) => AccountRepository(db).save(
        name: name,
        type: type,
        broker: broker,
        currency: code,
        digits: digits,
        openingBalance: 10000,
      );
      final card = await add('Card', AccountType.creditCard);
      final broker = await add('Broker', AccountType.bank, broker: true);
      final foreign = await add('Foreign', AccountType.bank, code: 'USD');
      for (final id in [card, broker, foreign])
        await expectLater(
          repo.save(draft(account: id), now: now),
          throwsArgumentError,
        );
      await repo.save(
        draft(account: foreign, code: 'USD'),
        now: now,
      );
      expect((await repo.load()).single.savedMinor, 10000);
    },
  );

  Future<SyncBackup> section(
    AppDatabase source,
    String table,
    MemoryDrive drive,
    int sequence,
  ) async {
    final sync = SyncRepository(source);
    final built = await sync.buildSection(table, sequence);
    final raw = jsonDecode(utf8.decode(gzip.decode(built.bytes))) as Map;
    final mirror = raw['mirrorId'] as String;
    final file = MirrorFile(
      id: '$mirror-$table-$sequence',
      mirrorId: mirror,
      sequence: sequence,
      modified: now,
      section: table,
      rows: built.rows,
    );
    drive.files[file.id] = SyncBatch(
      fileId: file.id,
      mirrorId: mirror,
      sequence: sequence,
      payload: built.bytes,
      checksum: 'fixture',
      section: table,
      rows: built.rows,
    );
    return readFile(drive, file, null);
  }

  test('offline reservations merge without double counting or deleting either goal', () async {
    final other = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(other.close);
    final drive = MemoryDrive();
    final otherGoals = SavingsGoalRepository(other);
    final otherSync = SyncRepository(other);
    final sync = SyncRepository(db);
    await otherSync.mergeSnapshot(
      'source/accounts',
      1,
      await section(db, 'accounts', drive, 1),
    );
    SavingsGoalDraft reserve(String name) => SavingsGoalDraft(
      name: name,
      currency: 'INR',
      digits: 2,
      targetMinor: 50000,
      savedMinor: 30000,
      deadline: deadline,
      funding: GoalFunding.reserved,
      accountId: cash,
    );
    await repo.save(reserve('Phone A'), now: now);
    await otherGoals.save(reserve('Phone B'), now: now);
    final a = await section(db, 'savings_goals', drive, 2);
    final b = await section(other, 'savings_goals', drive, 2);
    await otherSync.mergeSnapshot('source/savings_goals', 2, a);
    await sync.mergeSnapshot('other/savings_goals', 2, b);
    for (final r in [repo, otherGoals]) {
      final goals = await r.load();
      expect(goals.length, 2);
      expect(goals.fold<int>(0, (sum, g) => sum + g.recordedMinor), 60000);
      expect(goals.fold<int>(0, (sum, g) => sum + g.savedMinor), 45000);
      expect(goals.fold<int>(0, (sum, g) => sum + g.shortfallMinor), 15000);
      expect(goals.every((g) => g.accountShortfallMinor == 15000), isTrue);
    }
    final backup = parseLedgerExport(await exportLedger(db));
    final restore = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(restore.close);
    final syncRestore = SyncRepository(restore);
    await syncRestore.connect('test@example.invalid', 'synthetic');
    await SyncEngine(
      syncRestore,
      openTransport: (_) => throw StateError('Offline test'),
    ).restore(backup);
    final restored = await SavingsGoalRepository(restore).load();
    expect(restored.length, 2);
    expect(restored.fold<int>(0, (sum, g) => sum + g.savedMinor), 45000);
    expect(
      (await AccountRepository(restore).load()).single.balanceMinor,
      45000,
    );
  });

  test(
    'goal icon persists across progress updates, export and v62 migration',
    () async {
      final dir = await Directory.systemTemp.createTemp('goal-icon-');
      addTearDown(() => dir.delete(recursive: true));
      final path = File('${dir.path}/ledger.sqlite');
      final old = AppDatabase(NativeDatabase(path), false);
      final oldRepo = SavingsGoalRepository(old);
      final id = await oldRepo.save(draft(), now: now);
      await old.customStatement('DROP VIEW savings_goal_links');
      await old.customStatement('DROP INDEX savings_goals_account');
      await old.customStatement(
        'ALTER TABLE savings_goals RENAME TO old_goal_icon_fixture',
      );
      await old.customStatement("""
      CREATE TABLE savings_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
        currency TEXT NOT NULL, digits INTEGER NOT NULL, target_minor INTEGER NOT NULL,
        saved_minor INTEGER NOT NULL DEFAULT 0, deadline TEXT,
        funding TEXT NOT NULL CHECK(funding IN ('manual','linked','reserved')), account_id INTEGER,
        account_label TEXT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL, CHECK(funding!='manual' OR account_id IS NULL))
    """);
      await old.customStatement(
        'INSERT INTO savings_goals SELECT id,name,currency,digits,target_minor,saved_minor,deadline,funding,account_id,account_label,status,created_at,updated_at FROM old_goal_icon_fixture',
      );
      await old.customStatement('DROP TABLE old_goal_icon_fixture');
      await old.customStatement(
        "CREATE VIEW savings_goal_links AS SELECT account_id,MIN(id) AS goal_id FROM savings_goals WHERE funding='linked' AND status='active' AND account_id IS NOT NULL GROUP BY account_id",
      );
      await old.customStatement('PRAGMA user_version=62');
      await old.close();
      final upgraded = AppDatabase(NativeDatabase(path), false);
      addTearDown(upgraded.close);
      final repo = SavingsGoalRepository(upgraded);
      final goal = (await repo.load()).single;
      expect(goal.id, id);
      expect(goal.icon, 'deposit');
      SavingsGoalDraft update({String? icon, int? saved}) => SavingsGoalDraft(
        name: goal.name,
        currency: goal.currency,
        digits: goal.digits,
        targetMinor: goal.targetMinor,
        savedMinor: saved ?? goal.savedMinor,
        deadline: goal.deadline,
        funding: goal.funding,
        icon: icon,
      );
      await repo.save(
        update(icon: 'laptop'),
        existing: goal,
        now: now,
      );
      final edited = (await repo.load()).single;
      expect(edited.icon, 'laptop');
      await repo.save(update(saved: 500), existing: edited, now: now);
      expect((await repo.load()).single.icon, 'laptop');
      expect(
        parseLedgerExport(await exportLedger(upgraded))
            .tables['savings_goals']!
            .single['icon'],
        'laptop',
      );
    },
  );

  test('v60 savings table migration preserves manual and linked data, sync versions and ledger', () async {
    final dir = await Directory.systemTemp.createTemp('savings-goals-v60-');
    addTearDown(() => dir.delete(recursive: true));
    final path = File('${dir.path}/ledger.sqlite');
    final old = AppDatabase(NativeDatabase(path), false);
    final accountId = await AccountRepository(old).save(
      name: 'Old account',
      currency: 'INR',
      digits: 2,
      openingBalance: 45000,
    );
    final oldRepo = SavingsGoalRepository(old);
    final manualId = await oldRepo.save(draft(), now: now);
    final linkedId = await oldRepo.save(
      draft(name: 'Dedicated', account: accountId),
      now: now,
    );
    // Construct the actual previous checked table, retaining existing sync metadata.
    await old.customStatement('DROP VIEW savings_goal_links');
    await old.customStatement('DROP INDEX savings_goals_account');
    await old.customStatement(
      'ALTER TABLE savings_goals RENAME TO new_goal_fixture',
    );
    await old.customStatement("""
      CREATE TABLE savings_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
        currency TEXT NOT NULL, digits INTEGER NOT NULL,
        target_minor INTEGER NOT NULL, saved_minor INTEGER NOT NULL DEFAULT 0,
        deadline TEXT NOT NULL, funding TEXT NOT NULL CHECK(funding IN ('manual','linked')),
        account_id INTEGER, account_label TEXT, status TEXT NOT NULL DEFAULT 'active',
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
        CHECK(funding='linked' OR account_id IS NULL))
    """);
    await old.customStatement(
      'INSERT INTO savings_goals SELECT id,name,currency,digits,target_minor,saved_minor,deadline,funding,account_id,account_label,status,created_at,updated_at FROM new_goal_fixture',
    );
    await old.customStatement('DROP TABLE new_goal_fixture');
    await old.customStatement(
      "CREATE VIEW savings_goal_links AS SELECT account_id,MIN(id) AS goal_id FROM savings_goals WHERE funding='linked' AND status='active' AND account_id IS NOT NULL GROUP BY account_id",
    );
    final prior = await old
        .customSelect(
          "SELECT * FROM sync_row_meta WHERE table_name='savings_goals' ORDER BY record_key",
        )
        .get();
    await old.customStatement('PRAGMA user_version=60');
    await old.close();
    final upgraded = AppDatabase(NativeDatabase(path), false);
    addTearDown(upgraded.close);
    final repository = SavingsGoalRepository(upgraded);
    final goals = await repository.load();
    expect(goals.firstWhere((g) => g.id == manualId).savedMinor, 30000);
    expect(goals.firstWhere((g) => g.id == linkedId).savedMinor, 45000);
    final after = await upgraded
        .customSelect(
          "SELECT * FROM sync_row_meta WHERE table_name='savings_goals' ORDER BY record_key",
        )
        .get();
    expect(after.map((r) => r.data), prior.map((r) => r.data));
    await repository.finish(
      goals.firstWhere((g) => g.id == linkedId),
      completed: false,
      now: now,
    );
    await repository.save(
      SavingsGoalDraft(
        name: 'Reserved',
        currency: 'INR',
        digits: 2,
        targetMinor: 60000,
        savedMinor: 25000,
        deadline: deadline,
        funding: GoalFunding.reserved,
        accountId: accountId,
      ),
      now: now,
    );
    expect(
      (await AccountRepository(upgraded).load()).single.balanceMinor,
      45000,
    );
    expect(await TransactionRepository(upgraded).load(), isEmpty);
  });

  test('v61 migration keeps dated reservation; no-date goals sync and restore exactly', () async {
    final dir = await Directory.systemTemp.createTemp('savings-goals-v61-');
    addTearDown(() => dir.delete(recursive: true));
    final path = File('${dir.path}/ledger.sqlite');
    final old = AppDatabase(NativeDatabase(path), false);
    final accountId = await AccountRepository(old).save(
      name: 'Existing bank',
      currency: 'INR',
      digits: 2,
      openingBalance: 90000,
    );
    final oldRepo = SavingsGoalRepository(old);
    SavingsGoalDraft reserve(String name, DateTime? end, int saved) =>
        SavingsGoalDraft(
          name: name,
          currency: 'INR',
          digits: 2,
          targetMinor: 120000,
          savedMinor: saved,
          deadline: end,
          funding: GoalFunding.reserved,
          accountId: accountId,
        );
    final datedId = await oldRepo.save(
      reserve('Dated', deadline, 20000),
      now: now,
    );
    await old.customStatement('DROP VIEW savings_goal_links');
    await old.customStatement('DROP INDEX savings_goals_account');
    await old.customStatement(
      'ALTER TABLE savings_goals RENAME TO goal_fixture_v62',
    );
    await old.customStatement("""
      CREATE TABLE savings_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
        currency TEXT NOT NULL, digits INTEGER NOT NULL, target_minor INTEGER NOT NULL,
        saved_minor INTEGER NOT NULL DEFAULT 0, deadline TEXT NOT NULL CHECK(length(deadline)=10),
        funding TEXT NOT NULL CHECK(funding IN ('manual','linked','reserved')), account_id INTEGER,
        account_label TEXT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL, CHECK(funding!='manual' OR account_id IS NULL))
    """);
    await old.customStatement(
      'INSERT INTO savings_goals SELECT id,name,currency,digits,target_minor,saved_minor,deadline,funding,account_id,account_label,status,created_at,updated_at FROM goal_fixture_v62',
    );
    await old.customStatement('DROP TABLE goal_fixture_v62');
    await old.customStatement(
      "CREATE VIEW savings_goal_links AS SELECT account_id,MIN(id) AS goal_id FROM savings_goals WHERE funding='linked' AND status='active' AND account_id IS NOT NULL GROUP BY account_id",
    );
    await old.customStatement('PRAGMA user_version=61');
    await old.close();
    final upgraded = AppDatabase(NativeDatabase(path), false);
    addTearDown(upgraded.close);
    final goals = SavingsGoalRepository(upgraded);
    final dated = (await goals.load()).single;
    expect(dated.id, datedId);
    expect(dated.deadline, deadline);
    expect(dated.savedMinor, 20000);
    expect(dated.estimate(now)!.weeklyMinor, 20000);
    final open = await goals.save(reserve('No date', null, 15000), now: now);
    final noDate = (await goals.load()).firstWhere((g) => g.id == open);
    expect(noDate.deadline, isNull);
    expect(noDate.daysLeft(now), isNull);
    expect(noDate.estimate(now), isNull);
    await goals.save(reserve('Dated', null, 20000), existing: dated, now: now);
    final backup = parseLedgerExport(await exportLedger(upgraded));
    expect(backup.schemaVersion, 63);
    expect(
      backup.tables['savings_goals']!.every((g) => g['deadline'] == null),
      isTrue,
    );
    final restored = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(restored.close);
    final sync = SyncRepository(restored);
    await sync.connect('test@example.invalid', 'synthetic');
    await SyncEngine(
      sync,
      openTransport: (_) => throw StateError('Offline test'),
    ).restore(backup);
    final restoredGoals = await SavingsGoalRepository(restored).load();
    expect(restoredGoals.length, 2);
    expect(
      restoredGoals.every((g) => g.deadline == null && g.estimate(now) == null),
      isTrue,
    );
    expect(restoredGoals.fold<int>(0, (sum, g) => sum + g.savedMinor), 35000);
    expect(
      (await AccountRepository(restored).load()).single.balanceMinor,
      90000,
    );
  });

  test('v62 goals section only; old common section exact schema 58 and v62 read/merge, two-device link conflict lossless', () async {
    final other = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(other.close);
    final otherGoals = SavingsGoalRepository(other),
        otherSync = SyncRepository(other),
        sync = SyncRepository(db);
    final drive = MemoryDrive();
    final common = await section(db, 'accounts', drive, 1);
    expect(common.schemaVersion, 58);
    expect(common.tables['accounts']!.single['id'], cash);
    // Frozen v58 table inventory and schema-version guard: common section is
    // accepted, unknown standalone goals section is filtered from listing.
    final v58Tables = syncTables.keys
        .where((t) => t != 'savings_goals')
        .toSet();
    expect(
      v58Tables.contains('accounts') && common.schemaVersion <= 58,
      isTrue,
    );
    await otherSync.mergeSnapshot('source/accounts', 1, common);
    await repo.save(
      draft(name: 'Phone one', account: cash),
      now: now,
    );
    await otherGoals.save(
      draft(name: 'Phone two', account: cash),
      now: now,
    );
    final a = await section(db, 'savings_goals', drive, 2);
    final b = await section(other, 'savings_goals', drive, 2);
    expect(a.schemaVersion, 63);
    expect(v58Tables.contains('savings_goals'), isFalse);
    expect(a.tables['savings_goals']!.single['name'], 'Phone one');
    await otherSync.mergeSnapshot('source/savings_goals', 2, a);
    await sync.mergeSnapshot('other/savings_goals', 2, b);
    for (final r in [repo, otherGoals]) {
      final goals = await r.load();
      expect(goals.length, 2);
      expect(
        goals.where((g) => g.linkState == GoalLinkState.available).single.id,
        goals.map((g) => g.id).reduce((a, b) => a < b ? a : b),
      );
      expect(goals.fold(0, (sum, g) => sum + g.savedMinor), 45000);
      expect(
        goals
            .where((g) => g.linkState == GoalLinkState.conflict)
            .single
            .savedMinor,
        0,
      );
    }
    final losing = (await repo.load()).firstWhere((g) => g.needsRecovery);
    await repo.save(
      draft(name: losing.name, saved: 12000),
      existing: losing,
      now: now,
    );
    expect(
      (await repo.load())
          .where((g) => g.funding == GoalFunding.manual)
          .single
          .savedMinor,
      12000,
    );
  });

  test('old backup preserves manual and linked goals, same identity retained, unrelated same ID detached', () async {
    await repo.save(draft(), now: now);
    await repo.save(
      draft(name: 'Linked', account: cash),
      now: now,
    );
    final exported = jsonDecode(utf8.decode(await exportLedger(db))) as Map;
    exported['schemaVersion'] = 58;
    final tables = exported['tables'] as Map;
    tables.remove('savings_goals');
    final sync = SyncRepository(db);
    final engine = SyncEngine(
      sync,
      openTransport: (_) => throw StateError('Offline test'),
    );
    await sync.connect('test@example.invalid', 'synthetic');
    await engine.restore(
      parseLedgerExport(Uint8List.fromList(utf8.encode(jsonEncode(exported)))),
    );
    expect((await repo.load()).length, 2);
    expect(
      (await repo.load())
          .firstWhere((g) => g.funding == GoalFunding.linked)
          .savedMinor,
      45000,
    );
    (tables['accounts'] as List).first['name'] = 'Unrelated account';
    (tables['accounts'] as List).first['balance_minor'] = 999999;
    await engine.restore(
      parseLedgerExport(Uint8List.fromList(utf8.encode(jsonEncode(exported)))),
    );
    final linked = (await repo.load()).firstWhere(
      (g) => g.funding == GoalFunding.linked,
    );
    expect(linked.savedMinor, 0);
    expect(linked.accountId, isNull);
    expect(linked.linkState, GoalLinkState.unavailable);
    expect(
      (await repo.load())
          .firstWhere((g) => g.funding == GoalFunding.manual)
          .savedMinor,
      30000,
    );
  });

  test('v62 export/restore round-trip and explicit wipe, goal-only data detectable', () async {
    final source = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(source.close);
    await SavingsGoalRepository(source)
        .save(draft(name: 'Source goal'), now: now);
    final sourceSync = SyncRepository(source);
    expect(await sourceSync.hasLedgerData(), isTrue);
    final backup = parseLedgerExport(await exportLedger(source));
    expect(backup.schemaVersion, 63);
    expect(backup.hasLedgerData, isTrue);
    expect(backup.count('savings_goals'), 1);
    await repo.save(draft(name: 'Existing'), now: now);
    final sync = SyncRepository(db);
    final engine = SyncEngine(
      sync,
      openTransport: (_) => throw StateError('Offline test'),
    );
    await sync.connect('test@example.invalid', 'synthetic');
    await engine.restore(backup);
    await engine.restore(backup);
    expect((await repo.load()).single.name, 'Source goal');
    expect((await repo.load()).single.savedMinor, 30000);
    // Explicit wipe vs a legacy export with no schema version.
    await engine.restore(
      SyncBackup(
        mirrorId: 'legacy',
        updatedAt: now,
        schemaVersion: 0,
        tables: {},
      ),
    );
    expect((await repo.load()).single.name, 'Source goal');
    await engine.eraseDevice();
    expect(await repo.load(), isEmpty);
  });

  test(
    'streamed v62 restore replaces goals when section is explicitly present',
    () async {
      final other = AppDatabase(NativeDatabase.memory(), false);
      addTearDown(other.close);
      await SavingsGoalRepository(other)
          .save(draft(name: 'Remote goal'), now: now);
      final drive = MemoryDrive();
      await section(other, 'accounts', drive, 1);
      await section(other, 'savings_goals', drive, 2);
      final backup = await findLatestBackup(drive);
      expect(backup, isNotNull);
      expect(backup!.schemaVersion, 63);
      expect(backup.count('savings_goals'), 1);
      await repo.save(draft(name: 'Local existing'), now: now);
      final sync = SyncRepository(db);
      await sync.connect('test@example.invalid', 'synthetic');
      final engine = SyncEngine(sync, openTransport: (_) async => drive);
      await engine.restore(backup);
      expect((await repo.load()).single.name, 'Remote goal');
    },
  );

  test(
    'v58 disk migration creates goals index/view and preserves existing ledger',
    () async {
      final dir = await Directory.systemTemp.createTemp('savings-goals-v58-');
      addTearDown(() => dir.delete(recursive: true));
      final path = File('${dir.path}/ledger.sqlite');
      final old = AppDatabase(NativeDatabase(path), false);
      final id = await AccountRepository(old).save(
        name: 'Old wallet',
        currency: 'INR',
        digits: 2,
        openingBalance: 67890,
      );
      await old.customStatement('DROP VIEW savings_goal_links');
      await old.customStatement('DROP TABLE savings_goals');
      await old.customStatement('DROP TABLE scoped_sync_state');
      await old.customStatement('DROP TABLE scoped_sync_files');
      await old.customStatement('DROP TABLE scoped_retired_writers');
      await old.customStatement('DROP TABLE scoped_recovery_copies');
      await old.customStatement('PRAGMA user_version=58');
      await old.close();
      final upgraded = AppDatabase(NativeDatabase(path), false);
      addTearDown(upgraded.close);
      expect(
        (await AccountRepository(upgraded).load()).single.balanceMinor,
        67890,
      );
      expect(
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version'),
        63,
      );
      final goalRepo = SavingsGoalRepository(upgraded);
      await goalRepo.save(draft(account: id), now: now);
      expect((await goalRepo.load()).single.savedMinor, 67890);
    },
  );

  testWidgets('More entry locked and existing data preserved when free', (
    tester,
  ) async {
    await tester.runAsync(() => repo.save(draft(), now: now));
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: Scaffold(
          body: MoreScreen(
            store: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Savings goals'));
    await tester.tap(find.text('Savings goals'));
    for (
      var i = 0;
      i < 20 && find.text('Emergency fund').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Explore Pro'), findsOneWidget);
    expect(find.text('Emergency fund'), findsOneWidget);
    expect(find.text('New goal'), findsNothing);
    await tester.tap(find.text('Emergency fund'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.text('Edit goal').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Edit goal'), findsOneWidget);
    expect(find.text('Per week'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'linked goal selection and completion/deletion only change the goal',
    (tester) async {
      ProController.instance.subscribed = true;
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: SavingsGoalsScreen(
            accounts: accounts,
            repository: repo,
            now: now,
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 70));
        }
        expect(finder, findsOneWidget);
        await tester.pumpAndSettle();
      }

      await waitFor(find.text('New goal'));
      await tester.tap(find.text('New goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Give this goal a name.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('goal-name')), 'Rainy day');
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a positive target amount.'), findsOneWidget);
      for (final digit in '400'.split('')) {
        final key = find.descendant(
          of: find.byKey(const Key('goal-target-keypad')),
          matching: find.text(digit),
        );
        await tester.ensureVisible(key);
        await tester.pumpAndSettle();
        expect(key.hitTestable(), findsOneWidget);
        await tester.tap(key);
        await tester.pump();
      }
      for (final digit in '.25'.split('')) {
        final key = find.descendant(
          of: find.byKey(const Key('goal-target-keypad')),
          matching: find.text(digit),
        );
        await tester.ensureVisible(key);
        await tester.pumpAndSettle();
        expect(key.hitTestable(), findsOneWidget);
        await tester.tap(key);
        await tester.pumpAndSettle();
      }
      expect(find.text('₹400.25'), findsOneWidget);
      final delete = find.descendant(
        of: find.byKey(const Key('goal-target-keypad')),
        matching: find.bySemanticsLabel('Delete'),
      );
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(delete);
        await tester.pumpAndSettle();
        await tester.tap(delete);
        await tester.pumpAndSettle();
      }
      expect(find.text('₹400'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.text('The goal details you entered will not be saved.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('goal-target')),
          matching: find.text('₹400'),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Rainy day'), findsOneWidget);
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('goal-target')),
          matching: find.text('₹400'),
        ),
        findsOneWidget,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Choose the linked account'), findsOneWidget);
      await tester.ensureVisible(find.text('Set aside from account'));
      await tester.tap(find.text('Set aside from account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dedicated savings account'));
      await tester.pumpAndSettle();
      final chooser = find.text('Choose a cash or bank account');
      await tester.ensureVisible(chooser);
      await tester.tap(chooser);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Savings bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Review your goal'), findsOneWidget);
      expect(await tester.runAsync(repo.load), isEmpty);
      final save = find.byKey(const Key('save-savings-goal'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      final row = find.descendant(
        of: find.byType(SavingsGoalsScreen),
        matching: find.text('Rainy day'),
      );
      await waitFor(row);
      final created = (await tester.runAsync(() => repo.load()))!.single;
      expect(created.icon, 'deposit');
      expect(created.funding, GoalFunding.linked);
      expect(created.savedMinor, 45000);
      await tester.tap(row);
      await waitFor(find.text('Mark complete'));
      await tester.ensureVisible(find.text('Mark complete'));
      await tester.tap(find.text('Mark complete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, 'Complete'));
      await waitFor(find.text('Completed'));
      final closed = (await tester.runAsync(() => repo.load()))!.single;
      expect(closed.status, GoalStatus.completed);
      expect(closed.savedMinor, 45000);
      await tester.tap(find.byTooltip('Goal options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, 'Delete'));
      await waitFor(find.text('New goal'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => repo.load()), isEmpty);
      expect(
        (await tester.runAsync(() => AccountRepository(db).load()))!
            .single
            .balanceMinor,
        45000,
      );
      expect(
        await tester.runAsync(() => TransactionRepository(db).load()),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Broken account link is shown as unknown progress, and can be recovered after Pro expires',
    (tester) async {
      ProController.instance.subscribed = true;
      await tester.runAsync(() async {
        await repo.save(draft(account: cash), now: now);
        await db.customUpdate(
          'UPDATE accounts SET archived_at=? WHERE id=?',
          variables: [Variable(now.millisecondsSinceEpoch), Variable(cash)],
        );
      });
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: SavingsGoalsScreen(
            accounts: accounts,
            repository: repo,
            now: now,
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(finder, findsOneWidget);
        await tester.pumpAndSettle();
      }

      await waitFor(find.text('Emergency fund'));
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      await tester.tap(find.text('Emergency fund'));
      await waitFor(find.text('Recover link'));
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('Mark complete'), findsNothing);
      ProController.instance.subscribed = false;
      ProController.instance.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Recover link'), findsOneWidget);
      expect(find.text('Per week'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Record savings updates only tracked progress and rejects negative totals',
    (tester) async {
      ProController.instance.subscribed = true;
      await tester.runAsync(() => repo.save(draft(), now: now));
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: SavingsGoalsScreen(
            accounts: accounts,
            repository: repo,
            now: now,
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 35 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 70));
        }
        expect(finder, findsOneWidget);
        await tester.pumpAndSettle();
      }

      await waitFor(find.text('Emergency fund'));
      expect(find.byTooltip('New goal'), findsOneWidget);
      await tester.tap(find.text('Emergency fund'));
      final record = find.text('Record savings');
      await waitFor(record);
      await tester.ensureVisible(record);
      await tester.tap(record);
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('goal-contribution'));
      await tester.enterText(input, '100');
      await tester.tap(find.text('Save'));
      for (var i = 0; i < 35 && input.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 70));
      }
      await waitFor(record);
      expect(
        (await tester.runAsync(() => repo.load()))!.single.savedMinor,
        40000,
      );

      await tester.ensureVisible(record);
      await tester.tap(record);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reduce'));
      await tester.enterText(input, '500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot be negative'), findsOneWidget);
      await tester.enterText(input, '50');
      await tester.tap(find.text('Save'));
      for (var i = 0; i < 35 && input.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 70));
      }
      await waitFor(record);
      expect(
        (await tester.runAsync(() => repo.load()))!.single.savedMinor,
        35000,
      );
      expect(
        (await tester.runAsync(() => AccountRepository(db).load()))!
            .single
            .balanceMinor,
        45000,
      );
      expect(
        await tester.runAsync(() => TransactionRepository(db).load()),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'create manual goal through real paid UI, details narrow/wide screenshots',
    (tester) async {
      ProController.instance.subscribed = true;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      if (const bool.fromEnvironment('GOAL_PREVIEW'))
        await tester.runAsync(loadPreviewFonts);
      Future<void> waitFor(String text) async {
        for (var i = 0; i < 30 && find.text(text).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(find.text(text), findsOneWidget);
      }

      Future<void> render(
        Size size,
        Brightness brightness,
        double scale,
      ) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: SavingsGoalsScreen(
                accounts: accounts,
                repository: repo,
                now: now,
              ),
            ),
          ),
        );
        if ((await tester.runAsync(() => repo.load()))!.isEmpty) {
          await waitFor('New goal');
        } else {
          await waitFor('Holiday');
        }
      }

      Future<void> capture(String label) async {
        if (!const bool.fromEnvironment('GOAL_PREVIEW')) return;
        await tester.pumpAndSettle();
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final img = await b.toImage(pixelRatio: 1.5);
          final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
          await Directory('build/goals_preview').create(recursive: true);
          await File('build/goals_preview/$label.png').writeAsBytes(bytes);
          img.dispose();
        });
      }

      // Wait for DB I/O in real async zone without allowing infinite spinner settle.
      await render(const Size(320, 740), Brightness.dark, 1.3);
      await tester.ensureVisible(find.text('New goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('goal-name')), 'Holiday');
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      for (final digit in '1200'.split('')) {
        final key = find.descendant(
          of: find.byKey(const Key('goal-target-keypad')),
          matching: find.text(digit),
        );
        await tester.ensureVisible(key);
        await tester.pumpAndSettle();
        expect(key.hitTestable(), findsOneWidget);
        await tester.tap(key);
        await tester.pump();
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Set aside from account'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Set aside from account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Track manually'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('goal-saved')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byKey(const Key('goal-saved')), '300');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('goal-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Review your goal'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('save-savings-goal')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-savings-goal')));
      await waitFor('Holiday');
      final goalCard = find.descendant(
        of: find.byType(SavingsGoalsScreen),
        matching: find.text('Holiday'),
      );
      for (var i = 0; i < 30 && goalCard.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      expect(goalCard, findsOneWidget);
      expect(
        (await tester.runAsync(() => repo.load()))!.single.savedMinor,
        30000,
      );
      expect((await tester.runAsync(repo.load))!.single.targetMinor, 120000);
      await tester.ensureVisible(goalCard);
      await capture('phone-list-dark');
      await tester.tap(goalCard);
      for (
        var i = 0;
        i < 30 && find.text('Plan contributions').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
      await capture('phone-dark');
      await tester.ensureVisible(find.text('Record savings'));
      await tester.tap(find.text('Record savings'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('goal-contribution')), '50');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await capture('phone-record-dark');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await render(const Size(1440, 900), Brightness.light, 1);
      for (var i = 0; i < 20 && find.text('Holiday').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      await capture('wide-light');
      expect(tester.takeException(), isNull);
    },
  );
}
