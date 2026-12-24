import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/glass_surface.dart';
import 'package:simple_money/ui/components/transactions/transaction_list_row.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:simple_money/ui/transactions/transactions_screen.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('measure real transaction scrolling with synthetic data', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final scratch = await Directory.systemTemp.createTemp('smscroll');
    final wallpaper = File('${scratch.path}/wallpaper.png');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 500, 1000),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff644839), Color(0xff234977), Color(0xff261830)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(0, 0, 500, 1000)),
    );
    for (var i = 0; i < 30; i++) {
      canvas.drawCircle(
        Offset((i * 113) % 500, (i * 173) % 1000),
        48,
        Paint()
          ..color = Color.fromARGB(
            100,
            (i * 47) % 256,
            (i * 19) % 256,
            (i * 83) % 256,
          ),
      );
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(500, 1000);
    await wallpaper.writeAsBytes(
      (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List(),
    );
    image.dispose();
    picture.dispose();
    final report = <String, Object>{};
    final now = DateTime.now();
    for (final dense in [false, true]) {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final repository = TransactionRepository(db);
      final transactions = TransactionStore(repository, accounts);
      await accounts.load();
      await categories.load();
      await accounts.save(
        name: 'Synthetic wallet',
        currency: 'INR',
        digits: 2,
        openingBalance: 100000000,
      );
      final cat = categories.categories.firstWhere((c) => c.name == 'Cafe');
      for (var i = 0; i < 180; i++) {
        await repository.addExpenseOrIncome(
          type: TransactionType.expense,
          amountMinor: 1000 + i * 7,
          accountId: accounts.accounts.first.id,
          categoryId: cat.id,
          title: 'Synthetic transaction $i',
          date: DateTime(
            now.year,
            now.month,
            dense ? 18 : 1 + i % 28,
            10,
            i % 60,
          ),
        );
      }
      await accounts.load();
      await transactions.load();
      for (final style in [AppStyle.simple, AppStyle.aurora]) {
        final appearance = AppearanceController()
          ..style = style
          ..wallpaperPath = style == AppStyle.aurora ? wallpaper.path : null;
        final key = '${dense ? 'dense' : 'spread'}-${style.name}';
        final timing = <ui.FrameTiming>[];
        void record(List<ui.FrameTiming> frames) => timing.addAll(frames);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(seconds: 2));
        SchedulerBinding.instance.addTimingsCallback(record);
        await tester.pumpWidget(
          AppearanceScope(
            controller: appearance,
            child: MaterialApp(
              key: ValueKey(key),
              theme: appTheme(Brightness.dark, style: style),
              home: GlassPage(
                child: Scaffold(
                  body: TransactionsScreen(
                    accountStore: accounts,
                    categoryStore: categories,
                    transactionStore: transactions,
                    onAddTransaction: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(seconds: 2));
        SchedulerBinding.instance.removeTimingsCallback(record);
        final rows = find
            .byType(TransactionListRow, skipOffstage: false)
            .evaluate()
            .length;
        report['$key-open'] = {...stats(timing), 'mounted_rows': rows};
        final list = find.byType(CustomScrollView).hitTestable().first;
        for (final pass in ['first', 'warm']) {
          timing.clear();
          await Future<void>.delayed(const Duration(seconds: 1));
          SchedulerBinding.instance.addTimingsCallback(record);
          await tester.timedDrag(
            list,
            const Offset(0, -1800),
            const Duration(milliseconds: 2000),
          );
          await tester.pumpAndSettle();
          await tester.timedDrag(
            list,
            const Offset(0, 1400),
            const Duration(milliseconds: 2000),
          );
          await tester.pumpAndSettle();
          await Future<void>.delayed(const Duration(seconds: 2));
          SchedulerBinding.instance.removeTimingsCallback(record);
          report['$key-$pass'] = {
            ...stats(timing),
            'mounted_rows': find
                .byType(TransactionListRow, skipOffstage: false)
                .evaluate()
                .length,
          };
        }
        debugPrint(
          'PERF $key: ${report.entries.where((e) => e.key.startsWith(key)).toList()}',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        appearance.dispose();
      }
      transactions.dispose();
      categories.dispose();
      accounts.dispose();
      await db.close();
    }
    binding.reportData = report;
  });
}

Map<String, Object> stats(List<ui.FrameTiming> frames) {
  final hz = ui.PlatformDispatcher.instance.views.first.display.refreshRate;
  final budget = 1000 / hz;
  double percentile(
    Duration Function(ui.FrameTiming) duration,
    double fraction,
  ) {
    final sorted = frames.map((f) => duration(f).inMicroseconds / 1000).toList()
      ..sort();
    return sorted.isEmpty
        ? 0
        : sorted[((sorted.length - 1) * fraction).round()];
  }

  return {
    'frames': frames.length,
    'display_hz': hz,
    'build_p95_ms': percentile((f) => f.buildDuration, .95),
    'build_max_ms': percentile((f) => f.buildDuration, 1),
    'raster_p95_ms': percentile((f) => f.rasterDuration, .95),
    'raster_max_ms': percentile((f) => f.rasterDuration, 1),
    'over_budget': frames
        .where(
          (f) =>
              f.buildDuration.inMicroseconds / 1000 > budget ||
              f.rasterDuration.inMicroseconds / 1000 > budget,
        )
        .length,
  };
}
