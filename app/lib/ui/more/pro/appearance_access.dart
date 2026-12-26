import 'package:flutter/material.dart';

import '../../../state/pro_controller.dart';
import '../../components/app_toast.dart';
import '../../components/confirmation_alert.dart';
import '../../components/feature_page.dart';
import 'pro_screen.dart';

/// The user chooses a premium look; if needed, offer the same local preview
/// that unlocks the other Pro tools. Never silently start the clock or billing.
Future<bool> ensureAppearanceAccess(
  BuildContext context, {
  required bool free,
}) async {
  final pro = ProController.instance;
  if (free || pro.featuresUnlocked) return true;
  if (pro.activatingLocalPreview) return false;
  if (!pro.previewUsed) {
    final confirmed = await showConfirmationAlert(
      context,
      title: 'Try Pro for 48 hours',
      message: 'Unlock all premium tools and appearances on this device. No payment, sign-in or automatic subscription.',
      confirmLabel: 'Start preview',
      cancelLabel: 'Not now',
      destructive: false,
    );
    if (!confirmed || !context.mounted) return false;
    if (pro.featuresUnlocked) return true;
    final started = await pro.startLocalPreview();
    if (!context.mounted) return false;
    if (!started) {
      showAppToast(
        context,
        pro.localPreviewError ?? 'Could not start preview.',
      );
    }
    return started;
  }
  final confirmed = await showConfirmationAlert(
    context,
    title: pro.previewExpired
        ? 'Your Pro preview has ended'
        : 'Premium appearance',
    message: 'You can keep using Simple and the free colors. See Pro if you want the premium looks.',
    confirmLabel: 'See Pro',
    cancelLabel: 'Not now',
    destructive: false,
  );
  if (!confirmed || !context.mounted) return false;
  await Navigator.of(context).push(FeatureRoute<void>(const ProScreen()));
  return context.mounted && pro.featuresUnlocked;
}
