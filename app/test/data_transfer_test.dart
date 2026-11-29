import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/backup/data_transfer.dart';
import 'package:simple_money/data/backup/sync_engine.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/backup/sync_schema.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/state/main_currency_controller.dart';

void main() {
  late AppDatabase db;
  late SyncEngine engine;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory(), false);
    engine = SyncEngine(
      SyncRepository(db),
      openTransport: (_) => throw StateError('No Drive in these tests'),
    );
  });
  tearDown(() => db.close());

  Future<int> addAccount(String name) =>
      AccountRepository(db)
          .save(name: name, currency: 'INR', digits: 2, openingBalance: 100000);

  Future<List<Map<String, Object?>>> rows(
    AppDatabase d,
    String table,
  ) async => [
    for (final row
        in await d
            .customSelect(
              'SELECT * FROM $table ORDER BY ${syncTables[table]!.join(', ')}',
            )
            .get())
      row.data,
  ];

  Future<int> count(AppDatabase d, String table) async =>
      (await d.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  test(
    'currency preference and rate cache are excluded from exports and sync',
    () async {
      SharedPreferences.setMockInitialValues({
        MainCurrencyController.preferenceKey:
            '{"code":"JPY","digits":0,"territory":"JP"}',
      });
      await addAccount('Cash');
      await db.customStatement(
        "INSERT INTO exchange_rates VALUES ('INR', 'USD', 0.0125, '2026-09-18', '2026-09-18')",
      );
      final exported = utf8.decode(await exportLedger(db));
      expect(exported, isNot(contains('exchange_rates')));
      expect(exported, isNot(contains(MainCurrencyController.preferenceKey)));
      expect(syncTables, isNot(contains('exchange_rates')));
      final queued = await db
          .customSelect(
            "SELECT * FROM sync_outbox WHERE table_name = 'exchange_rates'",
          )
          .get();
      expect(queued, isEmpty);
    },
  );

  test('An export imports into another phone exactly', () async {
    final from = await addAccount('Cash');
    final to = await addAccount('Bank');
    await TransactionRepository(db).addTransfer(
      amountMinor: 1200,
      fromAccountId: from,
      toAccountId: to,
      date: DateTime(2026, 9, 11),
    );
    final file = await exportLedger(db);

    final other = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(other.close);
    await AccountRepository(other)
        .save(name: 'Replaced', currency: 'USD', digits: 2, openingBalance: 1);
    final data = parseLedgerExport(file);
    expect(data.count('accounts'), 2);
    await SyncEngine(
      SyncRepository(other),
      openTransport: (_) => throw StateError('unused'),
    ).restore(data);
    for (final table in syncTables.keys) {
      expect(await rows(other, table), await rows(db, table), reason: table);
    }
    // Imported data is queued as the phone's new synced copy.
    expect((await SyncRepository(other).status()).pending, greaterThan(0));
  });

  Future<List<String>> lendNames(AppDatabase d) async => [
    for (final row
        in await d
            .customSelect(
              "SELECT name FROM categories WHERE type = 'debt_loan' "
              "AND name IN ('Loan', 'Money lent')",
            )
            .get())
      row.read<String>('name'),
  ];

  Future<void> useOldLendName(AppDatabase d) => d.customStatement(
    "UPDATE categories SET name = 'Loan' WHERE name = 'Money lent'",
  );

  test('Upgrading renames the Loan debt category to Money lent', () async {
    final directory = await Directory.systemTemp.createTemp('lend_v58_');
    final file = File('${directory.path}/ledger.sqlite');
    var disk = AppDatabase(NativeDatabase(file), false);
    try {
      await useOldLendName(disk);
      await disk.customStatement('DELETE FROM sync_outbox');
      await disk.customStatement('PRAGMA user_version = 57');
      await disk.close();

      disk = AppDatabase(NativeDatabase(file), false);
      expect(await lendNames(disk), ['Money lent']);
      // The new name is uploaded like any other edit.
      final queued = await disk
          .customSelect(
            "SELECT 1 FROM sync_outbox WHERE table_name = 'categories'",
          )
          .get();
      expect(queued, hasLength(1));
    } finally {
      await disk.close();
      await directory.delete(recursive: true);
    }
  });

  test('Older backups and phones cannot bring the Loan name back', () async {
    await useOldLendName(db);
    final data = parseLedgerExport(await exportLedger(db));

    final restored = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(restored.close);
    await SyncEngine(
      SyncRepository(restored),
      openTransport: (_) => throw StateError('unused'),
    ).restore(data);
    expect(await lendNames(restored), ['Money lent']);

    // An edit of that category merged from a phone still on the old name.
    final merged = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(merged.close);
    await merged.customStatement(
      "DELETE FROM categories WHERE name = 'Money lent'",
    );
    await merged.customStatement(
      "DELETE FROM sync_row_meta WHERE table_name = 'categories'",
    );
    await SyncRepository(merged).mergeSnapshot('other-phone', 1, data);
    expect(await lendNames(merged), ['Money lent']);
  });

  test('Only SimpleMoney exports are accepted', () {
    for (final bytes in [
      utf8.encode('not json'),
      utf8.encode('{"format": "something-else", "tables": {}}'),
      Uint8List(0),
    ]) {
      expect(
        () => parseLedgerExport(Uint8List.fromList(bytes)),
        throwsFormatException,
      );
    }
    final data = parseLedgerExport(
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'format': 'simple-money-export',
            'tables': {
              'accounts': [],
              'sqlite_master': [
                {'name': 'x'},
              ],
            },
          }),
        ),
      ),
    );
    expect(data.tables.keys, ['accounts']);
  });

  test('Transactions CSV has readable amounts and safe cells', () async {
    final from = await addAccount('Cash, pocket');
    final to = await addAccount('=Bank');
    await TransactionRepository(db).addTransfer(
      amountMinor: 1205,
      fromAccountId: from,
      toAccountId: to,
      date: DateTime(2026, 9, 11, 8, 30),
    );
    final lines = utf8
        .decode(await exportTransactionsCsv(db))
        .replaceFirst('﻿', '')
        .split('\r\n');
    expect(
      lines.first,
      'Date,Type,Amount,Currency,Account,To account,Category,Title,Note',
    );
    expect(
      lines[1],
      '2026-09-11 08:30,transfer,12.05,INR,"Cash, pocket",\'=Bank,,,',
    );
  });

  test('Deleting phone data restores default categories only', () async {
    final defaults = await count(db, 'categories');
    expect(defaults, greaterThan(0));
    await addAccount('Cash');
    await db.customStatement(
      "INSERT INTO categories (name, type, sort_order) VALUES ('Mine', 'expense', 99)",
    );
    await engine.eraseDevice();
    expect(await count(db, 'accounts'), 0);
    expect(await count(db, 'transactions'), 0);
    expect(await count(db, 'categories'), defaults);
    expect(await SyncRepository(db).hasLedgerData(), isFalse);
  });
}
