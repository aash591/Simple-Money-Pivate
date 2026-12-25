import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/ui/more/ai/ai_suggestions_screen.dart';
import 'package:simple_money/ui/more/ai/structured_suggestion_preview.dart';

void main() {
  testWidgets(
    'Inbox scans multiple suggestions and opens one detailed review at a time',
    (tester) async {
      tester.view
        ..physicalSize = const Size(360, 780)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase(NativeDatabase.memory(), false);
      addTearDown(db.close);
      final repo = AgentSuggestionRepository(db);
      await tester.runAsync(() async {
        await repo.add([
          await repo.prepareNewCategory(
            name: 'Demo groceries',
            type: CategoryType.expense,
          ),
          await repo.prepareNewCategory(
            name: 'Demo transport',
            type: CategoryType.expense,
          ),
          const AgentSuggestionDraft(
            kind: AgentSuggestionKind.developerFeedback,
            target: 'demo',
            payload: {},
            summary: 'Demo feedback',
            detail: ['Synthetic'],
          ),
        ]);
      });
      await tester.pumpWidget(
        MaterialApp(home: AiSuggestionsScreen(database: db)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Review 3'), findsOneWidget);
      expect(find.byType(StructuredSuggestionPreview), findsNothing);
      expect(find.text('All types'), findsOneWidget);
      await tester.tap(find.text('All types'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Categories (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Demo feedback'), findsNothing);
      final row = find.textContaining('Demo groceries').first;
      await tester.scrollUntilVisible(
        row,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(StructuredSuggestionPreview), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);
      final skip = find.text('Skip');
      await tester.ensureVisible(skip);
      await tester.pumpAndSettle();
      await tester.tap(skip);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Review 2'), findsOneWidget);
      final saved = await tester.runAsync(() => repo.load());
      expect(
        saved!.where((s) => s.status == AgentSuggestionStatus.rejected),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
