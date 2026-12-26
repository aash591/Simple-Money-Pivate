import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/backup/sync_restore.dart';
import 'package:simple_money/data/bank_sms_parser.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/sms_import_repository.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/domain/currency.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/pro_promotion.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/data/sms_inbox_platform.dart';
import 'package:simple_money/state/onboarding.dart';
import 'package:simple_money/state/sms_import_store.dart';
import 'package:simple_money/state/sync_controller.dart';
import 'package:simple_money/ui/welcome/onboarding_screen.dart';
import 'package:simple_money/ui/welcome/privacy_card.dart';
import 'package:simple_money/ui/welcome/onboarding_design.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';

import 'preview_fonts.dart';

class _Inbox extends SmsInboxPlatform {
  bool granted = true;
  bool available = true;
  int requests = 0;
  List<InboxSms> rows = [];
  @override
  bool get supported => available;
  @override
  Future<void> setRealtimeEnabled(bool enabled) async {}
  @override
  Future<bool> hasPermission() async => granted && requests > 0;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return granted;
  }

  @override
  Future<List<InboxSms>> readPage({
    required int afterId,
    required int since,
  }) async => rows.where((r) => r.id > afterId).toList();
}

class _Sync extends SyncController {
  _Sync(super.repository);
  @override
  bool get supported => true;
}

class _PreviewSync extends _Sync {
  _PreviewSync(super.repository);
  int signIns = 0;
  int activations = 0;

  @override
  Future<void> refresh() async {}

  @override
  Future<SyncBackup?> connect() async {
    signIns++;
    status = const SyncStatus(
      enabled: true,
      pending: 0,
      email: 'preview@example.invalid',
    );
    notifyListeners();
    return null;
  }

