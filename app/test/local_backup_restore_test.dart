import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/backup/data_transfer.dart';
import 'package:simple_money/data/backup/sync_engine.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/db/app_database.dart';

void main() {
  test('Repeated local restore settles existing SMS without duplicate history', () async {
    final source = AppDatabase(NativeDatabase.memory(), false);
    final target = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(source.close);
    addTearDown(target.close);
    const fp = 'synthetic-restore-regression';
    await source.customStatement('''INSERT INTO sms_imports
      (fingerprint,sender,body,received_at,candidate,rule_id,pack_version,status)
      VALUES (?, 'TEST', NULL, 1, '{"notificationKey":"qa-key","isCreditCard":0}', 'qa', 1, 'dismissed')''', [fp]);
    final backup = parseLedgerExport(await exportLedger(source));
    await target.customStatement('''INSERT INTO sms_imports
      (fingerprint,sender,body,received_at,candidate,rule_id,pack_version,status)
      VALUES (?, 'TEST', 'synthetic pending body', 1, '{}', 'qa', 1, 'pending')''', [fp]);
    final repo = SyncRepository(target);
    final engine = SyncEngine(repo, openTransport: (_) => throw StateError('No Drive in test'));
    await repo.connect('local-test@example.invalid', 'synthetic-local-only');
    await engine.restore(backup);
    await engine.restore(backup);
    expect((await repo.status()).enabled, isFalse);
    final history = await target.customSelect('SELECT * FROM sms_history WHERE fingerprint=?', variables: [Variable(fp)]).getSingle();
    expect(history.read<String>('status'), 'dismissed');
    expect(history.readNullable<String>('notification_key'), 'qa-key');
    final local = await target.customSelect('SELECT * FROM sms_imports WHERE fingerprint=?', variables: [Variable(fp)]).getSingle();
    expect(local.read<String>('status'), 'dismissed');
    expect(local.readNullable<String>('body'), isNull);
    expect((await target.customSelect('SELECT count(*) AS n FROM sms_history').getSingle()).read<int>('n'), 1);
    expect(await target.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
}
