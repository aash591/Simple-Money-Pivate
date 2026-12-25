import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/adaptive_sheet.dart';
import 'package:simple_money/ui/components/modal_transition.dart';
import 'package:simple_money/ui/components/popup_zoom.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  for (final style in AppStyle.values) {
    testWidgets('$style sheets fade and rise only a short distance', (
      tester,
    ) async {
      late BuildContext page;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: style),
          home: Builder(
            builder: (context) {
              page = context;
              return const Scaffold();
            },
          ),
        ),
      );
      const key = Key('content');
      showAdaptiveSheet<void>(
        page,
        builder: (_) => const SizedBox(key: key, height: 300),
      );
      await tester.pump();
      final content = find.byKey(key);
      final start = tester.getTopLeft(content).dy;
      final reveal = tester.widget<PopupReveal>(find.byType(PopupReveal));
      expect(reveal.opacity.value, 0);
      await tester.pump(const Duration(milliseconds: 60));
      final mid = tester.getTopLeft(content).dy;
      expect(mid, lessThan(start));
      expect(reveal.opacity.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      final settled = tester.getTopLeft(content).dy;
      expect(start - settled, closeTo(ModalTransition.riseDistance, .01));
      expect(mid, greaterThan(settled));
      expect(reveal.opacity.value, 1);
      Navigator.of(page).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.getTopLeft(content).dy, inExclusiveRange(settled, start));
      expect(reveal.opacity.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(content, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reduced motion shows a sheet in place immediately', (
    tester,
  ) async {
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
    const key = Key('content');
    showAdaptiveSheet<void>(
      page,
      builder: (_) => const SizedBox(key: key, height: 300),
    );
    await tester.pump();
    final start = tester.getTopLeft(find.byKey(key));
    expect(find.byType(PopupReveal), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(key)), start);
  });
}