  @override
  Future<bool> activateSyncPreview() async {
    activations++;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BankSmsParser engine;
  late AppDatabase db;
  late _Inbox inbox;
  late SmsImportStore store;
  late bool done;

  setUpAll(() async {
    // Prime the static asset Future in the real test zone for all widget tests.
    await Currency.load();
    engine = BankSmsParser(
      const RuleCompiler().loadRuntime(
        jsonDecode(
          File(
            'packages/universal_bank_sms_parser/distribution/packs/india/sbi.json',
          ).readAsStringSync(),
        ) as Map<String, dynamic>,
      ),
    );
  });

  final initialAsync = SharedPreferencesAsyncPlatform.instance;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    ProController.instance.bindLocalPreview(null);
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    inbox = _Inbox();
    store = SmsImportStore(
      SmsImportRepository(db),
      platform: inbox,
      engineLoader: () async => engine,
    );
    done = false;
  });
  tearDown(() async {
    ProController.instance.bindLocalPreview(null);
    SharedPreferencesAsyncPlatform.instance = initialAsync;
    store.dispose();
    await db.close();
  });

  /// Lets the database and scan work run until [ready].
  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 300 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Let the pages' crossfade finish, so only the new page is on screen.
    if (ready()) await tester.pump(const Duration(milliseconds: 400));
    if (!ready()) {
      // What the screen showed instead, to see where it stopped.
      final texts = find
          .byType(Text)
          .evaluate()
          .map(
            (e) =>
                (e.widget as Text).data ??
                (e.widget as Text).textSpan?.toPlainText(),
          );
      fail('Still showing: ${texts.join(' | ')}');
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  bool shows(String text) =>
      find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  Future<void> open(WidgetTester tester, {SyncController? sync}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          database: db,
          sync: sync,
          sms: store,
          onDone: () => done = true,
        ),
      ),
    );
  }

  Future<void> leavePro(WidgetTester tester) async {
    await waitFor(tester, () => shows('Try Pro features'));
    expect(find.text('Free forever'), findsNothing);
    await tester.tap(find.text('Continue with Free'));
  }

  Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

  testWidgets(
    'optional local Pro preview never signs in; free backup is separate',
    (tester) async {
      final sync = _PreviewSync(SyncRepository(db));
      addTearDown(sync.dispose);
      addTearDown(() => ProController.instance.bindLocalPreview(null));
      await open(tester, sync: sync);
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      await tester.tap(find.text('Get started'));
      await waitFor(tester, () => shows('Try Pro features'));
      final activate = find.byKey(const Key('activate-pro-preview'));
      await tester.ensureVisible(activate);
      await tester.pumpAndSettle();
      await tester.tap(activate);
      await waitFor(tester, () => ProController.instance.previewActive);
      expect(sync.signIns, 0);
      expect(sync.activations, 0);
      expect(find.text('Sign in with Google'), findsNothing);
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Sync and back up'));
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Continue without signing in'), findsOneWidget);
      expect(find.byKey(const Key('activate-pro-preview')), findsNothing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in with Google'));
      await waitFor(tester, () => shows('Not now'));
      await tester.tap(find.text('Not now'));
      await waitFor(tester, () => shows('Track spending automatically'));
      expect(sync.signIns, 1);
      expect(sync.activations, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop onboarding wheel scrolls without unattached scrollbar', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final before = scrollable.position.pixels;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(170, 360),
        scrollDelta: Offset(0, 320),
      ),
    );
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('backup, then SMS; Skip finishes without asking', (tester) async {
    final sync = _Sync(SyncRepository(db));
    addTearDown(sync.dispose);
    await open(tester, sync: sync);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    expect(find.bySemanticsLabel('Step 1 of 6'), findsOneWidget);
    expect(find.text('Free forever'), findsOneWidget);
    expect(find.text('Auto SMS tracking'), findsOneWidget);
    expect(find.text('Drive backup'), findsOneWidget);
    expect(find.text('7 category budgets'), findsOneWidget);
    expect(find.text('Total monthly budget'), findsOneWidget);
    expect(find.text('Unlimited stocks'), findsOneWidget);
    expect(find.text('7 mutual funds'), findsOneWidget);
    expect(find.text('7 ETFs'), findsOneWidget);
    expect(find.text('3 crypto holdings'), findsOneWidget);
    expect(find.text('3 metal holdings'), findsOneWidget);
    expect(find.text('3 forex holdings'), findsOneWidget);
    expect(shows('Portfolio: unlimited stocks'), isFalse);
    expect(find.byKey(const Key('activate-pro-preview')), findsNothing);
    expect(find.byType(OnboardingSmsExample), findsNothing);

    expect(shows('same Google account'), isTrue);
    expect(shows('No Simple Money account needed'), isTrue);
    final heroTop = tester.getRect(find.byType(HeroSlot).last).top;
    final heroSize = tester.getSize(find.byType(HeroSlot).last);
    await tester.tap(find.text('Get started'));
    await waitFor(tester, () => shows('Try Pro features'));
    expect(find.text('Sign in with Google'), findsNothing);
    expect(find.text('Free forever'), findsNothing);
    expect(find.byKey(const Key('activate-pro-preview')), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('What Pro adds')).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('activate-pro-preview'))).dy,
      ),
    );

    expect(shows('No subscription starts here'), isTrue);
    await tester.tap(find.text('Continue with Free'));
    await waitFor(tester, () => shows('Sync and back up'));
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.byKey(const Key('activate-pro-preview')), findsNothing);
    expect(shows('What Pro adds'), isFalse);
    expect(shows('Free keeps Android devices separate'), isTrue);
    expect(shows('No Simple Money account needed'), isTrue);
    // Says where the backup lives, before asking to sign in.
    expect(shows('private, hidden app data folder'), isTrue);
    expect(shows('Only Simple Money can access its app data'), isTrue);
    expect(find.bySemanticsLabel('Step 3 of 6'), findsOneWidget);
    // The picture is the same size and in the same place on every page.
    expect(tester.getRect(find.byType(HeroSlot).last).top, heroTop);
    expect(tester.getSize(find.byType(HeroSlot).last), heroSize);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Skip'));
    await waitFor(tester, () => shows('Track spending automatically'));
    expect(tester.getRect(find.byType(HeroSlot).last).top, heroTop);
    expect(tester.takeException(), isNull);

    // Back returns to the backup step, including the visible affordance
    // needed on desktop.
    await tester.tap(find.byKey(const Key('onboarding-back')));
    await waitFor(tester, () => shows('Sync and back up'));
    await tester.tap(find.text('Skip'));
    await waitFor(tester, () => shows('Track spending automatically'));

    await tester.tap(find.text('Skip'));
    await waitFor(tester, () => done);
    expect(inbox.requests, 0);
    expect((await prefs()).getBool(Onboarding.doneKey), isTrue);
    expect((await prefs()).getBool(Onboarding.backupSeenKey), isTrue);
  });

  testWidgets('the currency step starts from the phone region and saves it', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MainCurrencyController(
      AccountStore(AccountRepository(db)),
      ExchangeRates(db, MockClient((_) async => http.Response('{}', 404))),
      isOnline: () async => false,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            MainCurrencyScope(controller: controller, child: child!),
        home: OnboardingScreen(
          database: db,
          sms: store,
          onDone: () => done = true,
        ),
      ),
    );
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('Each account can still keep'));
    expect(find.text('USD'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await waitFor(tester, () => shows('Track spending automatically'));
    expect(controller.code, 'USD');
    expect(
      (await prefs()).getString(MainCurrencyController.preferenceKey),
      contains('USD'),
    );
  });

  testWidgets('without Drive there is no backup step', (tester) async {
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('Track spending automatically'));
    await tester.tap(find.text('Skip'));
    await waitFor(tester, () => done);
    // No backup step was shown, so it isn't marked seen.
    expect((await prefs()).getBool(Onboarding.backupSeenKey), isNull);
  });

  testWidgets('the SMS step says what is used before it asks', (tester) async {
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('Track spending automatically'));
    expect(shows('Recognize supported bank messages'), isTrue);
    expect(
      find.text('Only bank messages are used. OTPs and chats are skipped.'),
      findsOneWidget,
    );
    expect(find.text('SMS processing happens on your phone.'), findsOneWidget);
    expect(shows('ask to allow SMS and notifications'), isTrue);
    // Skip is at the top right; Allow SMS is the one bottom button.
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Allow SMS'), findsOneWidget);
    // Nothing is asked until the button is tapped.
    expect(inbox.requests, 0);
  });

  testWidgets('a refused prompt keeps the page; Skip then ends the setup', (
    tester,
  ) async {
    inbox.granted = false;
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('Track spending automatically'));
    await tester.tap(find.text('Allow SMS'));
    await waitFor(tester, () => shows('Permission was not given'));
    // Still on the same page, nothing finished, SMS off.
    expect(inbox.requests, 1);
    expect(done, isFalse);
    expect(store.enabled, isFalse);
    expect((await prefs()).getBool(Onboarding.doneKey), isNull);
    expect(find.text('Allow SMS'), findsOneWidget);

    // Trying again asks again, and is refused again.
    await tester.tap(find.text('Allow SMS'));
    await waitFor(tester, () => inbox.requests == 2);
    await waitFor(tester, () => shows('Permission was not given'));
    expect(done, isFalse);

    await tester.tap(find.text('Skip'));
    await waitFor(tester, () => done);
    expect((await prefs()).getBool(Onboarding.doneKey), isTrue);
  });

  testWidgets('allowed: scans, lists the accounts found, saves a balance', (
    tester,
  ) async {
    inbox.rows = [
      InboxSms(
        1,
        BankSms(
          sender: 'ATMSBI',
          body:
              'Rs.500 debited from A/c X1234 on 13Sep25. Avl Bal Rs.999999999',
          receivedAt: DateTime(2026, 10, 7, 12),
        ),
      ),
    ];
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('Track spending automatically'));
    await tester.tap(find.text('Allow SMS'));
    await waitFor(tester, () => inbox.requests == 1);
    await waitFor(tester, () => store.enabled);
    // The scan ends on its result; the balances wait for the person to go on.
    await waitFor(tester, () => shows('Here is what we found'));
    expect(shows('Check your balances'), isFalse);
    expect(inbox.requests, 1);
    expect(store.enabled, isTrue);
    expect(find.bySemanticsLabel('Step 4 of 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Check accounts'));
    await waitFor(tester, () => shows('Check your balances'));

    final accounts = await tester.runAsync(() => AccountRepository(db).load());
    final bank = accounts!.single;
    expect(find.byType(TextField), findsNothing);

    // Then the choice: save what was found, or only what comes from now on.
    await tester.tap(find.text('Continue'));
    await waitFor(tester, () => shows('Import past transactions?'));
    await tester.tap(find.text('Save found transactions'));
    await waitFor(tester, () => done);
    expect((await prefs()).getBool(Onboarding.doneKey), isTrue);
  });

  testWidgets(
    'actual welcome is readable at narrow text scale and wide window, CTA remains reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: OnboardingScreen(
            database: db,
            sms: store,
            onDone: () => done = true,
          ),
        ),
      );
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      expect(find.byType(OnboardingSmsExample), findsNothing);
      expect(shows('Suggested category'), isFalse);
      expect(shows('No ads'), isTrue);
      expect(shows('Pro'), isFalse);
      final getStarted = find.text('Get started');
      expect(tester.getRect(getStarted).bottom, lessThan(680));
      expect(inbox.requests, 0);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1400, 960);
      await tester.pumpAndSettle();
      expect(tester.getCenter(getStarted).dx, closeTo(700, 1));
      expect(tester.getRect(getStarted).bottom, lessThan(920));
      expect(find.byType(OnboardingSmsExample), findsNothing);
      await tester.tap(getStarted);
      await leavePro(tester);
      await waitFor(tester, () => shows('Track spending automatically'));
      expect(find.byType(OnboardingSmsExample), findsOneWidget);
      expect(inbox.requests, 0);
      await tester.binding.handlePopRoute();
      await waitFor(tester, () => shows('Try Pro features'));
      await tester.binding.handlePopRoute();
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      await tester.tap(getStarted);
      await leavePro(tester);
      await waitFor(tester, () => shows('Track spending automatically'));
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => done);
      expect(inbox.requests, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'non-SMS platform welcome shows manual benefits, not SMS claims',
    (tester) async {
      inbox.available = false;
      SharedPreferences.setMockInitialValues({Onboarding.backupSeenKey: true});
      final sync = _Sync(SyncRepository(db));
      addTearDown(sync.dispose);
      await open(tester, sync: sync);
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      expect(find.byType(OnboardingSmsExample), findsNothing);
      expect(shows('Transactions'), isTrue);
      expect(shows('Accounts'), isTrue);
      expect(shows('Auto SMS tracking'), isFalse);
      expect(shows('No ads'), isTrue);
      await tester.tap(find.text('Get started'));
      await leavePro(tester);
      await waitFor(tester, () => shows('Sync and back up'));
      expect(find.text('Sign in with Google'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => done);
      expect(inbox.requests, 0);
    },
  );

  testWidgets('configured non-SMS platform does not ask a linked user again', (
    tester,
  ) async {
    inbox.available = false;
    final sync = _PreviewSync(SyncRepository(db));
    sync.status = const SyncStatus(
      enabled: true,
      pending: 0,
      email: 'already-linked@example.invalid',
    );
    addTearDown(sync.dispose);
    await open(tester, sync: sync);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => done);
    expect(sync.signIns, 0);
    expect(find.text('Sign in with Google'), findsNothing);
  });

  testWidgets(
    'appearance choice uses real settings, free preview and skip safely',
    (tester) async {
      final appearance = AppearanceController();
      await appearance.restore();
      addTearDown(appearance.dispose);
      final pro = ProController.instance;
      pro.ownsLifetime = false;
      pro.subscribed = false;
      ProController.enforceLimits = true;
      addTearDown(() {
        pro.ownsLifetime = false;
        pro.subscribed = false;
      });
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final main = MainCurrencyController(
        AccountStore(AccountRepository(db)),
        ExchangeRates(db, MockClient((_) async => http.Response('{}', 404))),
        isOnline: () async => false,
      );
      addTearDown(main.accounts.dispose);
      addTearDown(main.dispose);
      SharedPreferences.setMockInitialValues({
        MainCurrencyController.preferenceKey: jsonEncode({
          'code': 'INR',
          'digits': 2,
          'territory': 'IN',
        }),
      });
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: appearance,
          builder: (context, mode, _) => MaterialApp(
            theme: appTheme(Brightness.light, style: appearance.style),
            darkTheme: appTheme(Brightness.dark, style: appearance.style),
            themeMode: mode,
            builder: (context, child) => AppearanceScope(
              controller: appearance,
              child: MainCurrencyScope(
                controller: main,
                child: MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
              ),
            ),
            home: OnboardingScreen(
              database: db,
              sms: store,
              onDone: () => done = true,
            ),
          ),
        ),
      );
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      await tester.tap(find.text('Get started'));
      await leavePro(tester);
      await waitFor(tester, () => shows('Choose your currency'));
      expect(find.text('INR'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Make it yours'));
      expect(shows('Simple is free'), isTrue);
      expect(shows('What Pro adds'), isFalse);
      final aurora = find.byKey(const ValueKey('onboarding-look-aurora'));
      await tester.tap(aurora);
      await waitFor(tester, () => shows('Start preview'));
      expect(pro.previewUsed, isFalse);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(pro.previewUsed, isFalse);
      expect(appearance.style, AppStyle.simple);
      await tester.tap(aurora);
      await waitFor(tester, () => shows('Start preview'));
      await tester.tap(find.text('Start preview'));
      await waitFor(
        tester,
        () =>
            appearance.style == AppStyle.aurora &&
            appearance.value == ThemeMode.dark,
      );
      expect(pro.previewActive, isTrue);
      final previewEnd = pro.previewEndsAt;
      final savedPreview = await prefs();
      await waitFor(
        tester,
        () => savedPreview.getString('ui_style') == 'aurora',
      );
      expect(shows('Your 48-hour Pro preview is active'), isTrue);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('onboarding-back')));
      await waitFor(tester, () => shows('Choose your currency'));
      expect(find.text('INR'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Make it yours'));
      expect(appearance.style, AppStyle.aurora);
      tester.view.physicalSize = const Size(1400, 960);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('onboarding-look-simple')));
      await waitFor(tester, () => appearance.style == AppStyle.simple);
      expect((await prefs()).getString('ui_style'), 'simple');
      expect(pro.previewEndsAt, previewEnd);
      final light = find.byKey(const ValueKey('onboarding-mode-light'));
      await tester.ensureVisible(light);
      await tester.tap(light);
      await waitFor(tester, () => appearance.value == ThemeMode.light);
      expect((await prefs()).getString('theme_mode'), 'light');
      // Glassy defaults to dark even if the user explicitly chose Light.
      final glassy = find.byKey(const ValueKey('onboarding-look-glassy'));
      await tester.ensureVisible(glassy);
      await tester.tap(glassy);
      await waitFor(
        tester,
        () =>
            appearance.style == AppStyle.glassy &&
            appearance.value == ThemeMode.dark,
      );
      expect((await prefs()).getString('theme_mode'), 'dark');
      expect(pro.previewEndsAt, previewEnd);
      await tester.tap(light);
      await waitFor(tester, () => appearance.value == ThemeMode.light);
      expect(appearance.style, AppStyle.glassy);

      // A purchased user can actually save a paid look; no preview timer.
      pro.ownsLifetime = true;
      await tester.ensureVisible(aurora);
      await tester.pumpAndSettle();
      await tester.tap(aurora);
      await waitFor(tester, () => appearance.style == AppStyle.aurora);
      final persisted = await prefs();
      await waitFor(tester, () => persisted.getString('ui_style') == 'aurora');
      expect(persisted.getString('ui_style'), 'aurora');
      expect(pro.isPro, isTrue);
      expect(shows('What Pro adds'), isFalse);
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => shows('Track spending automatically'));
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => done);
      expect(inbox.requests, 0);
      expect((await prefs()).getBool(Onboarding.doneKey), isTrue);
      expect((await prefs()).getInt(ProPromotion.completedKey), isNotNull);
      expect(await tester.runAsync(() => ProPromotion.qualify(db)), isNull);
      expect(await Onboarding.needed(), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      pro.bindLocalPreview(null);
      await tester.pump();
    },
  );

  testWidgets(
    'existing ledger never gains appearance setup or a promotional marker',
    (tester) async {
      await tester.runAsync(() async {
        await AccountRepository(db).ensureDefaultCashAccount();
        await db.customStatement('UPDATE accounts SET balance_minor = 100');
      });
      final appearance = AppearanceController();
      await appearance.restore();
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              AppearanceScope(controller: appearance, child: child!),
          home: OnboardingScreen(
            database: db,
            sms: store,
            onDone: () => done = true,
          ),
        ),
      );
      await waitFor(tester, () => shows('Welcome to Simple Money'));
      await tester.tap(find.text('Get started'));
      await waitFor(tester, () => shows('Track spending automatically'));
      expect(shows('Make it yours'), isFalse);
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => done);
      expect((await prefs()).containsKey(ProPromotion.completedKey), isFalse);
      expect(await Onboarding.needed(), isFalse);
    },
  );

  // Opt in to an actual Flutter widget-rendered preview with the real
  // production fonts. This is not a device screenshot and never uses live SMS.
  if (const bool.fromEnvironment('ONBOARDING_VISUAL_PREVIEW'))
    testWidgets('capture onboarding stages with production fonts', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await loadPreviewFonts();
        final roboto = File(
          "${Platform.environment['FLUTTER_ROOT'] ?? 'C:/Users/ADMIN/develop/flutter'}/bin/cache/artifacts/material_fonts/roboto-regular.ttf",
        );
        if (await roboto.exists()) {
          final bytes = ByteData.sublistView(await roboto.readAsBytes());
          await (FontLoader('Roboto')..addFont(Future.value(bytes))).load();
          await (FontLoader('Ahem')..addFont(Future.value(bytes))).load();
        }
      });
      SharedPreferences.setMockInitialValues({
        MainCurrencyController.preferenceKey: jsonEncode({
          'code': 'INR',
          'digits': 2,
          'territory': 'IN',
        }),
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final main = MainCurrencyController(
        AccountStore(AccountRepository(db)),
        ExchangeRates(db, MockClient((_) async => http.Response('{}', 404))),
        isOnline: () async => false,
      );
      final sync = _Sync(SyncRepository(db));
      addTearDown(main.accounts.dispose);
      addTearDown(main.dispose);
      addTearDown(sync.dispose);
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'IN')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      inbox.rows = [
        InboxSms(
          1,
          BankSms(
            sender: 'ATMSBI',
            body: 'Rs.500 debited from A/c X1234 on 13Sep25. Avl Bal Rs.12500',
            receivedAt: DateTime.now(),
          ),
        ),
      ];
      final boundary = GlobalKey();
      final appearance = AppearanceController();
      await appearance.restore();
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: appearance,
            builder: (context, mode, _) => MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(Brightness.light, style: appearance.style),
              darkTheme: appTheme(Brightness.dark, style: appearance.style),
              themeMode: mode,
              builder: (context, child) => AppearanceScope(
                controller: appearance,
                child: MainCurrencyScope(controller: main, child: child!),
              ),
              home: OnboardingScreen(
                database: db,
                sms: store,
                sync: sync,
                onDone: () => done = true,
              ),
            ),
          ),
        ),
      );
      final out = Directory('build/onboarding-preview')
        ..createSync(recursive: true);
      Future<void> shot(String name) async {
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('${out.path}/$name.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await waitFor(tester, () => shows('Welcome to Simple Money'));
      await shot('01-welcome');
      await tester.ensureVisible(
        find.text(
          "Your saved money records won't be locked without a subscription.",
        ),
      );
      await shot('01b-free-details');
      await tester.tap(find.text('Get started'));
      await waitFor(tester, () => shows('Try Pro features'));
      await shot('01c-pro');
      await tester.ensureVisible(find.byKey(const Key('activate-pro-preview')));
      await shot('01d-preview-action');
      await tester.tap(find.text('Continue with Free'));
      await waitFor(tester, () => shows('Choose your currency'));
      await shot('02-currency');
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Make it yours'));
      await shot('02a-theme-simple');
      await tester.tap(find.byKey(const ValueKey('onboarding-mode-light')));
      await waitFor(tester, () => appearance.value == ThemeMode.light);
      await tester.tap(find.byKey(const ValueKey('onboarding-look-glassy')));
      await waitFor(tester, () => shows('Start preview'));
      await tester.tap(find.text('Start preview'));
      await waitFor(
        tester,
        () =>
            appearance.style == AppStyle.glassy &&
            appearance.value == ThemeMode.dark,
      );
      await shot('02a-theme-glassy');
      await tester.tap(find.byKey(const ValueKey('onboarding-look-aurora')));
      await waitFor(
        tester,
        () =>
            appearance.style == AppStyle.aurora &&
            appearance.value == ThemeMode.dark,
      );
      await shot('02b-theme-aurora');
      tester.view.physicalSize = const Size(360, 780);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('aurora-photo')).hitTestable(),
        findsOneWidget,
      );
      await shot('02b-theme-aurora-360');
      tester.view.physicalSize = const Size(1200, 900);
      await shot('02c-theme-wide');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Sync and back up'));
      await shot('03-backup');
      await tester.tap(find.text('Skip'));
      await waitFor(tester, () => shows('Track spending automatically'));
      await shot('04-sms');
      await tester.tap(find.text('Allow SMS'));
      await waitFor(tester, () => shows('Here is what we found'));
      await shot('05-scan');
      await tester.tap(find.text('Check accounts'));
      await waitFor(tester, () => shows('Check your balances'));
      await shot('06-accounts');
      await tester.tap(find.text('Continue'));
      await waitFor(tester, () => shows('Import past transactions?'));
      await shot('07-save');
      await tester.tap(find.text('Start from today'));
      await waitFor(tester, () => done);
      expect(tester.takeException(), isNull);
      ProController.instance.bindLocalPreview(null);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    });

  testWidgets('SMS already on: one step, Finish only', (tester) async {
    inbox.requests = 1; // granted earlier
    await tester.runAsync(() => SmsImportRepository(db).enable(true));
    await open(tester);
    await waitFor(tester, () => shows('Welcome to Simple Money'));
    await tester.tap(find.text('Get started'));
    await leavePro(tester);
    await waitFor(tester, () => shows('SMS tracking is already on'));
    expect(find.text('Skip'), findsNothing);
    expect(find.bySemanticsLabel('Step 3 of 3'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await waitFor(tester, () => done);
    expect(inbox.requests, 1);
  });
}
