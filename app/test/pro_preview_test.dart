import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:simple_money/data/backup/drive_client.dart';
import 'package:simple_money/data/backup/pro_preview.dart';
import 'package:simple_money/data/backup/sync_scope.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/pro_promotion.dart';
import 'package:simple_money/state/sync_controller.dart';
import 'package:simple_money/ui/more/pro/pro_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'scoped_sync_test.dart' show Device, ScopedDrive, PreviewController;

class PreviewDrive extends ScopedDrive implements ProPreviewTransport {
  PreviewDrive(this.clock);
  final int Function() clock;
  final markers = <String, List<int>>{};
  int writes = 0;
  bool failRead = false, timeoutAfterWrite = false;
  @override
  Future<int?> listProPreviewStart(String owner) async {
    if (failRead) throw const DriveSyncException('Preview unavailable');
    final records = markers[owner] ?? [];
    return records.isEmpty ? null : records.reduce((a, b) => a < b ? a : b);
  }

  @override
  Future<int> createProPreview(String owner) async {
    writes++;
    (markers[owner] ??= []).add(clock());
    if (timeoutAfterWrite) throw const DriveSyncException('Uncertain create');
    return (await listProPreviewStart(owner))!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pro = ProController.instance;
  final initialPlatform = SharedPreferencesAsyncPlatform.instance;
  late PreviewDrive drive;
  late int now;
  final devices = <Device>[];

  void reinstall() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  }

  Future<Device> make(
    String id, {
    String subject = 'owner',
    bool web = false,
  }) async {
    final d = Device(
      drive,
      () => now,
      devices.length + 1,
      subject: subject,
      installation: id,
      web: web,
    );
    devices.add(d);
    await d.link();
    return d;
  }

  setUp(() {
    reinstall();
    SharedPreferences.setMockInitialValues({});
    pro.bindPreview(null);
    pro.ownsLifetime = pro.subscribed = false;
    ProController.debugPro = false;
    ProController.enforceLimits = true;
    ProController.aiNeedsPro = true;
    now = DateTime.now().millisecondsSinceEpoch;
    pro.previewClock = () => DateTime.fromMillisecondsSinceEpoch(now);
    drive = PreviewDrive(() => now);
  });

  tearDown(() async {
    pro.bindPreview(null);
    pro.previewClock = DateTime.now;
    for (final d in devices) {
      d.engine.close();
      await d.db.close();
    }
    devices.clear();
    SharedPreferencesAsyncPlatform.instance = initialPlatform;
  });

  test('ordinary sign-in never starts preview; same account restores original start after reinstall and on web', () async {
    final a = await make('android');
    await a.engine.pull();
    expect(drive.writes, 0);
    expect(await a.engine.checkProPreview(), isNull);
    final started = (await a.engine.checkProPreview(activate: true))!;
    expect(started.active(now), isTrue);
    expect(started.startedAt, now);
    expect(drive.writes, 1);
    expect(drive.proofs, isEmpty);
    now += const Duration(hours: 6).inMilliseconds;
    reinstall();
    final web = await make('browser', web: true);
    final restored = (await web.engine.checkProPreview())!;
    expect(restored.startedAt, started.startedAt);
    expect(restored.endsAt, started.endsAt);
    await web.engine.checkProPreview(activate: true);
    expect(drive.writes, 1);
    final other = await make('other', subject: 'different');
    expect(await other.engine.checkProPreview(), isNull);
    expect((await other.repo.scopeAccess())!.preview, isNull);
    expect(drive.writes, 1);
    now = started.endsAt;
    reinstall();
    final another = await make('reinstalled');
    final expired = (await another.engine.checkProPreview(activate: true))!;
    expect(expired.active(now), isFalse);
    expect(expired.expired(now), isTrue);
    expect(drive.writes, 1);
  });

