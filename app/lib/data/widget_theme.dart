import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/appearance_controller.dart';
import '../ui/theme/app_theme.dart';
import '../ui/theme/legible_color.dart';

/// The colours one home screen widget is painted with, taken from the app's
/// own theme so widgets look like its cards.
@immutable
class WidgetColors {
  const WidgetColors({
    required this.surface,
    required this.text,
    required this.subtle,
    required this.accent,
    required this.soft,
    required this.accentText,
    required this.rim,
  });

  /// [WidgetColors.of] the app theme with this look. Remembered: a theme costs
  /// far too much to build for every preview each time Home redraws.
  factory WidgetColors.forLook(
    Brightness brightness, {
    required Color accentColor,
    required bool black,
    required AppStyle style,
  }) => _looks.putIfAbsent(
    (brightness, accentColor, black, style),
    () => WidgetColors.of(
      appTheme(
        brightness,
        accentColor: accentColor,
        black: black,
        style: style,
      ),
    ),
  );
  static final _looks = <(Brightness, Color, bool, AppStyle), WidgetColors>{};

  factory WidgetColors.of(ThemeData theme) {
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final border = theme.extension<AppChrome>()?.cardBorder;
    return WidgetColors(
      surface: colors.surface,
      text: colors.onSurface,
      subtle: colors.onSurfaceVariant,
      accent: colors.primary,
      soft: Color.alphaBlend(
        colors.primary.withValues(alpha: dark ? .2 : .12),
        colors.surface,
      ),
      accentText: legibleOn(colors.primary, colors.surface),
      // Opaque, as the native side tints with solid colours.
      rim: Color.alphaBlend(
        border ??
            (dark
                ? Colors.white.withValues(alpha: .09)
                : colors.onSurface.withValues(alpha: .07)),
        colors.surface,
      ),
    );
  }

  final Color surface, text, subtle, rim;

  /// The one touch of colour: a spending widget's mark.
  final Color accent;

  /// Behind a button widget's icon, which is drawn in [accentText].
  final Color soft, accentText;

  Map<String, int> toMap(String prefix) => {
    '${prefix}surface': surface.toARGB32(),
    '${prefix}text': text.toARGB32(),
    '${prefix}subtle': subtle.toARGB32(),
    '${prefix}accent': accent.toARGB32(),
    '${prefix}soft': soft.toARGB32(),
    '${prefix}accentText': accentText.toARGB32(),
    '${prefix}rim': rim.toARGB32(),
  };
}

/// The saved look for both of the phone's light and dark modes, as the
/// native side takes it. Widgets sit on the home screen, so they follow the
/// phone's mode whatever the app is set to; the black theme, when picked, is
/// their dark one. A Pro look being tried for an hour is never saved, so
/// never shows here.
Map<String, int> savedWidgetTheme(SharedPreferences prefs) {
  final look = AppearanceController.savedLook(prefs);
  WidgetColors colors(Brightness brightness) => WidgetColors.forLook(
    brightness,
    accentColor: look.accent ?? accent,
    black: look.black,
    style: look.style,
  );
  return {
    ...colors(Brightness.light).toMap('day_'),
    ...colors(Brightness.dark).toMap('night_'),
  };
}
