import 'package:simple_money/ui/components/app_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/ui/components/menu_list.dart';
import 'package:simple_money/state/vibration_settings.dart';
import 'package:simple_money/ui/more/settings/settings_screen.dart';
import 'package:simple_money/ui/components/number_keypad.dart';

void main() {
  final feedback = <Object?>[];
  const haptics = MethodChannel('simple_money/haptics');
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await VibrationSettings.instance.restore();
    feedback.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(haptics, (call) async {
          feedback.add(call.method);
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            feedback.add(call.arguments);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(haptics, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('fresh install enables haptics; a saved off choice stays off', () async {
    final settings = VibrationSettings.instance;
    expect(VibrationSettings.defaultEnabled, isTrue);
    final originalPrefs = await SharedPreferences.getInstance();
    expect(originalPrefs.containsKey(VibrationSettings.preferenceKey), isFalse);
    expect(settings.enabled, isTrue);
    await settings.setEnabled(false);
    expect(originalPrefs.getBool(VibrationSettings.preferenceKey), isFalse);
    await settings.restore();
    expect(settings.enabled, isFalse);
    // Simulate a new install without a saved haptic preference.
    SharedPreferences.setMockInitialValues({});
    await settings.restore();
    expect(settings.enabled, isTrue);
  });

  testWidgets('Vibrations default on, toggle persists and gates feedback', (
    tester,
  ) async {
    expect(VibrationSettings.instance.enabled, isTrue);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.text('Vibrations'), findsOneWidget);
    // Settings has more than one switch now: the one in the Vibrations row.
    final vibrations = find.descendant(
      of: find.widgetWithText(MenuSwitchRow, 'Vibrations'),
      matching: find.byType(AppToggle),
    );
    await tester.tap(vibrations);
    await tester.pumpAndSettle();
    expect(tester.widget<AppToggle>(vibrations).value, isFalse);
    await VibrationSettings.instance.restore();
    expect(VibrationSettings.instance.enabled, isFalse);
    await VibrationSettings.selectionClick();
    await VibrationSettings.lightImpact();
    await VibrationSettings.softTick();
    expect(feedback, isEmpty);
    await tester.tap(vibrations);
    await tester.pumpAndSettle();
    await VibrationSettings.selectionClick();
    expect(feedback, ['selection']);
  });

  test('semantic effects are distinct and respect the app switch', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    Future<void> exercise() async {
      await VibrationSettings.softTick();
      await VibrationSettings.selectionClick();
      await VibrationSettings.sliderTick();
      await VibrationSettings.toggle(true);
      await VibrationSettings.toggle(false);
      await VibrationSettings.lightImpact();
      await VibrationSettings.pickup();
      await VibrationSettings.confirm();
      await VibrationSettings.reject();
    }

    await exercise();
    expect(feedback, [
      'softTick',
      'selection',
      'sliderTick',
      'toggleOn',
      'toggleOff',
      'impact',
      'pickup',
      'confirm',
      'reject',
    ]);
    feedback.clear();
    await VibrationSettings.instance.setEnabled(false);
    await exercise();
    expect(feedback, isEmpty);
  });

  testWidgets('shared toggle and row emit exactly one directional effect', (
    tester,
  ) async {
    bool value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MenuSwitchRow(
              icon: Icons.tune,
              title: 'Test switch',
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(AppToggle));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    await tester.tap(find.text('Test switch'));
    await tester.pumpAndSettle();
    expect(value, isFalse);
    expect(feedback, ['toggleOn', 'toggleOff']);
  });

  testWidgets('dim slider ticks on a changed detent, not repaint or sync', (
    tester,
  ) async {
    var value = .5;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Center(
                child: SizedBox(
                  width: 280,
                  child: AppDimSlider(
                    value: value,
                    divisions: 10,
                    onChanged: (next) => setState(() => value = next),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.right - 24, rect.center.dy));
    await tester.pumpAndSettle();
    expect(value, 1);
    expect(feedback, ['sliderTick']);
    update(() => value = .3);
    await tester.pumpAndSettle();
    expect(feedback, ['sliderTick']);
    await VibrationSettings.instance.setEnabled(false);
    await tester.tapAt(Offset(rect.left + 24, rect.center.dy));
    await tester.pumpAndSettle();
    expect(value, 0);
    expect(feedback, ['sliderTick']);
  });

  testWidgets('keypad ticks once, disabled decimal stays silent', (
    tester,
  ) async {
    var digits = '';
    var cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumberKeypad(
            onDigit: (digit) => digits += digit,
            onDecimalPoint: () {},
            onBackspace: () {},
            onClear: () => cleared = true,
            decimalEnabled: false,
          ),
        ),
      ),
    );
    await tester.tap(find.text('1'));
    await tester.tap(find.text('.'));
    await tester.pump();
    expect(digits, '1');
    expect(feedback, ['softTick']);
    await tester.longPress(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(cleared, isTrue);
    expect(feedback.last, 'softTick');
    expect(feedback.length, 2);
    await VibrationSettings.instance.setEnabled(false);
    feedback.clear();
    await tester.tap(find.text('2'));
    await tester.longPress(find.byIcon(Icons.backspace_outlined));
    expect(digits, '12');
    expect(feedback, isEmpty);
  });
}
