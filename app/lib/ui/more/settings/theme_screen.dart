import 'package:flutter/material.dart';

import '../../components/aurora_background_picker.dart';

import '../../../state/appearance_controller.dart';
import '../../../state/pro_controller.dart';
import '../../components/action_buttons.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/menu_list.dart';
import '../../theme/app_theme.dart';
import '../pro/appearance_access.dart';

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key});

  /// The first row: free and permanent.
  static const freeColors = <String, Color>{
    'Purple': accent,
    'Blue': Color(0xff087cff),
    'Pink': Color(0xffce397e),
    'Red': Color(0xffd63e42),
  };

  /// The second row, with Pro; the colour picker ends it.
  static const proColors = <String, Color>{
    'Orange': Color(0xffc46514),
    'Green': Color(0xff16834c),
    'Teal': Color(0xff008580),
  };

  static const colors = {...freeColors, ...proColors};

  @override
  Widget build(BuildContext context) {
    final settings = AppearanceScope.of(context);
    return FeaturePage(
      title: 'Theme',
      child: ListenableBuilder(
        listenable: ProController.instance,
        builder: (context, _) {
          final pro = ProController.instance;
          final showBadge =
              !ProController.instance.isPro &&
              ProController.instance.featureLimitsEnabled;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 32),
            children: [
              if (pro.previewActive && !pro.isPro)
                _PreviewNotice(remaining: pro.previewRemaining),
              const _SectionHeader('Style', ''),
              MenuGroup(
                children: [
                  for (final style in AppStyle.values)
                    Semantics(
                      selected: settings.style == style,
                      button: true,
                      child: MenuRow(
                        icon: switch (style) {
                          AppStyle.glassy => Icons.blur_on_rounded,
                          AppStyle.simple => Icons.layers_outlined,
                          AppStyle.aurora => Icons.auto_awesome_outlined,
                        },
                        title: switch (style) {
                          AppStyle.glassy => 'Glassy',
                          AppStyle.simple => 'Simple',
                          AppStyle.aurora => 'Aurora Glass',
                        },
                        subtitle: switch (style) {
                          AppStyle.glassy =>
                            'Subtle frost and translucent surfaces',
                          AppStyle.simple => 'Solid surfaces and clean details',
                          AppStyle.aurora =>
                            'Luminous edges and pools of your accent color',
                        },
                        proBadge:
                            showBadge &&
                            style != AppearanceController.freeStyle,
                        onTap: () => _pickStyle(context, settings, style),
                        trailing: Icon(
                          settings.style == style
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: settings.style == style
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              if (settings.style == AppStyle.aurora) ...[
                const SizedBox(height: appCardGap),
                AuroraBackgroundPicker(settings: settings),
              ],
              const SizedBox(height: appCardGap),
              const _SectionHeader('Theme', ''),
              MenuGroup(
                children: [
                  for (final choice in _ThemeChoice.values)
                    _ModeRow(choice: choice, settings: settings),
                ],
              ),
              const SizedBox(height: appCardGap),
              const _SectionHeader(
                'Accent color',
                'Make SimpleMoney yours. Purple is the default.',
              ),
              AppearanceAccentPalette(settings: settings),
            ],
          );
        },
      ),
    );
  }

  static Future<void> _pickStyle(
    BuildContext context,
    AppearanceController settings,
    AppStyle style,
  ) async {
    final brightness = Theme.of(context).brightness;
    if (!await ensureAppearanceAccess(
          context,
          free: style == AppearanceController.freeStyle,
        ) ||
        !context.mounted)
      return;
    await settings.chooseStyle(style, currentBrightness: brightness);
  }

  /// A colour from either row. The first row (and Purple, the default) is
  /// free; the rest use the shared 48-hour Pro preview.
  static Future<void> _pickColor(
    BuildContext context,
    AppearanceController settings,
    Color color,
  ) async {
    if (settings.accentColor == color) return;
    final free = freeColors.containsValue(color);
    if (!await ensureAppearanceAccess(context, free: free) || !context.mounted)
      return;
    await settings.setAccent(color);
  }

  static Future<void> _pickCustom(
    BuildContext context,
    AppearanceController settings,
  ) async {
    final initial = settings.accentColor;
    final session = settings.beginAccentPreview();
    Color? picked;
    try {
      picked = await showAdaptiveSheet<Color>(
        context,
        liveBackdrop: true,
        builder: (_) => _AccentPicker(
          initial: initial,
          onPreview: (color) => settings.previewAccent(session, color),
        ),
      );
    } finally {
      // Cancel, drag, back, barrier dismiss, or an interrupted route all
      // restore the saved color. Only an explicitly accepted result saves.
      settings.endAccentPreview(session);
    }
    if (picked == null || !context.mounted) return;
    await _pickColor(context, settings, picked);
  }
}

/// The exact same permanent and Pro accent choices in onboarding and Settings.
class AppearanceAccentPalette extends StatelessWidget {
  const AppearanceAccentPalette({super.key, required this.settings});
  final AppearanceController settings;

  @override
  Widget build(BuildContext context) {
    final showBadge =
        !ProController.instance.isPro &&
        ProController.instance.featureLimitsEnabled;
    return MoneyCard(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final entry in ThemeScreen.freeColors.entries)
                _AccentSwatch(
                  name: entry.key,
                  color: entry.value,
                  selected: settings.accentColor == entry.value,
                  onTap: () =>
                      ThemeScreen._pickColor(context, settings, entry.value),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final entry in ThemeScreen.proColors.entries)
                _AccentSwatch(
                  name: entry.key,
                  color: entry.value,
                  pro: showBadge,
                  selected: settings.accentColor == entry.value,
                  onTap: () =>
                      ThemeScreen._pickColor(context, settings, entry.value),
                ),
              _PaletteSwatch(
                locked: showBadge,
                custom: ThemeScreen.colors.containsValue(settings.accentColor)
                    ? null
                    : settings.accentColor,
                onTap: () => ThemeScreen._pickCustom(context, settings),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// While a Pro look is being tried: what it is, how long is left, and the
/// way to keep it.
class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice({required this.remaining});
  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = remaining;
    final minutes = left.inMinutes + (left.inSeconds % 60 > 0 ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: appCardGap),
      child: MoneyCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Icon(Icons.timer_outlined, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Your Pro preview includes these looks. ${minutes < 60 ? '$minutes min' : '${(minutes / 60).ceil()} h'} left.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    ),
  );
}

/// What the Theme list offers: the three modes, and dark with true-black
/// cards, which is dark mode plus [AppearanceController.black].
enum _ThemeChoice {
  system(ThemeMode.system, false),
  light(ThemeMode.light, false),
  dark(ThemeMode.dark, false),
  black(ThemeMode.dark, true);

  const _ThemeChoice(this.mode, this.blackStyle);
  final ThemeMode mode;
  final bool blackStyle;

  bool selectedIn(AppearanceController settings) =>
      settings.value == mode &&
      (mode != ThemeMode.dark || settings.black == blackStyle);

  (String, String, IconData) get details => switch (this) {
    system => (
      'Use device setting',
      'Match your system theme',
      Icons.brightness_auto_rounded,
    ),
    light => ('Light', 'Always bright', Icons.light_mode_rounded),
    dark => ('Dark', 'Always dim', Icons.dark_mode_rounded),
    black => (
      'Black',
      'True black, easy on OLED screens',
      Icons.nightlight_rounded,
    ),
  };
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({required this.choice, required this.settings});
  final _ThemeChoice choice;
  final AppearanceController settings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = choice.selectedIn(settings);
    final (label, description, icon) = choice.details;
    return Semantics(
      button: true,
      selected: selected,
      child: MenuRow(
        icon: icon,
        title: label,
        subtitle: description,
        onTap: () => settings.setMode(choice.mode, black: choice.blackStyle),
        trailing: Icon(
          selected ? Icons.check_circle_rounded : Icons.circle_outlined,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A round swatch; the ring sits outside it, so selection reads at a glance
/// without hiding the colour behind a tick.
class _Ring extends StatelessWidget {
  const _Ring({
    required this.color,
    required this.selected,
    required this.child,
    this.fill,
  });
  final Color color;
  final bool selected;
  final Widget? child;

  /// Paints the swatch instead of [color], e.g. a rainbow.
  final Gradient? fill;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    width: 54,
    height: 54,
    padding: EdgeInsets.all(selected ? 4 : 0),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? color : Colors.transparent,
        width: 2,
      ),
    ),
    child: Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill == null ? color : null,
        gradient: fill,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: .35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    ),
  );
}

/// A small lock in a swatch's corner, for a Pro colour.
/// A small "PRO" tag on the corner of a Pro look.
class _ProBadge extends StatelessWidget {
  const _ProBadge();

  @override
  Widget build(BuildContext context) => const Positioned(
    right: -6,
    bottom: -4,
    child: IgnorePointer(child: MenuProBadge()),
  );
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
    this.pro = false,
  });
  final String name;
  final Color color;
  final bool selected, pro;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '$name accent',
    child: Tooltip(
      message: name,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _Ring(
              color: color,
              selected: selected,
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 22,
                    )
                  : null,
            ),
            if (pro) const _ProBadge(),
          ],
        ),
      ),
    ),
  );
}

