import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/more/settings/sync/backup_widgets.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Google label is explicit and readable in $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(brightness, style: AppStyle.aurora),
          home: Scaffold(body: GoogleSignInButton(onPressed: () {})),
        ),
      );
      final label = find.text('Sign in with Google');
      expect(label, findsOneWidget);
      final text = tester.widget<Text>(label);
      expect(text.style?.inherit, isFalse);
      expect(
        text.style?.color,
        brightness == Brightness.dark
            ? const Color(0xffe3e3e3)
            : const Color(0xff1f1f1f),
      );
      expect(tester.getSize(label).width, greaterThan(60));
      expect(tester.takeException(), isNull);
    });
  }
}
