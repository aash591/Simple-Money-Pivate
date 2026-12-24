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
    // The first frame establishes that the chart is visible and at rest.
    await tester.pump();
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

  testWidgets('waits for an active finger drag to settle before revealing', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          physics: const ClampingScrollPhysics(),
          cacheExtent: 2000,
          children: [
            const SizedBox(height: 700),
            bar(.5),
            const SizedBox(height: 1000),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(200, 450));
    await gesture.moveBy(const Offset(0, -260));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown, 0);
    // The chart remains visible but still must not animate with the finger down.
    await tester.pump(const Duration(milliseconds: 1000));
    expect(shown, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shown, .5);
  });

  testWidgets('pauses a running reveal while dragging and finishes at rest', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          physics: const ClampingScrollPhysics(),
          children: [
            const SizedBox(height: 250),
            bar(.5),
            const SizedBox(height: 1000),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(shown, inExclusiveRange(0, .5));
    final gesture = await tester.startGesture(const Offset(200, 450));
    await gesture.moveBy(const Offset(0, -35));
    await tester.pump();
    final frozen = shown;
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown, frozen);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shown, .5);
  });

  testWidgets('does not reveal until the ballistic fling ends', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: controller,
          physics: const ClampingScrollPhysics(),
          cacheExtent: 2000,
          children: [
            const SizedBox(height: 680),
            bar(.5),
            const SizedBox(height: 450),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -140), 1000);
    expect(controller.position.isScrollingNotifier.value, isTrue);
    await tester.pump(const Duration(milliseconds: 50));
    expect(shown, 0);
    await tester.pumpAndSettle();
    expect(shown, .5);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('data updates during a drag wait for the scroll to stop', (
    tester,
  ) async {
    var target = .6;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return ListView(
              physics: const ClampingScrollPhysics(),
              children: [
                const SizedBox(height: 200),
                bar(target),
                const SizedBox(height: 1000),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(shown, .6);
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    update(() => target = .2);
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown, .6);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shown, .2);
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
