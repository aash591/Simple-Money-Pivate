import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/backup/sync_repository.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/sms_import_repository.dart';
import 'package:simple_money/data/sms_inbox_platform.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/state/sms_import_store.dart';
import 'package:simple_money/state/sync_controller.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:simple_money/ui/welcome/onboarding_screen.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';

/// Visual review only. Exercise the actual onboarding screen and parser with
/// a synthetic inbox and in-memory database. Never access device SMS, sign in,
/// or touch an existing financial ledger/backup.
class _PreviewInbox extends SmsInboxPlatform {
  bool _granted = false;
  int requests = 0;
  @override
  bool get supported => true;
  @override
  Future<void> setRealtimeEnabled(bool enabled) async {}
  @override
  Future<bool> hasPermission() async => _granted;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return _granted = true;
  }

  @override
  Future<List<InboxSms>> readPage({
    required int afterId,
    required int since,
  }) async => afterId == 0
      ? [
          InboxSms(
            1,
            BankSms(
              sender: 'ATMSBI',
              body:
                  'Rs.500 debited from A/c X1234 on 13Sep25. Avl Bal Rs.12500',
              receivedAt: DateTime.now(),
            ),
          ),
        ]
      : [];
}

class _PreviewSync extends SyncController {
  _PreviewSync(super.repository);
  @override
  bool get supported => true;
  @override
  Future<void> refresh() async {}
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Android onboarding with synthetic data and real setup screens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      MainCurrencyController.preferenceKey: jsonEncode({
        'code': 'INR',
        'digits': 2,
        'territory': 'IN',
      }),
    });
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final client = http.Client();
    final currency = MainCurrencyController(
      accounts,
      ExchangeRates(db, client),
      isOnline: () async => false,
    );
    final inbox = _PreviewInbox();
    final sms = SmsImportStore(SmsImportRepository(db), platform: inbox);
    final sync = _PreviewSync(SyncRepository(db));
    final capture = GlobalKey();
    final report = <String, Object>{};
    var done = false;

    await tester.pumpWidget(
      RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          builder: (context, child) =>
              MainCurrencyScope(controller: currency, child: child!),
          home: OnboardingScreen(
            database: db,
            sms: sms,
            sync: sync,
            onDone: () => done = true,
          ),
        ),
      ),
    );

    Future<void> waitFor(String title) async {
      for (var i = 0; i < 400 && find.text(title).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(title), findsOneWidget);
      await tester.pumpAndSettle();
    }

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      final render =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      report[name] = base64Encode(data!.buffer.asUint8List());
      image.dispose();
    }

    Future<void> tap(String name) async {
      final finder = find.text(name);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 350));
    }

    await waitFor('Welcome to Simple Money');
    await shot('welcome');
    await tap('Get started');
    await waitFor('Try Pro features');
    await shot('pro_preview');
    await tap('Continue');
    await waitFor('Choose your currency');
    await shot('currency');
    await tap('Continue');
    await waitFor('Sync and back up');
    await shot('backup');
    await tap('Skip');
    await waitFor('Track spending automatically');
    await shot('sms_permission');
    expect(inbox.requests, 0);
    await tap('Allow SMS');
    await waitFor('Here is what we found');
    await shot('scan_result');
    await tap('Check accounts');
    await waitFor('Check your balances');
    await shot('accounts');
    await tap('Continue');
    await waitFor('Import past transactions?');
    await shot('save_choice');
    await tap('Start from today');
    for (var i = 0; i < 100 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, isTrue);
    expect(inbox.requests, 1);
    expect(tester.takeException(), isNull);
    report['verified'] = true;
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    sms.dispose();
    sync.dispose();
    currency.dispose();
    accounts.dispose();
    client.close();
    await db.close();
  });
}
