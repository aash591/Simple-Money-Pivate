import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/agent/agent_tools.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/more/ai/ai_suggestions_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'real MCP bulk category approval and review screen with synthetic data',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final tools = AgentTools(db);
      final account = await AccountRepository(db).save(
        name: 'Demo bank',
        currency: 'INR',
        digits: 2,
        openingBalance: 10000000,
      );
      final cats = await CategoryRepository(db).load();
      final existing = cats.firstWhere(
        (c) => c.type == CategoryType.expense && c.name == 'Shopping',
      );
      final other = cats.firstWhere(
        (c) => c.type == CategoryType.expense && c.id != existing.id,
      );
      final now = DateTime.now();
      final ids = <int>[];
      for (var i = 0; i < 4; i++) {
        ids.add(
          await TransactionRepository(db).addExpenseOrIncome(
            type: TransactionType.expense,
            amountMinor: [99900, 109900, 89900, 99900][i],
            accountId: account,
            categoryId: i.isEven ? existing.id : other.id,
            title: [
              'Demo Fiber',
              'Demo Broadband',
              'Demo Internet',
              'Demo Fiber',
            ][i],
            date: DateTime(now.year, now.month - i, 5),
          ),
        );
      }
      final response = await tools.call('suggest_category_assignment', {
        'type': 'expense',
        'parent_name': 'Work expenses',
        'subcategory_name': 'Broadband',
        'parent_icon': 'business',
        'subcategory_icon': 'wifi',
        'transaction_ids': ids,
        'reason': 'Group the business internet payments.',
      }, client: 'ChatGPT');
      expect(response['isError'], isNot(true));
      final before = (await AccountRepository(db).load()).single.balanceMinor;
      expect(
        (await tools.suggestions.load()).single.isCategoryAssignment,
        isTrue,
      );
      final boundary = GlobalKey();
      final report = <String, Object>{};
      Future<void> shot(String name) async {
        final box =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        report[name] = base64Encode(data.buffer.asUint8List());
        image.dispose();
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark, style: AppStyle.aurora),
            home: AiSuggestionsScreen(database: db),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create & categorize'), findsOneWidget);
      expect(find.text('Work expenses'), findsOneWidget);
      expect(find.text('Broadband'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      await shot('combined_suggestion');
      final all = find.text('View all 4 transactions');
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(find.text('Transactions to categorize'), findsOneWidget);
      await shot('assignment_review_all');
      await tester.tap(find.byType(AppBackButton).last);
      await tester.pumpAndSettle();
      final approve = find.text('Approve');
      await tester.ensureVisible(approve);
      await tester.pumpAndSettle();
      await tester.tap(approve);
      await tester.pumpAndSettle();
      final applied = (await tools.suggestions.load()).single;
      expect(applied.status, AgentSuggestionStatus.applied);
      final newCats = await CategoryRepository(db).load();
      final parent = newCats.singleWhere((c) => c.name == 'Work expenses');
      final child = newCats.singleWhere(
        (c) => c.name == 'Broadband' && c.parentId == parent.id,
      );
      final rows = await TransactionRepository(db).load();
      expect(
        rows
            .where((t) => ids.contains(t.id) && t.categoryId == child.id)
            .length,
        4,
      );
      expect((await AccountRepository(db).load()).single.balanceMinor, before);
      await tester.tap(find.text('Applied'));
      await tester.pumpAndSettle();
      expect(find.text('Transactions categorized'), findsOneWidget);
      await shot('assignment_applied');
      expect(tester.takeException(), isNull);
      binding.reportData = report;
      await tester.pumpWidget(const SizedBox.shrink());
      await db.close();
    },
  );
}
