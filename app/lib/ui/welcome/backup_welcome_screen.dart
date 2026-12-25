import 'package:flutter/material.dart';

import 'onboarding_design.dart';
import 'onboarding_pro_benefits.dart';
import 'setup_art.dart';

/// The optional backup/restore choice is explained before opening Google.
class BackupWelcomeContent extends StatelessWidget {
  const BackupWelcomeContent({super.key, this.proPreview});
  final Widget? proPreview;

  @override
  Widget build(BuildContext context) => OnboardingStage(
    art: const SetupArtwork(SetupArt.backup),
    title: proPreview == null ? 'Sync and back up' : 'Try all Pro features',
    description: proPreview == null
        ? 'Back up and restore with Google Drive. Free keeps Android devices separate; web browsers using the same Google account sync together. Pro syncs all devices. No Simple Money account needed.'
        : 'Explore more for 48 hours, use free Drive backup only, or skip. No Simple Money account needed.',
    children: [
      const SizedBox(height: 18),
      if (proPreview != null) ...[
        const OnboardingProBenefits(),
        const SizedBox(height: 12),
        proPreview!,
        const SizedBox(height: 14),
        Text(
          'Free backup',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Free keeps Android devices separate; web browsers using the same Google account sync together.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
      ],
      const OnboardingInfoCard([
        (
          Icons.folder_off_outlined,
          'Stored in a private, hidden app data folder, not in My Drive.',
        ),
        (
          Icons.lock_outline_rounded,
          'Only Simple Money can access its app data. You can add an optional backup PIN.',
        ),
        (
          Icons.delete_outline_rounded,
          'Manage or delete your backup in Settings anytime.',
        ),
      ]),
    ],
  );
}
