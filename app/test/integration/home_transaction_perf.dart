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

import 'package:simple_money/data/device_performance.dart';
import 'package:simple_money/data/repositories/home_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/ui/components/app_icon.dart';
import 'package:simple_money/data/repositories/budget_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/state/budget_store.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/state/home_layout.dart';
import 'package:simple_money/ui/components/accent_glow.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/liquid_glass_nav_bar.dart';
import 'package:simple_money/ui/components/nav_icon_motion.dart';
import 'package:simple_money/ui/home/home_dashboard.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('Home frame timing with same data and navbar A/B', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final scratch = await Directory.systemTemp.createTemp('smhome');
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
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final categories = CategoryStore(CategoryRepository(db));
    final repository = TransactionRepository(db);
    final transactions = TransactionStore(repository, accounts);
    final budgetRepository = BudgetRepository(db);
    final budgets = BudgetStore(budgetRepository);
    final debtRepository = DebtRepository(db);
    final debts = DebtStore(
      debtRepository,
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    await accounts.load();
    await categories.load();
    for (final name in [
      'Synthetic wallet',
      'Synthetic bank',
      'Synthetic savings',
    ]) {
      await accounts.save(
        name: name,
        currency: 'INR',
        digits: 2,
        openingBalance: 10000000,
      );
    }
    final expenseCats = categories.categories
        .where((c) => c.type == CategoryType.expense)
        .take(12)
        .toList();
    final incomeCats = categories.categories
        .where((c) => c.type == CategoryType.income)
        .take(5)
        .toList();
    final now = DateTime.now();
    for (var m = 0; m < 6; m++) {
      for (var i = 0; i < 60; i++) {
        final incoming = i % 9 == 0;
        final cats = incoming ? incomeCats : expenseCats;
        await repository.addExpenseOrIncome(
          type: incoming ? TransactionType.income : TransactionType.expense,
          amountMinor: incoming ? 300000 + i * 13 : 1500 + i * 119,
          accountId: accounts.accounts[i % 3].id,
          categoryId: cats[i % cats.length].id,
          title: 'Synthetic purchase $m-$i',
          date: DateTime(now.year, now.month - m, 1 + i % 21, 10, i % 60),
        );
      }
    }
    await budgetRepository.saveTotal(
      currency: 'INR',
      digits: 2,
      fromMonth: now,
      amountMinor: 500000,
    );
    await debtRepository.addEntry(
      newPersonName: 'Synthetic lender',
      kind: DebtKind.borrow,
      amountMinor: 15000,
      accountId: accounts.accounts.first.id,
      date: now,
    );
    await debtRepository.addEntry(
      newPersonName: 'Synthetic borrower',
      kind: DebtKind.lend,
      amountMinor: 12000,
      accountId: accounts.accounts.first.id,
      date: now,
    );
    await accounts.load();
    await transactions.load();
    await debts.load();
    await DevicePerformance.restore();
    final originalLowEnd = DevicePerformance.lowEnd;
    // Diagnostic only: ensure the full production glass path is exercised.
    DevicePerformance.lowEnd = false;
    final report = <String, Object>{
      'device_low_end': originalLowEnd,
      'shader_supported': ui.ImageFilter.isShaderFilterSupported,
      'fixture_transactions': 362,
    };
    final themeMode = ValueNotifier(ThemeMode.dark);
    final layout = HomeLayout();
    final navVisible = ValueNotifier(true);
    final navigation = LiquidGlassNavBar(
      selectedIndex: 0,
      onDestinationSelected: (_) {},
      destinations: const [
        LiquidGlassDestination(
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
          label: 'Home',
          motion: NavIconMotion.home,
        ),
        LiquidGlassDestination(
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long_rounded,
          label: 'Transactions',
          motion: NavIconMotion.transactions,
        ),
        LiquidGlassDestination(
          icon: Icons.pie_chart_outline_rounded,
          selectedIcon: Icons.pie_chart_rounded,
          label: 'Budgets',
          motion: NavIconMotion.budgets,
        ),
        LiquidGlassDestination(
          icon: Icons.more_horiz_rounded,
          selectedIcon: Icons.more_horiz_rounded,
          label: 'More',
          motion: NavIconMotion.more,
        ),
      ],
    );
    for (final style in [AppStyle.simple, AppStyle.aurora]) {
      final appearance = AppearanceController()
        ..style = style
        ..wallpaperPath = style == AppStyle.aurora ? wallpaper.path : null;
      navVisible.value = true;
      await tester.pumpWidget(
        AppearanceScope(
          controller: appearance,
          child: HomeLayoutScope(
            layout: layout,
            child: MaterialApp(
              key: ValueKey(style),
              theme: appTheme(Brightness.dark, style: style),
              home: Scaffold(
                extendBody: true,
                body: AccentGlowScope(
                  child: HomeDashboard(
                    accountStore: accounts,
                    categoryStore: categories,
                    transactionStore: transactions,
                    budgetStore: budgets,
                    debtStore: debts,
                    themeMode: themeMode,
                    onChangeThemeMode: (_) {},
                    onOpenTransactions: (_) {},
                    onOpenBudgets: (_, __) {},
                  ),
                ),
                floatingActionButton: AddFab(onPressed: () {}),
                bottomNavigationBar: ValueListenableBuilder<bool>(
                  valueListenable: navVisible,
                  child: navigation,
                  builder: (context, visible, child) =>
                      Opacity(opacity: visible ? 1 : 0, child: child),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await Future<void>.delayed(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Top expense categories'), findsOneWidget);
      // The actual badge asset providers should already be decoded, including
      // income icons below the fold, before measuring the first scroll.
      final summary = await HomeRepository(db)
          .loadScope(now, const SingleCurrency('INR', 2));
      final icons = {
        for (final c in [
          ...summary.categories.take(5),
          ...summary.incomeCategories.take(5),
        ])
          if (appIconImage(c.icon, Brightness.dark) case final image?) image,
      };
      final configuration = createLocalImageConfiguration(
        tester.element(find.byType(HomeDashboard)),
      );
      var ready = 0;
      for (final image in icons) {
        final status = await image.obtainCacheStatus(
          configuration: configuration,
        );
        if (status != null &&
            !status.pending &&
            (status.keepAlive || status.live))
          ready++;
      }
      report['${style.name}-prewarm'] = {'ready': ready, 'total': icons.length};
      debugPrint('HOME PERF ${style.name} prewarm $ready/${icons.length}');
      final list = find.byType(ListView).hitTestable().first;
      final state = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      Future<void> traverse() async {
        for (var i = 0; i < 10; i++) {
          if (state.position.extentAfter <= 10) break;
          await tester.timedDrag(
            list,
            const Offset(0, -630),
            const Duration(milliseconds: 850),
          );
          await tester.pump(const Duration(milliseconds: 150));
        }
        for (var i = 0; i < 10; i++) {
          if (state.position.pixels <= 10) break;
          await tester.timedDrag(
            list,
            const Offset(0, 630),
            const Duration(milliseconds: 850),
          );
          await tester.pump(const Duration(milliseconds: 150));
        }
        await tester.pumpAndSettle();
      }

      for (final (phase, visible) in [
        ('first', true),
        ('warm', true),
        if (style == AppStyle.aurora) ...[
          ('warm-no-navbar', false),
          ('warm-navbar-repeat', true),
        ],
      ]) {
        navVisible.value = visible;
        await tester.pumpAndSettle();
        // Compare the same scroll offset and identical viewport geometry.
        state.position.jumpTo(0);
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(seconds: 2));
        final frames = <ui.FrameTiming>[];
        void collect(List<ui.FrameTiming> list) => frames.addAll(list);
        SchedulerBinding.instance.addTimingsCallback(collect);
        await traverse();
        await Future<void>.delayed(const Duration(seconds: 2));
        SchedulerBinding.instance.removeTimingsCallback(collect);
        final result = {
          ...stats(frames),
          'scroll_extent': state.position.maxScrollExtent,
          'end_offset': state.position.pixels,
        };
        report['${style.name}-$phase'] = result;
        debugPrint('HOME PERF ${style.name}-$phase $result');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      appearance.dispose();
    }
    DevicePerformance.lowEnd = originalLowEnd;
    navVisible.dispose();
    themeMode.dispose();
    layout.dispose();
    debts.dispose();
    budgets.dispose();
    transactions.dispose();
    categories.dispose();
    accounts.dispose();
    await db.close();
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
