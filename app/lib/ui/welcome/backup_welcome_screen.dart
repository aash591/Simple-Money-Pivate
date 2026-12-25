import 'package:flutter/material.dart';

import 'onboarding_design.dart';
import 'setup_art.dart';

/// Optional free backup and restore, explained before opening Google.
/// The local feature preview has its own onboarding step.
class BackupWelcomeContent extends StatelessWidget {
  const BackupWelcomeContent({super.key});

  @override
  Widget build(BuildContext context) => const OnboardingStage(
    art: SetupArtwork(SetupArt.backup),
    title: 'Sync and back up',
    description: 'Back up and restore for free with Google Drive. Free keeps Android devices separate; web browsers using the same Google account share web data. All-device sync has its own Pro preview in Settings. No Simple Money account needed.',
    children: [
      SizedBox(height: 18),
      OnboardingInfoCard([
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
