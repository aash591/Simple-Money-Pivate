import 'package:flutter/material.dart';

import '../../state/appearance_controller.dart';
import '../../state/pro_controller.dart';
import '../components/aurora_background_picker.dart';
import '../components/common.dart';
import '../components/glass_surface.dart';
import '../components/segmented_pill.dart';
import '../theme/app_theme.dart';
import '../more/settings/theme_screen.dart'
    show AppearanceAccentPalette, ThemeScreen;
import 'onboarding_pro_benefits.dart';

/// The same appearance controller and one-hour style preview as Settings.
/// The one-hour local look sample is distinct from the 48-hour local
/// Pro preview. Neither starts a subscription.
class OnboardingAppearance extends StatefulWidget {
  const OnboardingAppearance({super.key, this.includeProIntroduction = true});
  final bool includeProIntroduction;

  @override
  State<OnboardingAppearance> createState() => _OnboardingAppearanceState();
}

class _OnboardingAppearanceState extends State<OnboardingAppearance> {
  bool _changing = false;
  String? _error;

  String _accentName(Color color) =>
      ThemeScreen.colors.entries
          .where((entry) => entry.value == color)
          .firstOrNull
          ?.key ??
      'Custom';

  Future<void> _change(Future<void> Function() action) async {
    if (_changing) return;
    setState(() {
      _changing = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = 'Could not save this look. Try again in Settings.',
        );
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppearanceScope.of(context);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return ListenableBuilder(
      listenable: ProController.instance,
      builder: (context, _) {
        final pro = ProController.instance;
        final unlocked = pro.featuresUnlocked;
        final preview = !unlocked && settings.nextPreviewEnd != null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            Semantics(
              header: true,
              child: Text(
                'Make it yours',
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Pick a look. Change it anytime in Settings.',
              style: text.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final style in const [
                  AppStyle.simple,
                  AppStyle.glassy,
                  AppStyle.aurora,
                ]) ...[
                  if (style != AppStyle.simple) const SizedBox(width: 8),
                  Expanded(
                    child: _LookTile(
                      style: style,
                      selected: settings.style == style,
                      paid:
                          !unlocked &&
                          pro.featureLimitsEnabled &&
                          style != AppearanceController.freeStyle,
                      accentColor: settings.accentColor,
                      onTap: _changing
                          ? null
                          : () => _change(
                              () => settings.chooseStyle(
                                style,
                                currentBrightness: theme.brightness,
                              ),
                            ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            if (pro.previewActive && !pro.isPro)
              Text(
                'Pro preview active. Your choices are saved.',
                style: text.bodySmall?.copyWith(height: 1.35),
              )
            else if (!unlocked)
              Text(
                preview
                    ? 'Trying a Pro look for one hour. Simple returns afterward.'
                    : 'Simple is free. Try Pro styles for one hour.',
                style: text.bodySmall?.copyWith(height: 1.35),
              ),
            const SizedBox(height: 12),
            SectionTitle('Mode'),
            const SizedBox(height: 6),
            SizedBox(
              height: 44,
              child: SegmentedPill<ThemeMode>(
                segments: const [
                  PillSegment(ThemeMode.system, 'System'),
                  PillSegment(ThemeMode.light, 'Light'),
                  PillSegment(ThemeMode.dark, 'Dark'),
                ],
                value: settings.value,
                onChanged: _changing
                    ? null
                    : (mode) => _change(() => settings.setMode(mode)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: SectionTitle('Accent color')),
                Text(
                  _accentName(settings.accentColor),
                  style: text.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            AppearanceAccentPalette(settings: settings, compact: true),
            if (settings.style == AppStyle.aurora) ...[
              const SizedBox(height: 12),
              AuroraBackgroundPicker(settings: settings, onboarding: true),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            if (widget.includeProIntroduction) ...[
              const SizedBox(height: 22),
              const OnboardingProBenefits(),
              const SizedBox(height: 10),
              Text(
                pro.isPro
                    ? 'Already included with your Pro plan.'
                    : pro.previewActive
                    ? 'Premium tools on this device are included in your preview. Sync preview is separate. No subscription starts here.'
                    : pro.previewExpired
                    ? 'Your Pro preview has ended. See available Pro plans anytime.'
                    : 'Explore Pro anytime. No subscription starts here.',
                style: text.bodySmall?.copyWith(height: 1.35),
              ),
            ],
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

class _LookTile extends StatelessWidget {
  const _LookTile({
    required this.style,
    required this.selected,
    required this.paid,
    required this.accentColor,
    required this.onTap,
  });
  final AppStyle style;
  final bool selected, paid;
  final Color accentColor;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = switch (style) {
      AppStyle.simple => 'Simple',
      AppStyle.glassy => 'Glassy',
      AppStyle.aurora => 'Aurora',
    };
    final description = switch (style) {
      AppStyle.simple => 'Clean',
      AppStyle.glassy => 'Frosted',
      AppStyle.aurora => 'Glow / photo',
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $description${paid ? ', Pro look' : ''}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('onboarding-look-${style.name}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
                width: 1.5,
              ),
            ),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: _LookMiniature(style: style, accentColor: accentColor),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (selected) ...[
                      Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 3),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  paid
                      ? '${style == AppStyle.aurora ? 'Glow' : description} · Pro'
                      : description,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: paid ? theme.colorScheme.primary : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A miniature of the actual app surface regardless of the currently selected
/// look. Real palette, real page backdrop, and real MoneyCard; the bars and
/// chart are illustrative rather than pretend financial data.
class _LookMiniature extends StatelessWidget {
  const _LookMiniature({required this.style, required this.accentColor});
  final AppStyle style;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final brightness = style == AppStyle.aurora || style == AppStyle.glassy
        ? Brightness.dark
        : Theme.of(context).brightness;
    final sample = appTheme(brightness, accentColor: accentColor, style: style);
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: AspectRatio(
        aspectRatio: 1.6,
        child: FittedBox(
          fit: BoxFit.cover,
          child: Theme(
            data: sample,
            child: SizedBox(
              width: 160,
              height: 100,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const GlassBackdrop(miniature: true),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 52,
                            height: 7,
                            decoration: BoxDecoration(
                              color: sample.colorScheme.onSurface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        MoneyCard(
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 34,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: sample.colorScheme.onSurfaceVariant,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 70,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: sample.colorScheme.onSurface,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: MoneyCard(
                            padding: const EdgeInsets.all(3),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (final h in const [
                                  7.0,
                                  12.0,
                                  9.0,
                                  16.0,
                                  11.0,
                                ]) ...[
                                  Expanded(
                                    child: Container(
                                      height: h,
                                      decoration: BoxDecoration(
                                        color: accentColor,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                              ],
                            ),
                          ),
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
    );
  }
}
