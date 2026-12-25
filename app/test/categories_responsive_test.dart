import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/ui/components/app_back_button.dart';
import 'package:simple_money/ui/components/empty_state.dart';
import 'package:simple_money/ui/components/search_field.dart';
import 'package:simple_money/ui/components/segmented_pill.dart';
import 'package:simple_money/ui/more/categories/categories_screen.dart';
import 'package:simple_money/ui/more/categories/edit_category_screen.dart';

void main() {
  for (final width in [390.0, 680.0, 1440.0]) {
    testWidgets('Categories header, tabs, list and FAB align at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase(NativeDatabase.memory(), false);
      final store = CategoryStore(CategoryRepository(db))..usePreview([]);
      addTearDown(() async {
        store.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CategoriesScreen(store: store),
                  ),
                ),
                child: const Text('Open categories'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open categories'));
      await tester.pumpAndSettle();
      final contentWidth = width < 620 ? width : 620.0;
      final gutter = (width - contentWidth) / 2;
      final end = gutter + contentWidth;

      void expectChrome() {
        final header = tester.getRect(find.byType(SearchableHeader));
        expect(header.left, closeTo(gutter, .5));
        expect(header.width, closeTo(contentWidth, .5));
        expect(
          tester.getRect(find.byType(AppBackButton)).left,
          greaterThanOrEqualTo(gutter),
        );
        expect(
          tester.getRect(find.byType(AppSearchButton)).right,
          lessThanOrEqualTo(end),
        );
        expect(
          tester.getRect(find.byType(FloatingActionButton)).right,
          closeTo(end - 16, .5),
        );
        final tabs = tester.getRect(find.byType(SegmentedPillTabBar));
        expect(tabs.left, closeTo(gutter + 16, .5));
        expect(tabs.right, closeTo(end - 16, .5));
        final pages = tester.getRect(find.byType(TabBarView));
        expect(pages.left, closeTo(gutter, .5));
        expect(pages.width, closeTo(contentWidth, .5));
      }

      expect(find.byType(EmptyState), findsOneWidget);
      expectChrome();
      store.usePreview(const [
        Category(id: 1, name: 'Synthetic expense', type: CategoryType.expense),
        Category(id: 2, name: 'Synthetic income', type: CategoryType.income),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic expense'), findsOneWidget);
      expectChrome();
      final tab = tester.widget<SegmentedPillTabBar>(
        find.byType(SegmentedPillTabBar),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(TabBarView)),
      );
      await gesture.moveBy(Offset(-contentWidth * .25, 0));
      await tester.pump();
      await gesture.moveBy(Offset(-contentWidth * .25, 0));
      await tester.pump();
      expect(tab.controller!.animation!.value, greaterThan(0));
      expect(tab.controller!.animation!.value, lessThan(1));
      await gesture.moveBy(Offset(-contentWidth * .25, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Synthetic income'), findsOneWidget);
      expectChrome();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditCategoryScreen>(find.byType(EditCategoryScreen)).type,
        CategoryType.income,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byType(AppSearchButton));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('category-search'));
      final fieldRect = tester.getRect(field);
      expect(fieldRect.left, greaterThanOrEqualTo(gutter));
      expect(fieldRect.right, lessThanOrEqualTo(end));
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.enterText(field, 'Synthetic income');
      await tester.pumpAndSettle();
      expect(find.text('Synthetic income'), findsWidgets);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expectChrome();

      await tester.tap(find.text('Synthetic income'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditCategoryScreen>(find.byType(EditCategoryScreen))
            .category
            ?.id,
        2,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