  test('uncertain or failed query cannot create; retry after uncertain write restores marker, not a new timer', () async {
    final a = await make('android');
    drive.failRead = true;
    await expectLater(
      a.engine.checkProPreview(activate: true),
      throwsA(isA<DriveSyncException>()),
    );
    expect(drive.writes, 0);
    expect((await a.repo.scopeAccess())!.preview, isNull);
    drive.failRead = false;
    drive.timeoutAfterWrite = true;
    await expectLater(
      a.engine.checkProPreview(activate: true),
      throwsA(isA<DriveSyncException>()),
    );
    expect((await a.repo.scopeAccess())!.preview, isNull);
    final original = now;
    now += const Duration(minutes: 2).inMilliseconds;
    drive.timeoutAfterWrite = false;
    final restored = (await a.engine.checkProPreview(activate: true))!;
    expect(restored.startedAt, original);
    expect(drive.writes, 1);
    // A newer duplicate can never restart the 48 hours.
    drive.markers[restored.owner]!.add(now);
    expect((await a.engine.checkProPreview())!.startedAt, original);
    now -= const Duration(minutes: 1).inMilliseconds;
    expect((await a.engine.checkProPreview())!.active(now), isFalse);
    expect(drive.writes, 1);
  });

  test('all-device preview sync requires separate consent; expiry keeps merged data and stops other scopes, never publishes paid proof', () async {
    final a = await make('android'), b = await make('browser', web: true);
    await a.add('Android data');
    await b.add('Web data');
    await a.engine.run(force: true);
    await b.engine.run(force: true);
    final record = (await a.engine.checkProPreview(activate: true))!;
    await b.engine.checkProPreview();
    expect((await b.repo.scopeAccess())!.combined(now), isFalse);
    await b.engine.pull(full: true);
    expect(await b.names(), {'Web data'});
    expect(await b.engine.enableCombined(), isTrue);
    await b.engine.pull(full: true);
    expect(await b.names(), {'Web data', 'Android data'});
    expect(drive.proofs, isEmpty);
    now = record.endsAt;
    await a.add('Later Android data');
    await a.engine.run(force: true);
    await b.engine.pull(full: true);
    expect((await b.repo.scopeAccess())!.combined(now), isFalse);
    expect(await b.names(), {'Web data', 'Android data'});
    expect(await b.engine.enableCombined(), isFalse);
    expect(drive.proofs, isEmpty);
    await b.repo.signOut();
    expect((await b.repo.status()).preview, isNull);
  });

