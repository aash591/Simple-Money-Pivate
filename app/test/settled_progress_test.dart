import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/settled_progress.dart';

void main() {
  late double shown;
  Widget bar(double value) => SettledProgress(
    value: value,
    builder: (context, v) {
      shown = v;
      return const SizedBox(height: 40);
    },
  );

  testWidgets('fills once on screen, then eases to new values', (tester) async {
    await tester.pumpWidget(MaterialApp(home: bar(.6)));
    expect(shown, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(shown, inExclusiveRange(0, .6));
    await tester.pumpAndSettle();
    expect(shown, .6);
    await tester.pumpWidget(MaterialApp(home: bar(.2)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown, inExclusiveRange(.2, .6));
    await tester.pumpAndSettle();
    expect(shown, .2);
  });

  testWidgets('waits until scrolled at least 60% into view', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          cacheExtent: 2000,
          children: [const SizedBox(height: 1000), bar(.5)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(shown, 0);
    // 40px bar at 1000; the screen ends at 600. 410 shows 10px: not enough.
    await tester.drag(find.byType(ListView), const Offset(0, -410));
    await tester.pumpAndSettle();
    expect(shown, 0);
    await tester.drag(find.byType(ListView), const Offset(0, -30));
    await tester.pumpAndSettle();
    expect(shown, .5);
  });

  testWidgets('waits for the page to finish sliding in', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    navigator.currentState!.push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(seconds: 2),
        pageBuilder: (_, _, _) => bar(.5),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    expect(shown, 0);
    await tester.pumpAndSettle();
    expect(shown, .5);
  });

  testWidgets('does not fill while hidden', (tester) async {
    Widget host(bool enabled) => MaterialApp(
      home: TickerMode(enabled: enabled, child: bar(.5)),
    );
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(seconds: 3));
    expect(shown, 0);
    await tester.pumpWidget(host(true));
    await tester.pumpAndSettle();
    expect(shown, .5);
  });

  testWidgets('reduced motion shows the value at once', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: bar(.5),
        ),
      ),
    );
    expect(shown, .5);
  });
}
