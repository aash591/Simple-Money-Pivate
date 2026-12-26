import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/device_performance.dart';
import 'package:simple_money/ui/components/frosted_modal_surface.dart';
import 'package:simple_money/ui/components/glass_blur.dart';
import 'package:simple_money/ui/welcome/onboarding_appearance.dart';
import 'package:simple_money/data/repositories/budget_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/domain/budget.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/state/budget_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/ui/budgets/set_budget_screen.dart';
import 'package:simple_money/ui/components/glass_button.dart';
import 'package:simple_money/ui/components/number_keypad.dart';
import 'package:simple_money/ui/more/settings/theme_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final pro = ProController.instance;
  final asyncPrefs = SharedPreferencesAsyncPlatform.instance;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    pro.bindLocalPreview(null);
    ProController.enforceLimits = true;
  });
  tearDown(() {
    pro.subscribed = false;
    pro.bindLocalPreview(null);
    pro.previewClock = DateTime.now;
    SharedPreferencesAsyncPlatform.instance = asyncPrefs;
    ProController.enforceLimits = true;
  });

  group('Budgets without Pro', () {
    late AppDatabase db;
    late BudgetStore budgets;
    late CategoryStore categories;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      budgets = BudgetStore(BudgetRepository(db));
      categories = CategoryStore(CategoryRepository(db));
      await categories.load();
    });
    tearDown(() => db.close());

    Future<void> addOne(WidgetTester tester, int existing) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final expense = categories.categories
          .where((c) => c.type == CategoryType.expense && c.parentId == null)
          .first;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: SetBudgetScreen(
            budgetStore: budgets,
            categoryStore: categories,
            month: DateTime(2026, 11),
            currency: 'INR',
            digits: 2,
            budgets: BudgetMonth(
              budgets: [
                for (var i = 0; i < existing; i++)
                  BudgetLine(
                    id: i + 100,
                    categoryIds: [-i],
                    limit: 1,
                    spent: 0,
                  ),
              ],
            ),
            initialCategoryIds: {expense.id},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final digit in '500'.split('')) {
        await tester.tap(
          find.descendant(
            of: find.byType(NumberKeypad),
            matching: find.text(digit),
          ),
        );
      }
      await tester.pump();
      await tester.tap(find.widgetWithText(GlassButton, 'Set budget'));
      await tester.pumpAndSettle();
    }

    testWidgets('the first budget is free', (tester) async {
      await addOne(tester, 0);
      expect(find.textContaining('short ad'), findsNothing);
      expect(find.textContaining('free limit'), findsNothing);
    });

    testWidgets('the seventh free budget saves without interruptions', (
      tester,
    ) async {
      await addOne(tester, 6);
      expect(find.textContaining('short ad'), findsNothing);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      final saved = (await tester.runAsync(
        () => budgets.loadMonth(DateTime(2026, 11), 'INR', 2),
      ))!;
      expect(saved.budgets, hasLength(1));
    });

    testWidgets('past seven, Pro is needed', (tester) async {
      await addOne(tester, 7);
      expect(find.text('7 budgets is the free limit'), findsOneWidget);
      expect(find.text('See Pro'), findsOneWidget);
    });

    testWidgets('with the limits off, everyone adds freely', (tester) async {
      ProController.enforceLimits = false;
      await addOne(tester, 9);
      expect(find.textContaining('short ad'), findsNothing);
      expect(find.textContaining('free limit'), findsNothing);
    });

    testWidgets('Pro adds as many as it likes, with no ad', (tester) async {
      pro.subscribed = true;
      await addOne(tester, 9);
      expect(find.textContaining('short ad'), findsNothing);
      expect(find.textContaining('free limit'), findsNothing);
    });
  });

  group('Accent colors', () {
    Future<AppearanceController> open(
      WidgetTester tester, {
      bool onboarding = false,
      AppStyle style = AppStyle.simple,
    }) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final settings = AppearanceController();
      addTearDown(settings.dispose);
      await settings.setStyle(style);
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: settings,
          builder: (context, mode, _) => MaterialApp(
            theme: appTheme(
              Brightness.light,
              accentColor: settings.accentColor,
              style: settings.style,
            ),
            darkTheme: appTheme(
              Brightness.dark,
              accentColor: settings.accentColor,
              style: settings.style,
            ),
            themeMode: mode,
            themeAnimationDuration: settings.isPreviewingAccent
                ? Duration.zero
                : kThemeAnimationDuration,
            builder: (context, child) =>
                AppearanceScope(controller: settings, child: child!),
            home: onboarding
                ? const Scaffold(
                    body: SingleChildScrollView(
                      child: OnboardingAppearance(
                        includeProIntroduction: false,
                      ),
                    ),
                  )
                : const ThemeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return settings;
    }

    testWidgets(
      'accent choices share the 48-hour local preview, with no reset',
      (tester) async {
        final settings = await open(tester);
        await tester.tap(find.byTooltip('Pink'));
        await tester.pumpAndSettle();
        expect(settings.accentColor, ThemeScreen.colors['Pink']);
        expect(pro.previewUsed, isFalse);

        var now = DateTime.now();
        pro.previewClock = () => now;
        await tester.tap(find.byTooltip('Teal'));
        await tester.pumpAndSettle();
        expect(find.text('Start preview'), findsOneWidget);
        await tester.tap(find.text('Start preview'));
        for (
          var i = 0;
          i < 30 && settings.accentColor != ThemeScreen.colors['Teal'];
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(settings.accentColor, ThemeScreen.colors['Teal']);
        expect(pro.previewActive, isTrue);
        final end = pro.previewEndsAt;
        now = now.add(const Duration(hours: 2));
        await pro.restoreLocalPreview();
        await settings.restore();
        await tester.pumpAndSettle();
        expect(settings.accentColor, ThemeScreen.colors['Teal']);
        expect(pro.previewEndsAt, end);
        await tester.tap(find.byTooltip('Orange'));
        await tester.pumpAndSettle();
        expect(settings.accentColor, ThemeScreen.colors['Orange']);
        expect(pro.previewEndsAt, end);
        now = now.add(const Duration(hours: 47));
        await pro.restoreLocalPreview();
        await settings.restore();
        await tester.pumpAndSettle();
        expect(pro.previewExpired, isTrue);
        expect(settings.accentColor, ThemeScreen.colors['Pink']);
        await tester.tap(find.byTooltip('Teal'));
        await tester.pumpAndSettle();
        expect(find.text('Your Pro preview has ended'), findsOneWidget);
        expect(find.text('Start preview'), findsNothing);
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(settings.accentColor, ThemeScreen.colors['Pink']);
        pro.bindLocalPreview(null);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('with the limits off, every color is open', (tester) async {
      ProController.enforceLimits = false;
      await open(tester);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      await tester.tap(find.byTooltip('Teal'));
      await tester.pumpAndSettle();
      expect(find.text('A Pro color'), findsNothing);
    });

    for (final onboarding in [false, true]) {
      testWidgets(
        'custom hue follows the finger and rolls back: onboarding=$onboarding',
        (tester) async {
          pro.subscribed = true;
          final settings = await open(
            tester,
            onboarding: onboarding,
            style: AppStyle.aurora,
          );
          await settings.setAccent(ThemeScreen.freeColors['Blue']!);
          await tester.pumpAndSettle();
          final prefs = await SharedPreferences.getInstance();
          final original = settings.accentColor;
          final previousLowEnd = DevicePerformance.lowEnd;
          DevicePerformance.lowEnd = true;
          addTearDown(() => DevicePerformance.lowEnd = previousLowEnd);

          Future<void> dragHue() async {
            await tester.ensureVisible(find.byTooltip('Your own color'));
            await tester.tap(find.byTooltip('Your own color'));
            await tester.pumpAndSettle();
            final sheet = find.byType(FrostedModalSurface);
            expect(
              tester.widget<FrostedModalSurface>(sheet).liveBackdrop,
              isTrue,
            );
            expect(
              find.descendant(of: sheet, matching: find.byType(ScreenFrost)),
              findsNothing,
            );
            expect(
              find.descendant(of: sheet, matching: find.byType(BackdropFilter)),
              findsWidgets,
            );
            final slider = find.byType(Slider).first;
            final gesture = await tester.startGesture(tester.getCenter(slider));
            await gesture.moveBy(const Offset(-90, 0));
            await tester.pump();
            final shown = settings.accentColor;
            expect(shown, isNot(original));
            expect(settings.isPreviewingAccent, isTrue);
            expect(
              Theme.of(tester.element(find.byType(AppearanceAccentPalette)))
                  .colorScheme
                  .primary,
              shown,
            );
            expect(
              Theme.of(tester.element(find.text('Use this color')))
                  .colorScheme
                  .primary,
              shown,
            );
            expect(prefs.getInt('accent_color'), original.toARGB32());
            expect(pro.previewUsed, isFalse);
            await gesture.up();
            await tester.pumpAndSettle();
            final shade = find.byType(Slider).last;
            await tester.tapAt(tester.getCenter(shade) + const Offset(-55, 0));
            await tester.pump();
            expect(settings.accentColor, isNot(shown));
            expect(prefs.getInt('accent_color'), original.toARGB32());
          }

          await dragHue();
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(settings.accentColor, original);
          expect(settings.isPreviewingAccent, isFalse);

          await dragHue();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(settings.accentColor, original);
          expect(prefs.getInt('accent_color'), original.toARGB32());

          await dragHue();
          final accepted = settings.accentColor;
          await tester.tap(find.text('Use this color'));
          await tester.pumpAndSettle();
          expect(settings.accentColor, accepted);
          expect(settings.isPreviewingAccent, isFalse);
          expect(prefs.getInt('accent_color'), accepted.toARGB32());
          expect(pro.previewUsed, isFalse);
        },
      );
    }

    testWidgets('cancelled free custom-color preview never starts a trial', (
      tester,
    ) async {
      final settings = await open(tester);
      final original = settings.accentColor;
      await tester.tap(find.byTooltip('Your own color'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).first, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(settings.accentColor, isNot(original));
      expect(pro.previewUsed, isFalse);
      await tester.tap(find.text('Use this color'));
      await tester.pumpAndSettle();
      expect(find.text('Start preview'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(settings.accentColor, original);
      expect(settings.isPreviewingAccent, isFalse);
      expect(pro.previewUsed, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('accent_color'), isFalse);
    });

    testWidgets('with Pro the picker offers any readable shade', (
      tester,
    ) async {
      pro.subscribed = true;
      final settings = await open(tester);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      await tester.tap(find.byTooltip('Your own color'));
      await tester.pumpAndSettle();
      expect(find.text('Use this color'), findsOneWidget);
      await tester.tap(find.text('Use this color'));
      await tester.pumpAndSettle();
      final hsl = HSLColor.fromColor(settings.accentColor);
      // Never black, white or grey.
      expect(hsl.saturation, greaterThan(.6));
      expect(hsl.lightness, inInclusiveRange(.34, .54));
    });
  });
}