  test('Drive marker metadata creation never sends a client timestamp and returns earliest duplicate', () async {
    final owner = syncOwner('test');
    final early = DateTime.utc(2026, 12, 24);
    final late = early.add(const Duration(minutes: 2));
    Map<String, Object> marker(DateTime at) => {
      'createdTime': at.toIso8601String(),
      'appProperties': {'format': proPreviewFormat, 'owner': owner},
    };
    int lists = 0, posts = 0;
    final client = DriveClient(
      'synthetic',
      client: MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          final body = jsonDecode(request.body) as Map;
          expect(body['parents'], ['appDataFolder']);
          expect(body['appProperties'], {
            'format': proPreviewFormat,
            'owner': owner,
          });
          expect(body.containsKey('createdTime'), isFalse);
          return http.Response(
            jsonEncode({'id': 'first', ...marker(late)}),
            200,
          );
        }
        expect(request.method, 'GET');
        expect(request.url.queryParameters['spaces'], 'appDataFolder');
        expect(request.url.queryParameters['q'], contains(owner));
        lists++;
        return http.Response(
          jsonEncode({
            'files': lists == 1 ? [] : [marker(late), marker(early)],
          }),
          200,
        );
      }),
    );
    expect(await client.createProPreview(owner), early.millisecondsSinceEpoch);
    expect(await client.createProPreview(owner), early.millisecondsSinceEpoch);
    expect(posts, 1);
    client.close();
  });

  test(
    'incomplete or malformed marker listing is not interpreted as eligibility',
    () async {
      final owner = syncOwner('test');
      final incomplete = DriveClient(
        'synthetic',
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({'files': [], 'incompleteSearch': true}),
            200,
          ),
        ),
      );
      await expectLater(
        incomplete.createProPreview(owner),
        throwsA(isA<DriveSyncException>()),
      );
      incomplete.close();
      final malformed = DriveClient(
        'synthetic',
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'files': [
                {
                  'appProperties': {'format': proPreviewFormat, 'owner': owner},
                },
              ],
            }),
            200,
          ),
        ),
      );
      await expectLater(
        malformed.createProPreview(owner),
        throwsA(isA<DriveSyncException>()),
      );
      malformed.close();
    },
  );

  test('rejects a server date that shows the local clock was moved', () async {
    final client = DriveClient(
      'synthetic',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode({'files': []}),
          200,
          headers: {'date': 'Fri, 01 Jan 2021 00:00:00 GMT'},
        );
      }),
    );
    await expectLater(
      client.createProPreview(syncOwner('test')),
      throwsA(isA<DriveSyncException>()),
    );
    client.close();
  });

  test('preview access separate from purchase; selected appearance saved, hidden after expiry and restored for paid account', () async {
    final owner = syncOwner('test');
    final record = (await ProPreviewCache.observe(owner, now, now))!;
    final settings = AppearanceController();
    final photo = File(
      '${Directory.systemTemp.path}/simple-money-preview-test-${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await photo.writeAsBytes([1, 2, 3]);
    addTearDown(() async {
      settings.dispose();
      if (await photo.exists()) await photo.delete();
    });
    await settings.setStyle(AppStyle.simple);
    await settings.setAccent(const Color(0xff087cff));
    pro.bindPreview(record);
    await Future<void>.delayed(Duration.zero);
    expect(pro.featuresUnlocked, isTrue);
    expect(pro.aiUnlocked, isTrue);
    expect(pro.isPro, isFalse);
    await settings.setStyle(AppStyle.aurora);
    await settings.setAccent(const Color(0xff008580));
    await settings.setWallpaper(photo.path);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('aurora_wallpaper'), photo.path);
    now = record.endsAt;
    pro.bindPreview(record);
    await Future<void>.delayed(Duration.zero);
    expect(pro.previewActive, isFalse);
    expect(pro.featuresUnlocked, isFalse);
    expect(pro.aiUnlocked, isFalse);
    expect(settings.style, AppStyle.simple);
    expect(settings.accentColor, const Color(0xff087cff));
    expect(settings.wallpaperPath, isNull);
    expect(await photo.exists(), isTrue);
    expect(prefs.getString('ui_style'), 'aurora');
    expect(prefs.getString('aurora_wallpaper'), photo.path);
    pro.ownsLifetime = true;
    // Binding a different account notifies the appearance controller.
    pro.bindPreview(null);
    await Future<void>.delayed(Duration.zero);
    expect(settings.style, AppStyle.aurora);
    expect(settings.accentColor, const Color(0xff008580));
    expect(settings.wallpaperPath, photo.path);
    pro.ownsLifetime = false;
  });

  testWidgets(
    'preview expires while the app stays open and listeners are notified',
    (tester) async {
      final owner = syncOwner('test');
      final start = now - const Duration(hours: 48).inMilliseconds + 3000;
      final record = ProPreviewRecord(
        owner: owner,
        startedAt: start,
        observedAt: now,
      );
      var changes = 0;
      void changed() => changes++;
      pro.addListener(changed);
      addTearDown(() => pro.removeListener(changed));
      pro.bindPreview(record);
      expect(pro.previewActive, isTrue);
      now += 4000;
      await tester.pump(const Duration(seconds: 4));
      expect(pro.previewActive, isFalse);
      expect(pro.previewExpired, isTrue);
      expect(changes, greaterThan(1));
      pro.bindPreview(null);
    },
  );

  test('expired preview qualifies once on idle home regardless of transaction count', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(db.close);
    final owner = syncOwner('test');
    final visit = await ProPromotion.qualify(db, endedPreviewOwner: owner);
    expect(visit, isNotNull);
    await visit!.shown();
    expect(await ProPromotion.qualify(db, endedPreviewOwner: owner), isNull);
    expect(
      await ProPromotion.qualify(db, endedPreviewOwner: syncOwner('other')),
      isNotNull,
    );
  });

  testWidgets(
    'existing linked account activates from the actual Pro screen, not by purchase',
    (tester) async {
      late Device a;
      late PreviewController sync;
      await tester.runAsync(() async {
        a = await make('android');
        sync = PreviewController(a.repo, engine: a.engine);
        await sync.refresh();
      });
      addTearDown(sync.dispose);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          builder: (context, child) =>
              SyncScope(controller: sync, child: child!),
          home: const ProScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Free forever').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const Key('activate-pro-preview')).hitTestable(),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('activate-pro-preview')),
        340,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
      expect(find.text('Start 48-hour preview'), findsOneWidget);
      expect(drive.writes, 0);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('activate-pro-preview')));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Pro preview ·'), findsOneWidget);
      expect(find.text('No automatic subscription.'), findsOneWidget);
      expect(pro.isPro, isFalse);
      expect(pro.featuresUnlocked, isTrue);
      expect(drive.writes, 1);
      expect(drive.proofs, isEmpty);
      expect(tester.takeException(), isNull);
      pro.bindPreview(null);
    },
  );
}
