import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/charts/chart_palette.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets(
    'empty ring is neutral frost in every dark style and subtle in light',
    (tester) async {
      for (final style in AppStyle.values) {
        for (final brightness in Brightness.values) {
          ChartPalette? first;
          for (final accent in [
            const Color(0xffa45cf5),
            const Color(0xffe94b35),
          ]) {
            late ChartPalette palette;
            await tester.pumpWidget(
              MaterialApp(
                theme: appTheme(brightness, style: style, accentColor: accent),
                home: Builder(
                  builder: (context) {
                    palette = ChartPalette.of(context);
                    return const SizedBox();
                  },
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              palette.ringTrack,
              brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: .13)
                  : Colors.black.withValues(alpha: .09),
            );
            if (first != null) {
              expect(palette.ringTrack, first.ringTrack);
              expect(palette.categorical, first.categorical);
            }
            first = palette;
          }
        }
      }
    },
  );
}
