import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_money/data/backup/drive_client.dart';
import 'package:simple_money/data/backup/sync_engine.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/backup/sync_scope.dart';
import 'package:simple_money/data/backup/sync_restore.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/state/sync_controller.dart';
import 'package:simple_money/ui/more/settings/sync/sync_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'backup_encryption_test.dart' show MemoryKeys;
import 'multi_device_sync_test.dart' show MemoryDrive;
import 'fake_drive_listing.dart';
import 'preview_fonts.dart';

class ScopedDrive extends MemoryDrive
    implements SyncProofTransport, ChangeFeed {
  final proofs = <String, SyncEntitlement>{};
  final log = <String>[];
  bool failProof = false;
  String? failFile;
  Completer<void>? readStarted, readRelease;
  int proofReads = 0, proofWrites = 0;
  @override
  Future<void> upload(SyncBatch batch) async {
    await super.upload(batch);
    log.add(batch.fileId);
  }

  @override
  Future<String> startToken() async => '${log.length}';
  @override
  Future<(List<MirrorFile>, String)> changesSince(String token) async => (
    fakeListing({
      for (final id in log.skip(int.parse(token)).toSet())
        if (files[id] != null) id: files[id]!,
    }, (id) => DateTime.now()),
    '${log.length}',
  );
  @override
  Future<List<SyncEntitlement>> listSyncProofs() async {
    proofReads++;
    if (failProof) throw const DriveSyncException('Temporary proof read error');
    return proofs.values.toList();
  }

  @override
  Future<String> publishSyncProof(
    SyncEntitlement proof, {
    String? fileId,
  }) async {
    if (failProof)
      throw const DriveSyncException('Temporary proof write error');
    proofWrites++;
    final id = fileId ?? await newFileId();
    proofs[id] = proof;
    return id;
  }

  @override
  Future<Uint8List> download(String fileId) async {
    if (readRelease != null) {
      final started = readStarted;
      if (started != null && !started.isCompleted) started.complete();
      await readRelease!.future;
    }
    if (fileId == failFile) throw const DriveSyncException('Download failed');
    return super.download(fileId);
  }
}

class Device {
  Device(
    this.drive,
    this.clock,
    this.slot, {
    this.verification,
    this.web = false,
    this.subject = 'same',
    required this.installation,
  }) {
    repo = SyncRepository(db);
    engine = SyncEngine(
      repo,
      openTransport: (_) async => drive,
      keyStore: keys,
      now: clock,
      verification: () async => verification,
    );
  }
  final ScopedDrive drive;
  final int Function() clock;
  final int slot;
  final bool web;
  final String subject, installation;
  PlaySyncVerification? verification;
  final db = AppDatabase(NativeDatabase.memory(), false);
  final keys = MemoryKeys();
  late final SyncRepository repo;
  late final SyncEngine engine;
  Future<void> link() async {
    await repo.bindInstallation(installation, web: web);
    await db.customStatement('UPDATE sync_state SET id_slot=?', [slot]);
    await repo.connect('demo@example.com', subject);
  }

  Future<int> add(String name) =>
      AccountRepository(db)
          .save(name: name, currency: 'INR', digits: 2, openingBalance: 100);
  Future<Set<String>> names() async =>
      (await AccountRepository(db).load()).map((a) => a.name).toSet();
}

class PreviewController extends SyncController {
  PreviewController(super.repository, {super.engine});
  @override
  bool get supported => true;
  @override
  Future<bool> enableAllDevices() async {
    final enabled = await engine.enableCombined();
    await refresh();
    return enabled;
  }

  @override
  Future<void> syncNow() async {
    await engine.run(force: true);
    await engine.pull(full: true);
    await refresh();
  }
}

