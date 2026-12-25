import 'package:flutter/material.dart';

import '../../../state/pro_controller.dart';
import '../../components/common.dart';
import '../../components/app_toast.dart';

/// Optional local activation. It never opens Google, starts a subscription
/// or accesses the account's separate cross-device sync entitlement.
class ProPreviewCard extends StatelessWidget {
  const ProPreviewCard({super.key});

  String _remaining(Duration duration) {
    if (duration.inHours >= 1) {
      final hours = (duration.inMinutes / 60).ceil();
      return '$hours ${hours == 1 ? 'hour' : 'hours'} left';
    }
    final minutes = (duration.inSeconds / 60).ceil();
    return minutes < 1 ? 'Under a minute left' : '$minutes min left';
  }

  Future<void> _activate(BuildContext context) async {
    final pro = ProController.instance;
    final active = await pro.startLocalPreview();
    if (!context.mounted) return;
    showAppToast(
      context,
      active
          ? 'Your 48-hour Pro preview is active'
          : pro.localPreviewError ?? 'Could not start your preview.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final pro = ProController.instance;
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) {
        if (pro.isPro) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final active = pro.previewActive;
        final ended = pro.previewExpired;
        final unverified = pro.previewUsed && !active && !ended;
        final busy = pro.activatingLocalPreview;
        return MoneyCard(
          featured: true,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    active
                        ? Icons.timer_outlined
                        : Icons.workspace_premium_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      active
                          ? 'Pro preview · ${_remaining(pro.previewRemaining)}'
                          : ended
                          ? 'Your Pro preview has ended'
                          : unverified
                          ? 'Check your preview'
                          : 'Try Pro for 48 hours',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                active
                    ? 'Premium tools on this device are open. Your saved records remain available after the preview.'
                    : ended
                    ? 'Your saved records are still available. Explore Pro plans to keep using premium tools.'
                    : unverified
                    ? 'Your local preview has already started. Check your device date and time to continue.'
                    : 'Explore premium tools on this device, no sign-in, payment or subscription required. Start your 48 hours when you are ready.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'All-device sync is separate. It needs a Google account and its own 48-hour sync preview in Settings.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (!active && !ended) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const Key('activate-pro-preview'),
                    onPressed: busy ? null : () => _activate(context),
                    icon: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.workspace_premium_outlined),
                    label: Text(
                      busy
                          ? 'Starting...'
                          : unverified
                          ? 'Check preview'
                          : 'Start 48-hour preview',
                    ),
                  ),
                ),
                if (pro.localPreviewError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      pro.localPreviewError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
              if (active) ...[
                const SizedBox(height: 8),
                Text(
                  'No automatic subscription.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
