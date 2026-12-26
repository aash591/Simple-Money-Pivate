import 'package:flutter/material.dart';

import '../../../state/pro_controller.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import 'pro_screen.dart';

/// Only shown after a user deliberately opens an optional feature. Explain the
/// result before offering an explicitly activated, non-renewing local preview.
class ProFeatureIntro extends StatelessWidget {
  const ProFeatureIntro({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.example,
    required this.freeNote,
    this.readinessNote,
  });

  final IconData icon;
  final String title, description, example, freeNote;
  final String? readinessNote;

  Future<void> _start(BuildContext context) async {
    final pro = ProController.instance;
    final active = await pro.startLocalPreview();
    if (!context.mounted) return;
    if (!active) {
      showAppToast(
        context,
        pro.localPreviewError ?? 'Could not start preview.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pro = ProController.instance;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) => MoneyCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: colors.primary, size: 28),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
              ],
            ),
            const SizedBox(height: 10),
            Text(description, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('For example', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 5),
                  Text(example, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(freeNote, style: theme.textTheme.bodySmall),
            if (readinessNote != null) ...[
              const SizedBox(height: 8),
              Text(readinessNote!, style: theme.textTheme.bodyMedium),
            ],
            if (!pro.previewUsed && !pro.featuresUnlocked) ...[
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('feature-start-preview'),
                onPressed: pro.activatingLocalPreview
                    ? null
                    : () => _start(context),
                child: Text(
                  pro.activatingLocalPreview
                      ? 'Starting preview...'
                      : 'Try for 48 hours',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'No payment, Google sign-in or automatic renewal. Premium tools unlock on this device.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 6),
            TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(FeatureRoute<void>(const ProScreen())),
              child: const Text('Explore Pro'),
            ),
          ],
        ),
      ),
    );
  }
}