/// The last swatch: a rainbow that opens the colour picker, or the colour
/// picked there.
class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({
    required this.locked,
    required this.custom,
    required this.onTap,
  });
  final bool locked;

  /// The accent when it was picked here rather than from a swatch.
  final Color? custom;
  final VoidCallback onTap;

  static const rainbow = SweepGradient(
    colors: [
      Color(0xffe53935),
      Color(0xfffb8c00),
      Color(0xfffdd835),
      Color(0xff43a047),
      Color(0xff00acc1),
      Color(0xff1e88e5),
      Color(0xff8e24aa),
      Color(0xffe53935),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final custom = this.custom;
    return Semantics(
      button: true,
      selected: custom != null,
      label: locked ? 'Your own color, Pro' : 'Your own color',
      child: Tooltip(
        message: 'Your own color',
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _Ring(
                color: custom ?? const Color(0xff8e24aa),
                selected: custom != null,
                fill: custom == null ? rainbow : null,
                child: Icon(
                  custom == null ? Icons.palette_rounded : Icons.check_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              if (locked) const _ProBadge(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Any hue, at a strength that stays readable as an accent: white text
/// reads on it, and it shows on both light and dark backgrounds. So no
/// black, white or greys.
class _AccentPicker extends StatefulWidget {
  const _AccentPicker({required this.initial, required this.onPreview});
  final Color initial;
  final ValueChanged<Color> onPreview;

  @override
  State<_AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends State<_AccentPicker> {
  static const _saturation = .72;
  static const _lightest = .52, _darkest = .36;

  late double _hue = HSLColor.fromColor(widget.initial).hue;
  late double _shade =
      ((HSLColor.fromColor(widget.initial).lightness - _darkest) /
              (_lightest - _darkest))
          .clamp(0.0, 1.0);

  Color _at(double hue, double shade) => HSLColor.fromAHSL(
    1,
    hue,
    _saturation,
    _darkest + (_lightest - _darkest) * shade,
  ).toColor();

  Color get _color => _at(_hue, _shade);

  void _change(VoidCallback change) {
    setState(change);
    widget.onPreview(_color);
  }

  Widget _track(List<Color> colors, double value, ValueChanged<double> set) =>
      SizedBox(
        height: 40,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                gradient: LinearGradient(colors: colors),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 0,
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbColor: Colors.white,
                overlayColor: _color.withValues(alpha: .15),
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 11,
                  elevation: 3,
                ),
              ),
              child: Slider(value: value, onChanged: set),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SheetPage(
      header: const SheetHeader('Your own color'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _color,
                boxShadow: [
                  BoxShadow(
                    color: _color.withValues(alpha: .4),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 34,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Color', style: text.labelLarge),
          _track(
            [for (var h = 0; h <= 360; h += 30) _at(h.toDouble(), _shade)],
            _hue / 360,
            (v) => _change(() => _hue = v * 360),
          ),
          Text('Shade', style: text.labelLarge),
          _track(
            [_at(_hue, 0), _at(_hue, 1)],
            _shade,
            (v) => _change(() => _shade = v),
          ),
          const SizedBox(height: 4),
          Text(
            'Only shades that stay easy to read, in light and dark.',
            style: text.bodySmall,
          ),
        ],
      ),
      actions: ActionButtonBar(
        secondaryLabel: 'Cancel',
        onSecondary: () => Navigator.pop(context),
        primaryLabel: 'Use this color',
        onPrimary: () => Navigator.pop(context, _color),
      ),
    );
  }
}
