import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/ui/components/app_toggle.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/glass_control_thumb.dart';
import 'package:simple_money/ui/components/liquid_glass_nav_bar.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('GPU glass controls render and track drag', (tester) async {
    var toggle = true;
    var dim = .45;
    final boundary = GlobalKey();
    const switchKey = ValueKey('test-switch');
    const sliderKey = ValueKey('test-slider');
    const accent = Color(0xff9560ff);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(
            Brightness.dark,
            style: AppStyle.aurora,
            accentColor: accent,
          ),
          home: Scaffold(
            body: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xff16243a),
                    Color(0xff312145),
                    Color(0xff171828),
                  ],
                ),
              ),
              child: StatefulBuilder(
                builder: (context, setState) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Appearance',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 20),
                        MoneyCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          child: Column(
                            children: [
                              AppToggleTile(
                                title: const Text('Vibrations'),
                                subtitle: const Text('Haptic feedback'),
                                value: toggle,
                                onChanged: (v) => setState(() => toggle = v),
                              ),
                              const Divider(height: 1),
                              ListTile(
                                title: const Text('Glass effects'),
                                trailing: AppToggle(
                                  key: switchKey,
                                  value: toggle,
                                  onChanged: (v) => setState(() => toggle = v),
                                ),
                              ),
                              const Divider(height: 1),
                              AppToggleTile(
                                title: const Text('Hide amounts'),
                                value: false,
                                onChanged: (_) {},
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        MoneyCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text('Dim the picture'),
                                  ),
                                  Text('${(dim * 100).round()}%'),
                                ],
                              ),
                              AppDimSlider(
                                key: sliderKey,
                                value: dim,
                                max: .85,
                                divisions: 17,
                                onChanged: (v) => setState(() => dim = v),
                              ),
                              const Text(
                                'Adjust wallpaper dim to keep text readable.',
                              ),
                            ],
                          ),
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
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final report = <String, Object>{
      'shader_supported': ui.ImageFilter.isShaderFilterSupported,
    };
    Future<void> shot(String name) async {
      await tester.pump();
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ratio = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
      final image = await box.toImage(pixelRatio: ratio);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[name] = base64Encode(data.buffer.asUint8List());
      image.dispose();
    }

    await shot('rest');

    final held = await tester.startGesture(
      tester.getCenter(find.byKey(switchKey)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await tester.pump();
    final shader = find.byType(LiquidGlassBackdrop);
    if (ui.ImageFilter.isShaderFilterSupported) expect(shader, findsOneWidget);
    expect(
      tester
          .widget<GlassControlThumb>(
            find.descendant(
              of: find.byKey(switchKey),
              matching: find.byType(GlassControlThumb),
            ),
          )
          .activation,
      greaterThan(.9),
    );
    await shot('toggle_pressed');
    await held.moveBy(const Offset(-25, 0));
    await tester.pump();
    await held.up();
    await tester.pumpAndSettle();
    expect(toggle, isFalse);

    final slider = find.descendant(
      of: find.byKey(sliderKey),
      matching: find.byType(Slider),
    );
    final r = tester.getRect(slider);
    final pos = Offset(r.left + 24 + (r.width - 48) * dim / .85, r.center.dy);
    final drag = await tester.startGesture(pos);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await tester.pump();
    if (ui.ImageFilter.isShaderFilterSupported) expect(shader, findsOneWidget);
    await shot('slider_pressed');

    final frames = <ui.FrameTiming>[];
    void record(List<ui.FrameTiming> values) => frames.addAll(values);
    SchedulerBinding.instance.addTimingsCallback(record);
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(8, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();
    await Future<void>.delayed(const Duration(seconds: 1));
    SchedulerBinding.instance.removeTimingsCallback(record);
    expect(dim, greaterThan(.45));
    expect(shader, findsNothing);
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
    report['final_dim'] = dim;
    binding.reportData = report;
  });
}
