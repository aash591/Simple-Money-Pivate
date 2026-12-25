import 'package:flutter/material.dart';

import '../../state/appearance_controller.dart';
import '../../state/pro_controller.dart';
import '../components/aurora_background_picker.dart';
import '../components/common.dart';
import '../components/glass_surface.dart';
import '../theme/app_theme.dart';

/// The same appearance controller and one-hour style preview as Settings.
/// The one-hour local look sample is distinct from the signed-in 48-hour
/// Pro preview. Neither starts a subscription.
class OnboardingAppearance extends StatefulWidget {
  const OnboardingAppearance({super.key});

  @override
  State<OnboardingAppearance> createState() => _OnboardingAppearanceState();
}

class _OnboardingAppearanceState extends State<OnboardingAppearance> {
  bool _changing = false;
  String? _error;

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
        final preview =
            !unlocked && settings.previewEnd(PreviewLook.style) != null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                'Make it yours',
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Pick a look. You can change it anytime in Settings.',
              style: text.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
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
                          !pro.isPro &&
                          ProController.enforceLimits &&
                          style != AppearanceController.freeStyle,
                      accentColor: settings.accentColor,
                      onTap: _changing
                          ? null
                          : () => _change(() async {
                              if (style == settings.style) return;
                              await settings.setStyle(
                                style,
                                preview:
                                    !pro.featuresUnlocked &&
                                    style != AppearanceController.freeStyle,
                              );
                              // Same behaviour as the original theme picker.
                              if (style == AppStyle.aurora &&
                                  (settings.value != ThemeMode.dark ||
                                      settings.black)) {
                                await settings.setMode(ThemeMode.dark);
                              }
                            }),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (pro.previewActive && !pro.isPro)
              Text(
                'Your 48-hour Pro preview is active. Your appearance choices are saved.',
                style: text.bodySmall?.copyWith(height: 1.35),
              )
            else if (!unlocked)
              Text(
                preview
                    ? 'Trying a Pro look for one hour. Simple returns when the preview ends or you close the app.'
                    : 'Simple is free. Try either Pro look for one hour, without subscribing.',
                style: text.bodySmall?.copyWith(height: 1.35),
              ),
            const SizedBox(height: 14),
            MoneyCard(
              padding: const EdgeInsets.all(6),
              child: Wrap(
                alignment: WrapAlignment.spaceEvenly,
                spacing: 2,
                children: [
                  for (final (mode, label, icon) in const [
                    (
                      ThemeMode.system,
                      'System',
                      Icons.brightness_auto_outlined,
                    ),
                    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
                  ])
                    ChoiceChip(
                      key: ValueKey('onboarding-mode-${mode.name}'),
                      avatar: Icon(icon, size: 16),
                      label: Text(label),
                      selected: settings.value == mode,
                      showCheckmark: false,
                      onSelected: _changing
                          ? null
                          : (_) => _change(() => settings.setMode(mode)),
                    ),
                ],
              ),
            ),
            if (settings.style == AppStyle.aurora) ...[
              const SizedBox(height: 16),
              AuroraBackgroundPicker(settings: settings, onboarding: true),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 22),
            Text(
              'More when you need it',
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Track transactions, accounts and everyday budgets free.',
              style: text.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            const MoneyCard(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Simple Money Pro',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 10),
                  _Benefit(
                    Icons.insights_rounded,
                    'Spending insights and cash-flow forecasts',
                  ),
                  _Benefit(
                    Icons.savings_outlined,
                    'Savings goals and loan repayment planning',
                  ),
                  _Benefit(
                    Icons.description_outlined,
                    'Financial reports and all-device sync',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              pro.isPro
                  ? 'Already included with your Pro plan.'
                  : pro.previewActive
                  ? 'All Pro features are included in your preview. No subscription starts here.'
                  : pro.previewExpired
                  ? 'Your Pro preview has ended. See available Pro plans anytime.'
                  : 'Sign in to try all Pro features for 48 hours. No subscription starts here.',
              style: text.bodySmall?.copyWith(height: 1.35),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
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
    return Semantics(
      button: true,
      selected: selected,
      label: '$label${paid ? ', Pro look' : ''}',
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
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (paid)
                  Text(
                    'Pro',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                if (!paid) Text('Included', style: theme.textTheme.labelSmall),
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
    final brightness = style == AppStyle.aurora
        ? Brightness.dark
        : Theme.of(context).brightness;
    final sample = appTheme(brightness, accentColor: accentColor, style: style);
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: AspectRatio(
        aspectRatio: 1.05,
        child: FittedBox(
          fit: BoxFit.cover,
          child: Theme(
            data: sample,
            child: SizedBox(
              width: 160,
              height: 150,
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
                        const SizedBox(height: 9),
                        MoneyCard(
                          padding: const EdgeInsets.all(12),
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
                              const SizedBox(height: 7),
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
                        const SizedBox(height: 7),
                        Expanded(
                          child: MoneyCard(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (final h in const [
                                  14.0,
                                  25.0,
                                  18.0,
                                  32.0,
                                  22.0,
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
