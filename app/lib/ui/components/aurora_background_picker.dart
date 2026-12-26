import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/aurora_wallpaper.dart';
import '../../state/appearance_controller.dart';
import '../../state/pro_controller.dart';
import '../../state/sync_controller.dart';
import 'app_toggle.dart';
import 'common.dart';
import 'menu_list.dart';
import '../more/pro/appearance_access.dart';

/// Shared Aurora wallpaper selector in onboarding and Settings. Choosing a
/// photo updates the real background immediately; the original stays local.
class AuroraBackgroundPicker extends StatefulWidget {
  const AuroraBackgroundPicker({
    super.key,
    required this.settings,
    this.onboarding = false,
    this.pick,
  });
  final AppearanceController settings;
  final bool onboarding;
  @visibleForTesting
  final Future<String?> Function()? pick;

  @override
  State<AuroraBackgroundPicker> createState() => _AuroraBackgroundPickerState();
}

class _AuroraBackgroundPickerState extends State<AuroraBackgroundPicker> {
  bool _busy = false;
  String? _error;

  AppearanceController get settings => widget.settings;

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      debugPrint('Wallpaper operation failed: ${error.runtimeType}');
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message
              : error is FormatException
              ? 'Could not decode this picture. Choose a JPEG, PNG or WebP.'
              : 'Could not change the wallpaper. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose() => _change(() async {
    if (!await ensureAppearanceAccess(context, free: false) || !mounted) return;
    final path = await AuroraWallpaper.choose(pick: widget.pick);
    if (path == null) return;
    if (!mounted) {
      try {
        await AuroraWallpaper.delete(path);
      } catch (_) {}
      return;
    }
    if (!ProController.instance.featuresUnlocked) {
      try {
        await AuroraWallpaper.delete(path);
      } catch (_) {}
      return;
    }
    await settings.setWallpaper(path);
    await AuroraWallpaper.tidy(keep: path);
  });

  Future<void> _useGlow() => _change(() async {
    await settings.setWallpaper(null);
    await AuroraWallpaper.tidy();
  });

  Future<void> _backup(SyncController sync) => _change(() async {
    final email = sync.status?.email;
    final path = settings.wallpaperPath;
    if (path == null || !ProController.instance.featuresUnlocked) return;
    final bytes = await AuroraWallpaper.normalize(
      await AuroraWallpaper.readBytes(path),
    );
    if (sync.status?.email != email || !sync.wallpaperBackupAvailable) {
      throw StateError("Google account changed. Try again.");
    }
    await sync.backupWallpaper(bytes);
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wallpaper backed up separately to Drive.'),
        ),
      );
  });

  Future<void> _restore(SyncController sync) => _change(() async {
    final email = sync.status?.email;
    if (settings.wallpaperPath != null) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace local wallpaper?'),
          content: const Text(
            'Restore the wallpaper saved for this platform in the linked Google account.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }
    if (sync.status?.email != email)
      throw StateError("Google account changed. Try again.");
    final bytes = await sync.restoreWallpaper();
    if (bytes == null)
      throw StateError('No wallpaper backup for this platform.');
    if (!mounted || !ProController.instance.featuresUnlocked) return;
    final path = await AuroraWallpaper.saveBytes(bytes);
    if (!mounted ||
        !sync.wallpaperBackupAvailable ||
        sync.status?.email != email) {
      await AuroraWallpaper.delete(path);
      return;
    }
    await settings.setWallpaper(path, syncOrigin: true);
    await sync.markWallpaperRestored(path, bytes, expectedEmail: email);
    await AuroraWallpaper.tidy(keep: path);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final picture = settings.wallpaperPath;
    final sync = SyncScope.maybeOf(context);
    final platform = kIsWeb ? 'web' : 'mobile';
    final paidBadge =
        !ProController.instance.isPro && ProController.enforceLimits;
    Widget check(bool on) => Icon(
      on ? Icons.check_circle_rounded : Icons.circle_outlined,
      color: on ? scheme.primary : scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle(
                widget.onboarding ? 'Wallpaper' : 'Aurora background',
              ),
              if (!widget.onboarding) ...[
                const SizedBox(height: 4),
                Text(
                  'Choose a local photo or keep the Aurora glow. Photos sync separately to Google Drive when linked and unencrypted.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        MenuGroup(
          children: [
            if (!widget.onboarding || picture != null)
              Semantics(
                selected: picture == null,
                button: true,
                child: MenuRow(
                  key: const Key('aurora-glow'),
                  icon: Icons.auto_awesome_outlined,
                  title: 'Aurora glow',
                  subtitle: widget.onboarding
                      ? null
                      : 'Pools of your accent color',
                  onTap: picture == null || _busy ? null : _useGlow,
                  trailing: check(picture == null),
                ),
              ),
            Semantics(
              selected: picture != null,
              button: true,
              child: MenuRow(
                key: const Key('aurora-photo'),
                icon: Icons.wallpaper_outlined,
                title: picture == null ? 'Choose a picture' : 'Change picture',
                subtitle: widget.onboarding
                    ? (picture == null ? 'Aurora glow is active' : null)
                    : 'Pick a wallpaper or any photo',
                proBadge: paidBadge,
                onTap: _busy ? null : _choose,
                trailing: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : picture == null
                    ? check(false)
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image(
                          image: ResizeImage(
                            AuroraWallpaper.wallpaperImage(picture),
                            width: 108,
                          ),
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => check(true),
                        ),
                      ),
              ),
            ),
            if (picture != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Dim the picture',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        Text(
                          '${(settings.wallpaperDim * 100).round()}%',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    AppDimSlider(
                      value: settings.wallpaperDim,
                      max: .85,
                      divisions: 17,
                      label: '${(settings.wallpaperDim * 100).round()}%',
                      onChanged: settings.setWallpaperDim,
                    ),
                    Text(
                      'Adjust contrast to keep text easy to read.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (widget.onboarding && sync?.status?.enabled != true)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Saved locally. Optional Drive backup.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (sync?.status?.enabled == true &&
            ProController.instance.featuresUnlocked) ...[
          const SizedBox(height: 12),
          Text(
            'Wallpaper saves locally and syncs to the linked Google Drive ($platform only). Dimming stays local.',
            style: theme.textTheme.bodySmall,
          ),
          if (sync!.wallpaperSyncError != null)
            Text(sync.wallpaperSyncError!, style: theme.textTheme.bodySmall),
          if (!sync.wallpaperBackupAvailable)
            Text(
              'Wallpaper backup is unavailable while Drive is offline, reconnecting or encrypted.',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            TextButton(
              onPressed: picture == null || _busy ? null : () => _backup(sync),
              child: const Text('Back up wallpaper to Drive'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _restore(sync),
              child: const Text('Restore wallpaper from Drive'),
            ),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
      ],
    );
  }
}
