import 'package:flutter/material.dart';

import '../../../state/pro_controller.dart';
import '../../../state/sync_controller.dart';
import '../../components/common.dart';
import '../../components/app_toast.dart';
import '../settings/sync/sync_flow.dart';

/// A distinct, optional activation. Ordinary backup sign-in never consumes
/// the preview. Google remembers its start across reinstall and devices.
class ProPreviewCard extends StatefulWidget {
  const ProPreviewCard({super.key, required this.sync});
  final SyncController sync;

  @override
  State<ProPreviewCard> createState() => _ProPreviewCardState();
}

class _ProPreviewCardState extends State<ProPreviewCard> {
  bool _busy = false;
  final ProController _pro = ProController.instance;

  String _remaining(Duration duration) {
    if (duration.inHours >= 1) {
      final hours = (duration.inMinutes / 60).ceil();
      return '$hours ${hours == 1 ? 'hour' : 'hours'} left';
    }
    final minutes = (duration.inSeconds / 60).ceil();
    return minutes < 1 ? 'Under a minute left' : '$minutes min left';
  }

  Future<void> _activate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final sync = widget.sync;
    try {
      if (sync.status?.enabled != true ||
          sync.uploadsHeld ||
          sync.needsAuthorization) {
        if (!await connectDrive(context, sync) || !mounted) return;
      }
      final active = _pro.previewActive || await sync.activateProPreview();
      if (!mounted) return;
      showAppToast(
        context,
        active
            ? 'Your Pro preview is active'
            : sync.previewError ?? 'Could not verify your preview.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_pro, widget.sync]),
    builder: (context, _) {
      final sync = widget.sync;
      if (_pro.isPro || !sync.supported) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final active = _pro.previewActive;
      final ended = _pro.previewExpired;
      final unverified = _pro.previewUsed && !active && !ended;
      final connected =
          sync.status?.enabled == true &&
          !sync.uploadsHeld &&
          !sync.needsAuthorization;
      final blocked =
          _busy ||
          sync.connecting ||
          sync.restoring ||
          sync.managingData ||
          sync.changingScope ||
          sync.changingEncryption ||
          sync.activatingPreview;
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
                        ? 'Pro preview · ${_remaining(_pro.previewRemaining)}'
                        : ended
                        ? 'Your Pro preview has ended'
                        : unverified
                        ? 'Verify your Pro preview'
                        : 'Try every Pro feature for 48 hours',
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
                  ? 'All premium features are open. Your financial data stays yours after the preview.'
                  : ended
                  ? 'Your saved records remain available. Explore the current Pro offers to keep using premium tools.'
                  : unverified
                  ? 'Your preview has already started. Confirm the Google account and use the correct device date and time to continue.'
                  : 'No payment or subscription required. Sign in with Google to remember your preview across reinstalls. This also enables your private backup to Google Drive. Other devices stay separate until you choose to combine them.',
              style: theme.textTheme.bodyMedium,
            ),
            if (!active && !ended) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const Key('activate-pro-preview'),
                  onPressed: blocked ? null : _activate,
                  icon: blocked
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          connected
                              ? Icons.workspace_premium_outlined
                              : Icons.account_circle_outlined,
                        ),
                  label: Text(
                    blocked
                        ? 'Checking...'
                        : connected
                        ? (unverified
                              ? 'Verify preview'
                              : 'Start 48-hour preview')
                        : 'Sign in to try all features',
                  ),
                ),
              ),
              if (sync.previewError != null || sync.actionError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    sync.previewError ?? sync.actionError!,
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
