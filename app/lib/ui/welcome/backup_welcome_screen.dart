import 'package:flutter/material.dart';

import 'setup_art.dart';

/// The setup's backup step: a picture, a line, and where the backup lives.
/// Its buttons belong to the setup's bottom bar.
class BackupWelcomeContent extends StatelessWidget {
  const BackupWelcomeContent({super.key});

  @override
  Widget build(BuildContext context) => const SetupContent(
    art: SetupArtwork(SetupArt.backup),
    title: SetupTitle(
      'Keep your story safe',
      'Every entry backs up to your own Google Drive. New phone? It all '
          'comes with you.',
    ),
    children: [
      SizedBox(height: 26),
      SetupPoints([
        (Icons.lock_outline_rounded, 'Only Simple Money can open it'),
        (
          Icons.folder_off_outlined,
          'Kept in a private, hidden app data folder, not in My Drive',
        ),
        (
          Icons.delete_outline_rounded,
          'Delete it anytime: More › Settings › Your data',
        ),
      ]),
    ],
  );
}
