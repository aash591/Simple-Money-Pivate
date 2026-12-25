import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/ui/more/pro/pro_screen.dart';
import 'package:simple_money/ui/more/pro/pro_promotion_card.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'pro_offer_fixture.dart';
import 'preview_fonts.dart';

void main() {
  final pro = ProController.instance;
  final screenshot = GlobalKey();
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(400, 1500),
    Brightness brightness = Brightness.light,
    double scale = 1,
    Widget child = const ProScreen(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: screenshot,
        child: MaterialApp(
          theme: appTheme(brightness),
          debugShowCheckedModeBanner: false,
          home: child,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  setUp(() {
    pro.plans = const [];
    pro.storeAvailable = false;
    pro.loadingPlans = false;
    pro.pending = false;
    pro.purchasing = false;
    pro.error = null;
    ProController.aiNeedsPro = false;
    ProController.enforceLimits = true;
  });
  tearDown(() {
    pro.subscribed = false;
    pro.ownsLifetime = false;
    ProController.aiNeedsPro = false;
    ProController.enforceLimits = true;
  });

  testWidgets('supporter keeps management and only actual perks', (
    tester,
  ) async {
    pro.subscribed = true;
    await open(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("You’re a supporter"), findsOneWidget);
    expect(find.text('AI assistant'), findsNothing);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(9));
    expect(find.text('Manage subscription'), findsOneWidget);
    expect(find.text('Restore purchases'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('unavailable Play offers retry and restore, no fake trial', (
    tester,
  ) async {
    await open(tester);
    expect(
      find.text('Core money tracking stays free. No ads in Free or Pro.'),
      findsOneWidget,
    );
    expect(find.text('AI assistant'), findsNothing);
    expect(
      find.text("Google Play isn’t available on this device."),
      findsOneWidget,
    );
    expect(find.text('Restore purchases'), findsOneWidget);
    expect(find.byKey(const Key('pro-purchase')), findsNothing);
  });
  testWidgets('annual selected first, real terms; monthly can be chosen', (
    tester,
  ) async {
    pro.plans = samplePlans();
    pro.storeAvailable = true;
    ProController.aiNeedsPro = true;
    await open(tester);
    expect(find.text('Try Pro free for 2 months'), findsOneWidget);
    expect(find.textContaining('then INR 799/year'), findsOneWidget);
    expect(find.text('Annual'), findsOneWidget);
    expect(find.text('AI assistant'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pro-plan-monthly')));
    await tester.pump();
    expect(find.text('Get Pro - INR 129/month'), findsOneWidget);
    expect(
      find.textContaining('INR 129/month, charged by Google Play'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('monthly fallback and lifetime selection remain possible', (
    tester,
  ) async {
    pro.plans = samplePlans(annual: false);
    pro.storeAvailable = true;
    await open(tester);
    expect(find.text('Get Pro - INR 129/month'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pro-plan-lifetime')));
    await tester.pump();
    expect(find.text('Get lifetime Pro - INR 2999'), findsOneWidget);
    expect(
      find.text('One payment of INR 2999. No subscription.'),
      findsOneWidget,
    );
  });
  testWidgets('pending payment blocks purchase', (tester) async {
    pro.plans = samplePlans();
    pro.storeAvailable = true;
    pro.pending = true;
    await open(tester);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('pro-purchase')))
          .onPressed,
      isNull,
    );
    expect(find.textContaining('Payment processing.'), findsOneWidget);
  });
  testWidgets('lifetime supporter has nothing to manage', (tester) async {
    pro.ownsLifetime = true;
    await open(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("You’re a lifetime supporter"), findsOneWidget);
    expect(find.text('Manage subscription'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('narrow large text and wide screen keep real terms accessible', (
    tester,
  ) async {
    pro.plans = samplePlans();
    pro.storeAvailable = true;
    await open(
      tester,
      size: const Size(320, 568),
      brightness: Brightness.dark,
      scale: 1.3,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('pro-purchase')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Try Pro free for 2 months'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await open(tester, size: const Size(1440, 900));
    expect(find.text('Try Pro free for 2 months'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('promo is opt-in and shows actual post-trial charge', (
    tester,
  ) async {
    pro.plans = samplePlans();
    pro.storeAvailable = true;
    var dismiss = 0, offer = 0;
    await open(
      tester,
      child: Scaffold(
        body: ProPromotionCard(
          plan: pro.plans.first,
          onDismiss: () => dismiss++,
          onOffer: () => offer++,
        ),
      ),
    );
    expect(
      find.textContaining('2 months free, then INR 799/year'),
      findsOneWidget,
    );
    expect(offer, 0);
    await tester.tap(find.text('See offer'));
    await tester.tap(find.text('Not now'));
    expect(offer, 1);
    expect(dismiss, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('host render of actual screen (synthetic price)', (tester) async {
    if (!const bool.fromEnvironment('PRO_VISUAL_PREVIEW')) return;
    await tester.runAsync(loadPreviewFonts);
    pro.plans = samplePlans();
    pro.storeAvailable = true;
    for (final (label, size, brightness) in [
      ('phone-dark', const Size(393, 852), Brightness.dark),
      ('wide-light', const Size(1366, 900), Brightness.light),
    ]) {
      await open(tester, size: size, brightness: brightness);
      await tester.pumpAndSettle();
      final boundary =
          screenshot.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
        await Directory('build/pro_preview').create(recursive: true);
        await File('build/pro_preview/$label.png').writeAsBytes(bytes);
        image.dispose();
      });
    }
  });
}
