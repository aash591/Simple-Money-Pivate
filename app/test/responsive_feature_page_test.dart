import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/feature_page.dart';
import 'package:simple_money/ui/components/secondary_header.dart';

void main() {
  testWidgets('feature header and action align to the body at desktop widths', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    const body = ValueKey('feature-body');
    const fab = ValueKey('feature-fab');
    const action = ValueKey('feature-action');
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: FeaturePage(
          title: 'Responsive feature',
          actions: [
            IconButton(
              key: action,
              tooltip: 'Edit',
              onPressed: () {},
              icon: const Icon(Icons.edit),
            ),
          ],
          floatingActionButton: FloatingActionButton(
            key: fab,
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
          child: SizedBox.expand(
            key: body,
            child: TextField(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(body)).width, 390);
    expect(tester.getSize(find.byType(SecondaryHeader)).width, 390);
    await tester.enterText(find.byType(TextField), 'Retained while resizing');
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    final content = tester.getRect(find.byKey(body));
    final header = tester.getRect(find.byType(SecondaryHeader));
    final fabRect = tester.getRect(find.byKey(fab));
    expect(content.width, 620);
    expect(header.width, 620);
    expect(header.left, closeTo(content.left, 1));
    expect(
      tester.getRect(find.byKey(action)).right,
      lessThanOrEqualTo(content.right),
    );
    expect(fabRect.right, lessThanOrEqualTo(content.right));
    expect(fabRect.right, greaterThan(content.right - 40));
    expect(controller.text, 'Retained while resizing');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
