import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/ui/more/pro/pro_feature_intro.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final pro = ProController.instance;
  final platform = SharedPreferencesAsyncPlatform.instance;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SharedPreferences.setMockInitialValues({});
    pro.bindLocalPreview(null);
    pro.subscribed = pro.ownsLifetime = false;
    ProController.debugPro = false;
    ProController.enforceLimits = true;
  });
  tearDown(() {
    pro.bindLocalPreview(null);
    pro.previewClock = DateTime.now;
    SharedPreferencesAsyncPlatform.instance = platform;
  });

  testWidgets(
    'optional feature preview unlocks only by explicit action, no checkout',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: pro,
              builder: (context, _) => pro.featuresUnlocked
                  ? const Text('Feature ready')
                  : const SingleChildScrollView(
                      child: ProFeatureIntro(
                        icon: Icons.insights_outlined,
                        title: 'See what changed',
                        description: 'Compare spending.',
                        example: 'Find repeated purchases.',
                        freeNote: 'Existing records stay free.',
                      ),
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(pro.previewUsed, isFalse);
      expect(find.text('Explore Pro'), findsOneWidget);
      expect(find.textContaining('No payment'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('feature-start-preview')),
      );
      await tester.tap(find.byKey(const Key('feature-start-preview')));
      for (var i = 0; i < 20 && !pro.previewActive; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(pro.previewActive, isTrue);
      expect(pro.isPro, isFalse);
      expect(pro.pending, isFalse);
      expect(find.text('Feature ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      pro.bindLocalPreview(null);
      await tester.pump();
    },
  );

  testWidgets('elapsed preview is not offered again', (tester) async {
    var now = DateTime.now();
    pro.previewClock = () => now;
    await pro.startLocalPreview();
    now = now.add(const Duration(hours: 49));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProFeatureIntro(
              icon: Icons.insights_outlined,
              title: 'See what changed',
              description: 'Compare spending.',
              example: 'Find repeated purchases.',
              freeNote: 'Existing records stay free.',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(pro.previewExpired, isTrue);
    expect(find.byKey(const Key('feature-start-preview')), findsNothing);
    expect(find.text('Explore Pro'), findsOneWidget);
    expect(pro.isPro, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    pro.bindLocalPreview(null);
    await tester.pump();
  });
}
