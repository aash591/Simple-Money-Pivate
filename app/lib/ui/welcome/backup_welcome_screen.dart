import 'package:flutter/material.dart';

import 'onboarding_design.dart';
import 'setup_art.dart';

/// The optional backup/restore choice is explained before opening Google.
class BackupWelcomeContent extends StatelessWidget {
  const BackupWelcomeContent({super.key, this.proPreview});
  final Widget? proPreview;

  @override
  Widget build(BuildContext context) => OnboardingStage(
    art: const SetupArtwork(SetupArt.backup),
    title: 'Sync and back up',
    description: 'Back up and restore with Google Drive. Free keeps Android devices separate; web browsers using the same Google account sync together. Pro syncs all devices. No Simple Money account needed.',
    children: [
      const SizedBox(height: 18),
      if (proPreview != null) ...[proPreview!, const SizedBox(height: 14)],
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
