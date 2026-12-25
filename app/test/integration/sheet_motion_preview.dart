import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/device_performance.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/ui/more/debts/debt_sheet.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/adaptive_sheet.dart';
import 'package:simple_money/ui/components/glass_blur.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/glass_button.dart';
import 'package:simple_money/ui/components/number_keypad.dart';
import 'package:simple_money/ui/components/popup_zoom.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/components/row_reveal.dart';
import 'package:simple_money/ui/components/row_transition.dart';
import 'package:simple_money/ui/components/accent_glow.dart';
import 'package:simple_money/ui/transactions/transactions_screen.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:simple_money/ui/transactions/transaction_sheet.dart';
import 'package:simple_money/ui/transactions/transaction_widgets.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('real Add Transaction: inspect sheet and step motion on GPU', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
    final debtRepository = DebtRepository(db);
    final (:personId, addedCategory: _) = await debtRepository.addEntry(
      newPersonName: 'Demo person',
      kind: DebtKind.lend,
      amountMinor: 20000,
      currency: 'INR',
      digits: 2,
      date: DateTime.now(),
    );
    final debts = DebtStore(
      debtRepository,
      accountStore: accounts,
      categoryStore: categories,
      transactionStore: transactions,
    );
    await debts.load();
    final boundary = GlobalKey();
    final report = <String, Object>{};
    final frames = <ui.FrameTiming>[];
    void record(List<ui.FrameTiming> values) => frames.addAll(values);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          builder: (context, child) => ScreenAnchor(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xff68503e),
                      Color(0xff192c46),
                      Color(0xff332442),
                    ],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'December 2026',
                          style: TextStyle(fontSize: 24),
                        ),
                        const SizedBox(height: 24),
                        for (final title in [
                          'Net savings',
                          'Money in vs money out',
                          'Top expense categories',
                        ]) ...[
                          MoneyCard(
                            child: SizedBox(
                              height: 108,
                              child: Center(child: Text(title)),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        const Spacer(),
                        ElevatedButton(
                          onPressed: () => showAddTransactionSheet(
                            context,
                            accountStore: accounts,
                            categoryStore: categories,
                            transactionStore: transactions,
                          ),
                          child: const Text('Open Add Transaction'),
                        ),
                        ElevatedButton(
                          onPressed: () => showAddDebtSheet(
                            context,
                            store: debts,
                            personId: personId,
                            kind: DebtKind.lend,
                          ),
                          child: const Text('Open Add Debt'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> shot(String name) async {
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[name] = base64Encode(data.buffer.asUint8List());
      image.dispose();
    }

    Future<void> finishOpen() async {
      await tester.pumpAndSettle();
      // The route may wait for the prepared frost before its ticker starts.
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
    }

    final open = find.text('Open Add Transaction');

    // Capture real intermediate frames separately from the performance run.
    await tester.tap(open);
    await tester.pump();
    final revealFinder = find.byType(PopupReveal);
    expect(revealFinder, findsOneWidget);
    final reveal = tester.widget<PopupReveal>(revealFinder).opacity;
    for (var i = 0; i < 20 && reveal.value == 0; i++) {
      await tester.pump(const Duration(milliseconds: 12));
    }
    await shot('opening');
    await tester.pump(const Duration(milliseconds: 140));
    await shot('opening_mid');
    await finishOpen();
    expect(find.byType(NumberKeypad), findsOneWidget);
    await shot('amount');
    Future<void> typeAmount() async {
      await tester.tap(
        find.descendant(
          of: find.byType(NumberKeypad),
          matching: find.text('5'),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(NumberKeypad),
          matching: find.text('0'),
        ),
      );
      await tester.pumpAndSettle();
    }

    await typeAmount();
    final next = find.widgetWithText(GlassButton, 'Continue');
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    await shot('step_mid');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TypeChoiceCard, 'Expense'), findsOneWidget);
    await shot('type');
    await tester.tap(find.byType(AppBackButton).hitTestable().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await shot('back_mid');
    await tester.pumpAndSettle();
    expect(find.byType(NumberKeypad), findsOneWidget);
    await tester.tap(find.text('Cancel').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(TransactionSheet), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));

    SchedulerBinding.instance.addTimingsCallback(record);
    for (var i = 0; i < 3; i++) {
      await tester.tap(open);
      await finishOpen();
      await typeAmount();
      await tester.tap(next);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppBackButton).hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').hitTestable());
      await tester.pumpAndSettle();
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    SchedulerBinding.instance.removeTimingsCallback(record);
    report['frames'] = frames.length;
    report['over_16_7ms'] = frames
        .where(
          (f) =>
              f.buildDuration.inMicroseconds > 16667 ||
              f.rasterDuration.inMicroseconds > 16667,
        )
        .length;
    report['max_raster_ms'] = frames.isEmpty
        ? 0
        : frames
              .map((f) => f.rasterDuration.inMicroseconds / 1000)
              .reduce((a, b) => a > b ? a : b);
    report['shader_supported'] = ui.ImageFilter.isShaderFilterSupported;
    // Exercise the actual debt confirmation route on the GPU as well.
    await tester.tap(find.text('Open Add Debt'));
    await finishOpen();
    await typeAmount();
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text('Confirm debt'), findsOneWidget);
    final slider = find.byType(StepSlider);
    expect(tester.widget<StepSlider>(slider).modal, isFalse);
    final offsets = tester
        .widgetList<FractionalTranslation>(
          find.descendant(
            of: slider,
            matching: find.byType(FractionalTranslation),
          ),
        )
        .map((w) => w.translation)
        .toList();
    expect(offsets.any((o) => o.dx > 0), isTrue);
    expect(offsets.every((o) => o.dy == 0), isTrue);
    await shot('debt_confirm_mid');
    await tester.pumpAndSettle();
    await shot('debt_confirm');
    final accountRow = find.byKey(const ValueKey('debt-account-reveal'));
    expect(find.byType(RowReveal), findsWidgets);
    final full = tester.getSize(accountRow).height;
    await tester.tap(find.text('Update account balance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(accountRow).height, inExclusiveRange(0, full));
    await shot('debt_row_hiding');
    await tester.pumpAndSettle();
    expect(find.text('Paid from'), findsNothing);
    await tester.tap(find.text('Update account balance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(accountRow).height, inExclusiveRange(0, full));
    await shot('debt_row_reveal');
    await tester.pumpAndSettle();
    expect(tester.getSize(accountRow).height, closeTo(full, 1));
    expect(find.text('Paid from'), findsOneWidget);

    await tester.tap(find.byType(AppBackButton).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(NumberKeypad), findsOneWidget);
    await tester.tap(find.text('Cancel').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(DebtSheet), findsNothing);
    // The same repository reload a Drive peer merge triggers. Use only
    // synthetic in-memory rows: this does not contact the sync service.
    final now = DateTime.now();
    final cafe = categories.categories.firstWhere((c) => c.name == 'Cafe');
    Future<int> insert(String title, DateTime date) =>
        transactions.repository.addExpenseOrIncome(
          type: TransactionType.expense,
          amountMinor: 123456,
          accountId: accounts.accounts.single.id,
          categoryId: cafe.id,
          title: title,
          date: date,
        );
    await insert(
      'Existing demo purchase',
      DateTime(now.year, now.month, 1, 10),
    );
    await transactions.load();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          key: const ValueKey('sync-fixture'),
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: Scaffold(
            body: AccentGlowScope(
              child: TransactionsScreen(
                accountStore: accounts,
                categoryStore: categories,
                transactionStore: transactions,
                initialMonth: DateTime(now.year, now.month),
                onAddTransaction: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final existing = find
        .ancestor(
          of: find.text('Existing demo purchase'),
          matching: find.byType(RowTransition),
        )
        .first;
    expect(tester.widget<RowTransition>(existing).entering, isFalse);
    await insert('Synced demo purchase', DateTime(now.year, now.month, 2, 10));
    await transactions.load();
    await tester.pump();
    final synced = find
        .ancestor(
          of: find.text('Synced demo purchase'),
          matching: find.byType(RowTransition),
        )
        .first;
    final transition = find.descendant(
      of: synced,
      matching: find.byType(SizeTransition),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.widget<SizeTransition>(transition).sizeFactor.value,
      inExclusiveRange(0, 1),
    );
    await shot('sync_row_reveal');
    await tester.pumpAndSettle();
    expect(tester.widget<SizeTransition>(transition).sizeFactor.value, 1);
    await shot('sync_row_settled');
    expect(frames, isNotEmpty);
    expect(tester.takeException(), isNull);
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    debts.dispose();
    accounts.dispose();
    categories.dispose();
    transactions.dispose();
    await db.close();
  });
}
