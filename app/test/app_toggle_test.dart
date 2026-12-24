import 'package:simple_money/ui/components/glass_control_thumb.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/app_toggle.dart';

void main() {
  testWidgets(
    'tap and drag toggle the controlled value once and without overshoot',
    (tester) async {
      var value = false;
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Center(
                child: AppToggle(
                  value: value,
                  onChanged: (next) => setState(() {
                    value = next;
                    calls++;
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      final toggle = find.byType(AppToggle);
      final position = find.descendant(
        of: toggle,
        matching: find.byType(Positioned),
      );
      expect(tester.getSize(toggle), const Size(64, 48));
      expect(tester.widget<Positioned>(position).left, 2);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(tester.widget<Positioned>(position).left, inExclusiveRange(2, 22));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      expect(calls, 1);
      expect(tester.widget<Positioned>(position).left, 22);
      final gesture = await tester.startGesture(tester.getCenter(toggle));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(tester.widget<Positioned>(position).left, lessThan(15));
      expect(calls, 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(value, isFalse);
      expect(calls, 2);
      expect(tester.widget<Positioned>(position).left, 2);
    },
  );

  testWidgets('whole tile tap and direct control tap each change once', (
    tester,
  ) async {
    var value = false;
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppToggleTile(
              title: const Text('Setting'),
              value: value,
              onChanged: (next) => setState(() {
                value = next;
                calls++;
              }),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Setting'));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(calls, 1);
    await tester.tap(find.byType(AppToggle));
    await tester.pumpAndSettle();
    expect(value, isFalse);
    expect(calls, 2);
  });

  testWidgets(
    'disabled toggle does not respond and keyboard activation works',
    (tester) async {
      var value = false;
      var enabled = false;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Center(
                  child: AppToggle(
                    value: value,
                    onChanged: enabled
                        ? (next) => setState(() => value = next)
                        : null,
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byType(AppToggle));
      await tester.pumpAndSettle();
      expect(value, isFalse);
      update(() => enabled = true);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(value, isTrue);
    },
  );

  testWidgets('wallpaper slider preserves stepped dim range, taps and drag', (
    tester,
  ) async {
    var value = .45;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: SizedBox(
                width: 280,
                child: AppDimSlider(
                  value: value,
                  max: .85,
                  divisions: 17,
                  onChanged: (next) => setState(() => value = next),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.right - 1, rect.center.dy));
    await tester.pumpAndSettle();
    expect(value, closeTo(.85, .00001));
    await tester.dragFrom(
      Offset(rect.right - 24, rect.center.dy),
      const Offset(-240, 0),
    );
    await tester.pumpAndSettle();
    expect(value, closeTo(0, .00001));
    expect(tester.takeException(), isNull);
  });
  testWidgets('accent change and held glass thumb preserve control values', (
    tester,
  ) async {
    const first = Color(0xffc4499b), next = Color(0xff279ad3);
    var accent = first;
    var value = true;
    var dim = .45;
    late StateSetter update;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: accent)
                  .copyWith(primary: accent),
            ),
            home: Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppToggle(
                      value: value,
                      onChanged: (v) => setState(() => value = v),
                    ),
                    AppDimSlider(
                      value: dim,
                      max: .85,
                      divisions: 17,
                      onChanged: (v) => setState(() => dim = v),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    final toggle = find.byType(AppToggle);
    Finder thumb = find.descendant(
      of: toggle,
      matching: find.byType(GlassControlThumb),
    );
    expect(tester.widget<GlassControlThumb>(thumb).leading, first);
    update(() => accent = next);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassControlThumb>(thumb).leading, next);
    final touch = await tester.startGesture(tester.getCenter(toggle));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<GlassControlThumb>(thumb).activation, greaterThan(.9));
    expect(tester.getSize(thumb).width, greaterThan(52));
    expect(value, isTrue);
    await touch.up();
    await tester.pumpAndSettle();
    expect(value, isFalse);
    expect(tester.widget<GlassControlThumb>(thumb).activation, 0);

    final slider = find.byType(Slider);
    final sliderThumb = find.descendant(
      of: find.byType(AppDimSlider),
      matching: find.byType(GlassControlThumb),
    );
    final r = tester.getRect(slider);
    final knob = Offset(r.left + 24 + (r.width - 48) * dim / .85, r.center.dy);
    final held = await tester.startGesture(knob);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester.widget<GlassControlThumb>(sliderThumb).activation,
      greaterThan(.9),
    );
    await held.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(dim, greaterThan(.45));
    await held.up();
    await tester.pumpAndSettle();
    expect(tester.widget<GlassControlThumb>(sliderThumb).activation, 0);
  });
}
