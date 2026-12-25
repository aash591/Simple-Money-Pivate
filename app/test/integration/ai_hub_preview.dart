import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/ui/more/ai/ai_assistant_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/ui/more/tools/split_bill_screen.dart';

import '../ai_assistant_flow_test.dart' show FakeAiSession;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('Visual review of the complete AI hub flow on Android', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    final ai = FakeAiSession(db);
    final repo = AgentSuggestionRepository(db);
    await repo.add([
      await repo.prepareNewCategory(
        name: 'Broadband',
        type: CategoryType.expense,
      ),
      await repo.prepareNewCategory(
        name: 'Weekend outings',
        type: CategoryType.expense,
      ),
      const AgentSuggestionDraft(
        kind: AgentSuggestionKind.developerFeedback,
        target: 'demo',
        payload: {},
        summary: 'Improve account filters',
        detail: ['Synthetic example'],
      ),
    ]);
    ai.pendingSuggestions = 3;
    final boundary = GlobalKey();
    final report = <String, Object>{};
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light, style: AppStyle.simple),
          home: AiAssistantScreen(controller: ai),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 2);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[name] = base64Encode(data.buffer.asUint8List());
      image.dispose();
    }

    Future<void> click(String label, {double delta = 220}) async {
      final target = find.text(label).last;
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          delta,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await shot('welcome');
    await click('Connect an AI app');
    await shot('choose_app');
    await click('ChatGPT');
    await shot('setup');
    await click('Get connection code');
    expect(ai.starts, 1);
    expect(ai.codes, 1);
    await shot('connection_code');
    ai.connectForTest();
    await tester.pumpAndSettle();
    await click('Done', delta: -220);
    await shot('active');
    await click('Stop access', delta: -220);
    await shot('ready');
    await click('Connected apps');
    await shot('manage');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await click('Review suggestions');
    await shot('inbox');
    await click('Create Broadband');
    await shot('expanded_review');
    expect(
      (await repo.load()).every(
        (s) => s.status == AgentSuggestionStatus.pending,
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    final accounts = AccountStore(AccountRepository(db));
    final cats = CategoryStore(CategoryRepository(db));
    final txRepo = TransactionRepository(db);
    final tx = TransactionStore(txRepo, accounts);
    final debtRepo = DebtRepository(db);
    final store = DebtStore(
      debtRepo,
      accountStore: accounts,
      categoryStore: cats,
      transactionStore: tx,
    );
    await accounts.load();
    await cats.load();
    await tx.load();
    await debtRepo.addEntry(
      newPersonName: 'Existing Friend',
      kind: DebtKind.lend,
      amountMinor: 1234,
      currency: 'INR',
      digits: 2,
      date: DateTime.now(),
    );
    await store.load();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.simple),
          home: SplitBillScreen(debtStore: store),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.testTextInput.register();
    await tester.enterText(find.byKey(const Key('bill-total')), '236');
    await tester.pumpAndSettle();
    Future<void> row(String key) async {
      final target = find.byKey(Key(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await row('bill-paid');
    await row('bill-choose-1');
    await shot('split_person_picker');
    await click('Existing Friend');
    await shot('split_selected');
    await row('bill-record-1');
    await shot('split_confirm');
    await click('Confirm debt');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-saved-1')), findsOneWidget);
    await shot('split_saved');
    await row('bill-remove-1');
    await shot('split_remove');
    await click('Remove debt');
    await tester.pumpAndSettle();
    expect((await debtRepo.load()).single.entries.single.amountMinor, 1234);
    expect(await txRepo.load(), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    store.dispose();
    tx.dispose();
    cats.dispose();
    accounts.dispose();
    report['verified'] = true;
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    ai.dispose();
    await db.close();
  });
}
