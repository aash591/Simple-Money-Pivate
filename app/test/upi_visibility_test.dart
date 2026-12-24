import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/state/upi_settings.dart';

void main() {
  testWidgets('only native Android exposes UPI controls even when enabled', (
    tester,
  ) async {
    final settings = UpiSettings(region: 'IN');
    addTearDown(settings.dispose);
    expect(settings.enabled, isTrue);
    await tester.pumpWidget(
      UpiSettingsScope(settings: settings, child: const SizedBox()),
    );
    final context = tester.element(find.byType(SizedBox));
    final visible = UpiSettingsScope.maybeOf(context);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      expect(visible, same(settings));
    } else {
      expect(visible, isNull);
    }
  }, variant: TargetPlatformVariant.mobile());
}
