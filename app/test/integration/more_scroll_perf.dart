import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/app.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/device_performance.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/more/settings/settings_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('More cold entry and repeated scrolling with production chrome', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ui_style': 'aurora',
      'theme_mode': 'dark',
    });
    await AppearanceController.preload();
    DevicePerformance.lowEnd = false;
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    await accounts.load();
    await categories.load();
    await accounts.save(
      name: 'Demo wallet',
      currency: 'INR',
      digits: 2,
      openingBalance: 100000,
    );
    await transactions.load();
    await tester.pumpWidget(
      SimpleMoneyApp(
        accountStore: accounts,
        categoryStore: categories,
        transactionStore: transactions,
      ),
    );
    await tester.pumpAndSettle();
    await Future<void>.delayed(const Duration(seconds: 3));
    final report = <String, Object>{};
    Future<void> measure(String phase, Future<void> Function() action) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      final frames = <ui.FrameTiming>[];
      void record(List<ui.FrameTiming> values) => frames.addAll(values);
      SchedulerBinding.instance.addTimingsCallback(record);
      try {
        await action();
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(seconds: 1));
      } finally {
        SchedulerBinding.instance.removeTimingsCallback(record);
      }
      expect(frames, isNotEmpty);
      List<double> sorted(Duration Function(ui.FrameTiming) metric) =>
          frames.map((f) => metric(f).inMicroseconds / 1000).toList()..sort();
      final build = sorted((f) => f.buildDuration);
      final raster = sorted((f) => f.rasterDuration);
      double p95(List<double> v) => v[((v.length - 1) * .95).round()];
      report[phase] = {
        'frames': frames.length,
        'build_p95': p95(build),
        'build_max': build.last,
        'raster_p95': p95(raster),
        'raster_max': raster.last,
        'build_over_16_7': build.where((v) => v > 16.67).length,
        'raster_over_16_7': raster.where((v) => v > 16.67).length,
      };
      debugPrint('MORE PERF $phase: ${report[phase]}');
    }

    await measure('entry', () async {
      await tester.tap(find.text('More').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.byType(MoreScreen).hitTestable(), findsOneWidget);
      expect(usesAurora(tester.element(find.byType(MoreScreen))), isTrue);
    });
    final more = find.byType(MoreScreen);
    final scrollable = find
        .descendant(of: more, matching: find.byType(Scrollable))
        .first;
    final scroll = tester.state<ScrollableState>(scrollable);
    Future<void> traverse() async {
      final distance = scroll.position.maxScrollExtent + 60;
      expect(distance, greaterThan(60));
      await tester.timedDrag(
        scrollable,
        Offset(0, -distance),
        const Duration(milliseconds: 850),
      );
      await tester.pumpAndSettle();
      await tester.timedDrag(
        scrollable,
        Offset(0, distance),
        const Duration(milliseconds: 850),
      );
      await tester.pumpAndSettle();
    }

    await measure('first_scroll', traverse);
    await measure('warm_scroll', () async {
      for (var i = 0; i < 3; i++) {
        await traverse();
      }
    });
    report['scroll_extent'] = scroll.position.maxScrollExtent;
    // Settings uses the same MenuGroup and menu artwork cache. Open it
    // through the real More menu and scroll the inner menu as a smoke test.
    await tester.scrollUntilVisible(
      find.text('Settings'),
      280,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    await measure('settings_entry', () async {
      await tester.tap(find.text('Settings').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
    final settingsScroll = find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await measure('settings_scroll', () async {
      await tester.timedDrag(
        settingsScroll,
        const Offset(0, -500),
        const Duration(milliseconds: 700),
      );
      await tester.pumpAndSettle();
      await tester.timedDrag(
        settingsScroll,
        const Offset(0, 500),
        const Duration(milliseconds: 700),
      );
    });
    report['shader_supported'] = ui.ImageFilter.isShaderFilterSupported;
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
  });
}