void main() {
  late ScopedDrive drive;
  late int now;
  late List<Device> devices;
  setUp(() {
    drive = ScopedDrive();
    now = DateTime.now().millisecondsSinceEpoch;
    devices = [];
  });
  tearDown(() async {
    for (final d in devices) {
      d.engine.close();
      await d.db.close();
    }
  });
  Future<Device> make(
    String id, {
    bool web = false,
    String subject = 'same',
    bool own = false,
  }) async {
    final d = Device(
      drive,
      () => now,
      devices.length + 1,
      installation: id,
      web: web,
      subject: subject,
      verification: own ? PlaySyncVerification(at: now, owned: true) : null,
    );
    devices.add(d);
    await d.link();
    return d;
  }

  test('free Android isolates two ledgers; distinct web installations share one scope not writer; different subject isolated', () async {
    final a = await make('a'),
        b = await make('b'),
        w1 = await make('browser-1', web: true),
        w2 = await make('browser-2', web: true),
        other = await make('browser-3', web: true, subject: 'other');
    for (final (d, name) in [
      (a, 'Android A'),
      (b, 'Android B'),
      (w1, 'Web A'),
      (w2, 'Web B'),
      (other, 'Other account'),
    ]) {
      await d.add(name);
      expect(await d.engine.run(force: true), isTrue);
    }
    expect(
      (await w1.repo.scopeAccess())!.scope,
      (await w2.repo.scopeAccess())!.scope,
    );
    expect(await w1.repo.mirrorId(), isNot(await w2.repo.mirrorId()));
    expect(
      (await w1.repo.scopeAccess())!.scope,
      isNot((await other.repo.scopeAccess())!.scope),
    );
    for (final d in devices) await d.engine.pull(full: true);
    expect(await a.names(), {'Android A'});
    expect(await b.names(), {'Android B'});
    expect(await w1.names(), {'Web A', 'Web B'});
    expect(await w2.names(), {'Web A', 'Web B'});
    expect(await other.names(), {'Other account'});
    expect(drive.files.values.every((f) => f.scope != null), isTrue);
    expect((await a.engine.deviceBackups()).length, 4); // account-bound only
  });
  test('real proof only with consent; all scopes merge on confirmed device; expiry keeps data and own upload; renewal full rescan', () async {
    final a = await make('a', own: true),
        b = await make('b'),
        web = await make('web', web: true);
    for (final (d, name) in [(a, 'A'), (b, 'B'), (web, 'Web')]) {
      await d.add(name);
      await d.engine.run();
    }
    await a.engine.pull();
    expect(drive.proofs, isEmpty); // verified but not linked
    expect(await web.engine.enableCombined(), isFalse);
    expect(await a.engine.enableCombined(), isTrue);
    expect(drive.proofs.length, 1);
    await a.engine.pull();
    expect(await a.names(), {'A', 'B', 'Web'});
    await b.engine.pull();
    expect(await b.names(), {'B'}); // fresh proof alone is not consent
    expect(await b.engine.enableCombined(), isTrue);
    expect(await web.engine.enableCombined(), isTrue);
    await b.engine.pull();
    await web.engine.pull();
    expect(await b.names(), {'A', 'B', 'Web'});
    expect(await web.names(), {'A', 'B', 'Web'});
    final writes = drive.proofWrites, reads = drive.proofReads;
    await a.engine.pull();
    await a.engine.run();
    expect(drive.proofWrites, writes);
    expect(drive.proofReads, reads);
    now += const Duration(days: 8).inMilliseconds;
    drive.failProof = true;
    await a.engine.pull();
    await b.engine.pull();
    await web.engine.pull();
    expect((await b.repo.scopeAccess())!.combined(now), isFalse);
    expect(await b.names(), {'A', 'B', 'Web'});
    await a.add('A offline addition');
    expect(await a.engine.run(force: true), isTrue);
    await b.engine.pull();
    expect(await b.names(), isNot(contains('A offline addition')));
    expect(
      (await b.repo.status()).pending,
      greaterThan(0),
    ); // backup merged local records
    expect(await b.engine.run(force: true), isTrue);
    now += const Duration(minutes: 11).inMilliseconds;
    drive.failProof = false;
    a.verification = PlaySyncVerification(at: now, owned: true);
    await a.engine.checkCombined();
    await b.engine.checkCombined();
    await web.engine.checkCombined();
    expect((await b.repo.scopeAccess())!.combined(now), isTrue);
    await b.engine.pull();
    await web.engine.pull();
    expect(await b.names(), contains('A offline addition'));
    expect(await web.names(), contains('A offline addition'));
  });
  test('negative Play check revokes only own publisher; nonowning device cannot revoke others; account switch clears consent', () async {
    final a = await make('a', own: true),
        b = await make('b', own: true),
        c = await make('c');
    expect(await a.engine.enableCombined(), isTrue);
    expect(await b.engine.enableCombined(), isTrue);
    c.verification = PlaySyncVerification(at: now, owned: false);
    expect(await c.engine.enableCombined(), isTrue);
    expect(drive.proofs.length, 2);
    now += const Duration(hours: 1).inMilliseconds;
    a.verification = PlaySyncVerification(at: now, owned: false);
    await a.engine.checkCombined();
    expect(drive.proofs.values.where((p) => p.active), hasLength(1));
    await c.engine.checkCombined();
    expect((await c.repo.scopeAccess())!.combined(now), isTrue);
    await c.add('Existing private ledger');
    await c.repo.signOut();
    await c.repo.connect('demo@example.com', 'new-subject');
    final scope = (await c.repo.scopeAccess())!;
    expect(scope.owner, syncOwner('new-subject'));
    expect(scope.consent, isFalse);
    expect(scope.proofValid(now), isFalse);
    expect((await c.repo.status()).accountChangePending, isTrue);
    expect(await c.engine.run(force: true), isFalse);
    await expectLater(c.engine.resumeUploads(), throwsStateError);
    await c.engine.resumeUploads(confirmAccount: true);
    await c.engine.checkCombined();
    expect((await c.repo.scopeAccess())!.proofValid(now), isFalse);
  });
  test('v3 migration rotates once without dropping pending edit or old backups; explicit restore and section failure rollback', () async {
    final a = Device(drive, () => now, 1, installation: 'legacy');
    devices.add(a);
    await a.repo.connect('demo@example.com', 'same');
    await a.add('Legacy uploaded');
    expect(await a.engine.run(), isTrue);
    final old = await a.repo.mirrorId(), oldFiles = drive.files.keys.toSet();
    await a.add('Queued before upgrade');
    await a.repo.bindInstallation('legacy');
    final writer = await a.repo.mirrorId();
    expect(writer, isNot(old));
    await a.repo.bindInstallation('legacy');
    expect(await a.repo.mirrorId(), writer);
    expect(await a.names(), {'Legacy uploaded', 'Queued before upgrade'});
    await a.engine.run();
    expect(drive.files.keys.toSet().containsAll(oldFiles), isTrue);
    final b = await make('b');
    await b.add('Local data');
    await b.engine.pull(full: true);
    expect(await b.names(), {'Local data'});
    expect(await b.engine.findBackup(), isNull);
    final chosen = await b.engine.findBackup(selectedMirrorId: old);
    expect(chosen, isNotNull);
    expect(chosen!.sourceOwner, syncOwner('same'));
    final files = chosen.files;
    expect(files, isNotEmpty);
    drive.failFile = files.last.id;
    await expectLater(
      b.engine.restore(chosen),
      throwsA(isA<DriveSyncException>()),
    );
    expect(await b.names(), {'Local data'});
    drive.failFile = null;
    await b.engine.restore(chosen);
    expect(await b.names(), {'Legacy uploaded'});
    await b.engine.run();
    final ownScope = (await b.repo.scopeAccess())!.scope;
    final otherIds = drive.files.values
        .where((f) => f.scope != ownScope)
        .map((f) => f.fileId)
        .toSet();
    final ownIds = drive.files.values
        .where((f) => f.scope == ownScope)
        .map((f) => f.fileId)
        .toSet();
    expect(ownIds, isNotEmpty);
    await b.engine.eraseDrive();
    expect(drive.files.keys.toSet().containsAll(otherIds), isTrue);
    expect(drive.files.keys.toSet().intersection(ownIds), isEmpty);
  });

  test('new account is held until explicitly approved; restore retains unsent local recovery and prior scoped writer', () async {
    final a = await make('a'), other = await make('other', subject: 'new');
    await a.add('Old account private');
    await a.engine.run();
    final prior = await a.repo.mirrorId(), priorIds = drive.files.keys.toSet();
    await a.add('Unsent prior edit');
    await other.add('New account data');
    await other.engine.run();
    final newMirror = await other.repo.mirrorId();
    await a.repo.signOut();
    await a.repo.connect('new@example.com', 'new');
    expect((await a.repo.status()).accountChangePending, isTrue);
    expect((await a.repo.status()).restorePending, isTrue);
    final filesBefore = drive.files.length;
    expect(await a.engine.run(force: true), isFalse);
    expect(await a.engine.pull(full: true), 0);
    await expectLater(a.engine.resumeUploads(), throwsStateError);
    await a.repo.holdUploads(false);
    expect((await a.repo.status()).restorePending, isTrue);
    expect(drive.files.length, filesBefore);
    final backup = (await a.engine.findBackup(selectedMirrorId: newMirror))!;
    await expectLater(a.engine.restore(backup), throwsStateError);
    expect(await a.names(), {'Old account private', 'Unsent prior edit'});
    await a.engine.restore(backup, confirmAccount: true);
    expect(await a.names(), {'New account data'});
    expect(drive.files.keys.toSet().containsAll(priorIds), isTrue);
    expect(await a.repo.mirrorId(), isNot(prior));
    final local = (await a.engine.deviceBackups()).where((b) => b.local).single;
    final recovery = (await a.engine.findBackup(
      selectedMirrorId: local.mirrorId,
    ))!;
    expect(recovery.tables['accounts']!.map((row) => row['name']).toSet(), {
      'Old account private',
      'Unsent prior edit',
    });
    await a.engine.resumeUploads(confirmAccount: true);
    expect(await a.engine.run(force: true), isTrue);
    // Recovery is on-device only, not in any new-account file.
    for (final batch in drive.files.values.where(
      (f) => f.owner == syncOwner('new'),
    )) {
      final payload = utf8.decode(gzip.decode(batch.payload));
      expect(payload, isNot(contains('Old account private')));
      expect(payload, isNot(contains('Unsent prior edit')));
    }
    await a.engine.restore(recovery);
    expect(await a.names(), {'Old account private', 'Unsent prior edit'});
    expect((await a.repo.status()).enabled, isFalse);
    expect((await a.engine.deviceBackups()).any((b) => b.local), isTrue);
    await a.engine.eraseDevice();
    expect(await a.repo.recoveryCopies(), isEmpty);
    expect(await a.names(), isNot(contains('Old account private')));
    expect(drive.files.keys.toSet().containsAll(priorIds), isTrue);
  });

  test('same-scope explicit restore preserves prior writer and does not reimport it automatically', () async {
    final a = await make('a');
    await a.add('Previous saved');
    await a.engine.run();
    final oldWriter = await a.repo.mirrorId(),
        oldIds = drive.files.keys.toSet();
    // A same-account legacy backup can be explicitly restored into the scope.
    final legacy = Device(drive, () => now, 100, installation: 'legacy');
    devices.add(legacy);
    await legacy.repo.connect('demo@example.com', 'same');
    await legacy.add('Older restored');
    await legacy.engine.run();
    final selected = (await a.engine.findBackup(
      selectedMirrorId: await legacy.repo.mirrorId(),
    ))!;
    await a.engine.restore(selected);
    expect(await a.repo.mirrorId(), isNot(oldWriter));
    expect(await a.repo.retiredWriters(), contains(oldWriter));
    expect(drive.files.keys.toSet().containsAll(oldIds), isTrue);
    await a.engine.run();
    await a.engine.pull(full: true);
    expect(await a.names(), {'Older restored'});
    expect(await a.engine.findBackup(selectedMirrorId: oldWriter), isNotNull);
  });

  test('cross-scope encryption cannot leak into free scope; proof expiry during download blocks merge', () async {
    final a = await make('a', own: true), b = await make('b');
    await a.add('Encrypted A');
    await a.engine.enableEncryption('Ab12x9');
    await a.engine.run();
    await b.add('Plain B');
    await b.engine.run();
    await b.engine.pull(full: true);
    expect((await b.repo.status()).peerEncryption, isNull);
    expect(await b.names(), {'Plain B'});
    expect(await a.engine.enableCombined(), isTrue);
    expect(await b.engine.enableCombined(), isTrue);
    await b.engine.pull(full: true);
    expect((await b.repo.status()).peerEncryption, isNotNull);
    await b.engine.joinEncryption('Ab12x9');
    // Pull a new peer section while the permission is fresh, then expire it.
    drive.readStarted = Completer<void>();
    drive.readRelease = Completer<void>();
    final reading = b.engine.pull(full: true);
    await drive.readStarted!.future;
    now += const Duration(days: 8).inMilliseconds;
    drive.readRelease!.complete();
    await expectLater(reading, throwsA(isA<DriveSyncException>()));
    expect(await b.names(), {'Plain B'});
    drive.readStarted = null;
    drive.readRelease = null;
    await b.engine.pull(full: true);
    expect((await b.repo.scopeAccess())!.combined(now), isFalse);
    expect(await b.engine.run(force: true), isTrue);
  });

  test('cross-scope off never disables existing encryption; different PINs unlock without replacing own key', () async {
    final a = await make('a', own: true), b = await make('b');
    await a.add('Private A');
    await a.engine.enableEncryption('Ab12x9');
    final config = (await a.repo.status()).encryption!;
    await a.engine.run();
    await b.add('Plain B');
    // Force a newer off choice in the independent scope.
    await b.repo.setEncryptionAt(now + 5000);
    await b.engine.run();
    expect(await a.engine.enableCombined(), isTrue);
    await a.engine.pull(full: true);
    expect((await a.repo.status()).encryption, config);
    expect(await a.names(), contains('Plain B'));
    await b.engine.enableEncryption('Cd34z1');
    final bConfig = (await b.repo.status()).encryption!;
    await b.add('Encrypted B');
    await b.engine.run();
    await a.engine.pull(full: true);
    expect((await a.repo.status()).peerEncryption, bConfig);
    await a.engine.joinEncryption('Cd34z1');
    expect((await a.repo.status()).encryption, config);
    await a.engine.pull(full: true);
    expect(await a.names(), contains('Encrypted B'));
  });
  test(
    'changed account cannot silently upload prior encrypted ledger plaintext',
    () async {
      final a = await make('protected');
      await a.add('Protected local');
      await a.engine.enableEncryption('Ab12x9');
      final config = (await a.repo.status()).encryption!;
      await a.engine.run();
      await a.repo.signOut();
      await a.repo.connect('other@example.com', 'new-subject');
      expect((await a.repo.status()).accountChangePending, isTrue);
      expect((await a.repo.status()).encryption, config);
      await a.engine.resumeUploads(confirmAccount: true);
      expect(await a.engine.run(force: true), isFalse);
      expect(
        drive.files.values.any((f) => f.owner == syncOwner('new-subject')),
        isFalse,
      );
      await a.engine.unlockEncryption('Ab12x9', config);
      expect(await a.engine.run(force: true), isTrue);
      final uploaded = drive.files.values
          .where((f) => f.owner == syncOwner('new-subject'))
          .toList();
      expect(uploaded, isNotEmpty);
      expect(uploaded.every((f) => f.encryption != 'off'), isTrue);
    },
  );
  test(
    'same web scope still follows encryption and unlocks only with the PIN',
    () async {
      final a = await make('web-a', web: true),
          b = await make('web-b', web: true);
      await a.add('Web encrypted');
      await a.engine.enableEncryption('Ab12x9');
      await a.engine.run();
      await b.add('Web local');
      await b.engine.pull(full: true);
      expect(await b.names(), {'Web local'});
      expect((await b.repo.status()).peerEncryption, isNotNull);
      await b.engine.joinEncryption('Ab12x9');
      expect(
        (await b.repo.status()).encryption,
        (await a.repo.status()).encryption,
      );
      await b.engine.pull(full: true);
      expect(await b.names(), {'Web local', 'Web encrypted'});
    },
  );
  test('scoped Drive metadata and proof are private appData records', () async {
    final owner = syncOwner('same'), scope = syncScope(owner, 'a', web: false);
    final publisher = syncPublisher(owner, 'a');
    final good = {
      'format': scopedSectionFileFormat,
      'owner': owner,
      'scope': scope,
      'mirrorId': 'writer',
      'sequence': '1',
      'section': 'accounts',
    };
    final old = {
      'format': sectionFileFormat,
      'mirrorId': 'legacy',
      'sequence': '1',
      'section': 'accounts',
    };
    final proof = SyncEntitlement(
      owner: owner,
      publisher: publisher,
      verifiedAt: now,
      active: true,
    );
    final client = DriveClient(
      'test-token',
      client: MockClient((request) async {
        if (request.url.path.endsWith('generateIds'))
          return http.Response(
            jsonEncode({
              'ids': ['p-id'],
            }),
            200,
          );
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          expect(body['parents'], ['appDataFolder']);
          expect(body['appProperties'], proof.properties);
          expect(request.body, isNot(contains('test-token')));
          return http.Response(
            jsonEncode({'id': 'p-id', 'appProperties': proof.properties}),
            200,
          );
        }
        final q = request.url.queryParameters['q'] ?? '';
        if (q.contains(syncProofFormat))
          return http.Response(
            jsonEncode({
              'files': [
                {'appProperties': proof.properties},
              ],
            }),
            200,
          );
        expect(q, contains(scopedSectionFileFormat));
        return http.Response(
          jsonEncode({
            'files': [
              {
                'id': 'v4',
                'modifiedTime': '2026-12-25T00:00:00Z',
                'appProperties': good,
              },
              {
                'id': 'v3',
                'modifiedTime': '2026-12-25T00:00:00Z',
                'appProperties': old,
              },
              {
                'id': 'bad',
                'modifiedTime': '2026-12-25T00:00:00Z',
                'appProperties': {...good, 'owner': 'missing'},
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(client.close);
    final files = await client.listFiles();
    expect(files.map((f) => f.id).toSet(), {'v3', 'v4'});
    expect(files.singleWhere((f) => f.id == 'v4').owner, owner);
    expect(files.singleWhere((f) => f.id == 'v3').scope, isNull);
    expect(await client.publishSyncProof(proof), 'p-id');
    final proofs = await client.listSyncProofs();
    expect(
      SyncEntitlement.latestExpiry(proofs, owner, now),
      now + SyncEntitlement.validFor.inMilliseconds,
    );
    expect(
      SyncEntitlement.latestExpiry(proofs, syncOwner('different'), now),
      0,
    );
    expect(
      SyncEntitlement.latestExpiry(
        proofs,
        owner,
        now + const Duration(days: 8).inMilliseconds,
      ),
      0,
    );
    expect(
      SyncEntitlement.latestExpiry(
        [
          ...proofs,
          SyncEntitlement(
            owner: owner,
            publisher: publisher,
            verifiedAt: now,
            active: false,
          ),
        ],
        owner,
        now,
      ),
      0,
    );
  });

  test(
    'Drive token renewal validates subject before sending a scoped request',
    () async {
      final client = DriveClient(
        'old',
        refreshToken: () async => 'new',
        client: MockClient((request) async {
          final auth = request.headers['Authorization'];
          if (request.url.path.endsWith('userinfo'))
            return http.Response(
              jsonEncode({'sub': auth == 'Bearer old' ? 'same' : 'other'}),
              200,
            );
          if (auth == 'Bearer old') return http.Response('{}', 401);
          fail('Request under wrong subject');
        }),
      );
      addTearDown(client.close);
      await client.verifySubject('same');
      await expectLater(
        client.startToken(),
        throwsA(isA<DriveSyncException>()),
      );
    },
  );
  test(
    'scoped payload cannot be read under a different owner or scope metadata',
    () async {
      final a = await make('a');
      await a.add('A');
      await a.engine.run();
      final doc = (await drive.listFiles()).firstWhere(
        (f) => f.section == 'accounts',
      );
      final bad = MirrorFile(
        id: doc.id,
        mirrorId: doc.mirrorId,
        sequence: doc.sequence,
        modified: doc.modified,
        section: doc.section,
        owner: syncOwner('other'),
        scope: doc.scope,
      );
      await expectLater(
        readFile(drive, bad, null),
        throwsA(isA<DriveSyncException>()),
      );
      final batch = drive.files[doc.id]!;
      final payload =
          jsonDecode(utf8.decode(gzip.decode(batch.payload))) as Map;
      expect(payload['format'], scopedSectionSnapshotFormat);
      expect(payload['schemaVersion'], 58);
      expect(payload['owner'], syncOwner('same'));
    },
  );
  testWidgets('real Sync UI: scope and confirm, narrow and desktop previews', (
    tester,
  ) async {
    final a = (await tester.runAsync(() => make('a', own: true)))!;
    final b = (await tester.runAsync(() => make('b', web: true)))!;
    await tester.runAsync(() async {
      await a.add('Local');
      await b.add('Web');
      await b.engine.run();
    });
    final controller = PreviewController(a.repo, engine: a.engine);
    addTearDown(controller.dispose);
    await tester.runAsync(controller.refresh);
    if (const bool.fromEnvironment('SCOPE_PREVIEW'))
      await tester.runAsync(loadPreviewFonts);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark),
          home: SyncScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> capture(String label) async {
      if (!const bool.fromEnvironment('SCOPE_PREVIEW')) return;
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
        await Directory('build/scope_preview').create(recursive: true);
        await File('build/scope_preview/$label.png').writeAsBytes(bytes);
        image.dispose();
      });
    }

    expect(find.text('This device'), findsOneWidget);
    await capture('phone-free');
    final cta = find.text('Enable all devices');
    await tester.ensureVisible(cta);
    await tester.pumpAndSettle();
    await tester.tap(cta);
    await tester.pumpAndSettle();
    expect(find.text('Combine data across devices?'), findsOneWidget);
    // Cancel must not publish proof.
    expect(drive.proofs, isEmpty);
    Navigator.of(tester.element(find.text('Combine data across devices?')))
        .pop(false);
    await tester.pumpAndSettle();
    await tester.ensureVisible(cta);
    await tester.pumpAndSettle();
    await tester.tap(cta);
    await tester.pumpAndSettle();
    final confirm = find.text('Enable all devices').last;
    await tester.runAsync(() async {
      await tester.tap(confirm);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (
      var i = 0;
      i < 30 && find.text('All devices').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect(find.text('All devices'), findsOneWidget);
    tester.view.physicalSize = const Size(1200, 900);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('demo@example.com'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, 1000),
      1000,
    );
    await tester.pumpAndSettle();
    await capture('wide-pro');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    final webController = PreviewController(b.repo, engine: b.engine);
    addTearDown(webController.dispose);
    await tester.runAsync(webController.refresh);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark),
          home: SyncScreen(controller: webController),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Web browsers'), findsOneWidget);
    await capture('phone-web');
    final backupRow = find.text('Device backups');
    await tester.scrollUntilVisible(
      backupRow,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(backupRow);
      await Future<void>.delayed(const Duration(milliseconds: 90));
    });
    await tester.pumpAndSettle();
    // Current web writer has a real saved backup in the synthetic Drive.
    for (
      var i = 0;
      i < 30 && find.text('Current sync scope').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Current sync scope'), findsWidgets);
    await capture('phone-backups');
    final selected = find.widgetWithText(ListTile, 'Current sync scope').first;
    await tester.ensureVisible(selected);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(selected);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (
      var i = 0;
      i < 30 && find.text('Restore this backup?').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect(find.text('Restore this backup?'), findsOneWidget);
    Navigator.of(tester.element(find.text('Restore this backup?'))).pop(false);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(b.names), {'Web'});
    expect(await tester.runAsync(b.repo.recoveryCopies), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
