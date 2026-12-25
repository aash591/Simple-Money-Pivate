import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../data/backup/sync_repository.dart';
import '../../../../state/sync_controller.dart';
import '../../../../state/pro_controller.dart';
import '../../../../data/backup/sync_restore.dart';
import '../../../components/confirmation_alert.dart';
import '../../../components/app_toast.dart';
import '../../pro/pro_screen.dart';
import 'backup_pin_screen.dart';
import '../../../components/common.dart';
import '../../../components/feature_page.dart';
import '../../../components/glass_button.dart';
import '../../../theme/app_theme.dart';
import 'backup_widgets.dart';
import 'backup_encryption_card.dart';
import 'sync_flow.dart';

class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key, required this.controller});
  final SyncController? controller;

  @override
  Widget build(BuildContext context) {
    final sync = controller;
    if (sync == null || !sync.supported) {
      return const FeaturePage(
        title: 'Sync',
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              kIsWeb
                  ? 'Open SimpleMoney on localhost or an HTTPS site configured for Google sign-in to use Drive sync.'
                  : 'Google Drive sync is available on Android and the web.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return FeaturePage(
      title: 'Sync',
      child: ListenableBuilder(
        listenable: sync,
        builder: (context, _) {
          final status = sync.status;
          if (status == null) {
            return Center(
              child: sync.actionError == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        sync.actionError!,
                        textAlign: TextAlign.center,
                      ),
                    ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              MoneyCard(
                padding: const EdgeInsets.all(16),
                child: status.enabled
                    ? _Connected(sync: sync, status: status)
                    : _Off(sync: sync, status: status),
              ),
              if (status.enabled) ...[
                const SizedBox(height: 16),
                _ScopeCard(sync: sync, status: status),
              ],
              if (!status.combined &&
                  !ProController.instance.isPro &&
                  status.proofExpires <=
                      DateTime.now().millisecondsSinceEpoch) ...[
                const SizedBox(height: 16),
                _SyncPreviewOffer(
                  key: const Key('sync-preview-offer'),
                  sync: sync,
                  status: status,
                ),
              ],
              const SizedBox(height: 16),
              MoneyCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.cloud_download_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: const Text('Device backups'),
                  subtitle: const Text(
                    'Choose a saved device or local recovery',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap:
                      sync.connecting ||
                          sync.restoring ||
                          sync.changingScope ||
                          (sync.uploadsHeld && status.enabled)
                      ? null
                      : () => Navigator.push(
                          context,
                          FeatureRoute<void>(_BackupList(sync: sync)),
                        ),
                ),
              ),

              if (status.email != null) ...[
                const SizedBox(height: 16),
                Text(
                  'Backup settings',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                BackupEncryptionCard(sync: sync),
                if (status.enabled) ...[
                  const SizedBox(height: 16),
                  MoneyCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.sync_disabled_rounded),
                          title: const Text('Turn off sync'),
                          onTap:
                              sync.connecting ||
                                  sync.restoring ||
                                  sync.changingScope ||
                                  sync.activatingPreview
                              ? null
                              : sync.disconnect,
                        ),
                        const Divider(height: 1),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.logout_rounded),
                          title: const Text('Sign out'),
                          onTap:
                              sync.connecting ||
                                  sync.restoring ||
                                  sync.changingScope ||
                                  sync.activatingPreview
                              ? null
                              : () => signOutOfDrive(context, sync),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  kIsWeb
                      ? 'Sync runs while this tab is open. Changes stay here when offline.'
                      : 'Your data is backed up automatically when connected. Restore a device backup if needed.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(height: 1.5),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Never signed in, or turned off (the account is still remembered).
class _Off extends StatelessWidget {
  const _Off({required this.sync, required this.status});
  final SyncController sync;
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final paused = status.email != null;
    final busy = sync.connecting || sync.restoring;
    return Column(
      children: [
        const BackupHero(size: 88),
        const SizedBox(height: 12),
        Text(
          paused ? 'Sync is off' : 'Sync with Google Drive',
          textAlign: TextAlign.center,
          style: text.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          paused
              ? 'Changes on this phone aren’t being synced.'
              : 'Keep a free backup in your own Google Drive.',
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        if (paused) ...[
          const SizedBox(height: 18),
          _AccountChip(status: status),
        ],
        if (sync.actionError != null) ...[
          const SizedBox(height: 16),
          ErrorBanner(sync.actionError!),
        ],
        const SizedBox(height: 22),
        if (paused)
          _PrimaryButton(
            label: 'Turn on sync',
            busyLabel: 'Turning on…',
            icon: Icons.sync_rounded,
            busy: busy,
            onPressed: () => connectDrive(context, sync),
          )
        else
          GoogleSignInButton(
            busy: busy,
            busyLabel: sync.restoring ? 'Restoring your data…' : null,
            onPressed: () => connectDrive(context, sync),
          ),
        if (paused) ...[
          const SizedBox(height: 6),
          _DangerButton(
            onPressed: busy ? null : () => signOutOfDrive(context, sync),
            label: 'Sign out',
          ),
        ],
      ],
    );
  }
}

/// [pin]: this phone's changes are up, but the other phones' are locked
/// with a PIN not entered here yet.
enum _Health {
  restoring,
  locked,
  reconnect,
  offline,
  syncing,
  error,
  pending,
  pin,
  ready,
  synced,
}

class _Connected extends StatelessWidget {
  const _Connected({required this.sync, required this.status});
  final SyncController sync;
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final error = sync.actionError ?? status.error;
    final pending = status.pending;
    final reconnect = sync.needsAuthorization;
    final health = sync.restoring
        ? _Health.restoring
        : sync.offline
        ? _Health.offline
        : reconnect
        ? _Health.reconnect
        : sync.uploadsHeld
        ? _Health.locked
        : status.busy || sync.uploading || sync.manualSyncing
        ? (error != null ? _Health.error : _Health.syncing)
        : error != null
        ? _Health.error
        : pending > 0
        ? _Health.pending
        : status.peerEncryption != null
        ? _Health.pin
        : status.lastSynced == null
        ? _Health.ready
        : _Health.synced;
    final lastSynced = status.lastSynced == null
        ? null
        : 'Last synced ${_ago(status.lastSynced!)}';
    final (title, subtitle) = switch (health) {
      _Health.restoring => (
        'Restoring your data',
        'Getting everything from Google Drive',
      ),
      _Health.locked => (
        'Backup waiting',
        error ?? 'Continue restoring before this phone uploads.',
      ),
      _Health.reconnect => (
        'Reconnect Google Drive',
        'Google needs renewed access. Your saved changes are safe.',
      ),
      _Health.offline => (
        'Offline',
        'Your changes are saved here. Sync resumes when you are online.',
      ),
      _Health.ready => ('Ready to sync', 'Check Google Drive for changes.'),
      _Health.syncing => (
        'Syncing…',
        lastSynced ?? 'Setting up your first sync',
      ),
      _Health.error => ('Can’t sync right now', error!),
      _Health.pending => (
        '$pending change${pending == 1 ? '' : 's'} waiting',
        'Your changes are saved and ready to sync.',
      ),
      _Health.pin => (
        'PIN needed',
        'Enter your other phone’s PIN below to get its changes',
      ),
      _Health.synced => ('Up to date', lastSynced!),
    };
    final working = health == _Health.syncing || health == _Health.restoring;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _AccountChip(status: status),
        const SizedBox(height: 16),
        Row(
          children: [
            _HealthBadge(health),
            const SizedBox(width: 16),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleLarge?.copyWith(fontSize: 20)),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: health == _Health.error ? coral : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (lastSynced != null &&
            health != _Health.synced &&
            health != _Health.syncing) ...[
          const SizedBox(height: 8),
          Text(lastSynced, style: text.bodySmall),
        ],
        const SizedBox(height: 18),
        _PrimaryButton(
          label: sync.offline
              ? 'Waiting for internet'
              : reconnect
              ? 'Reconnect'
              : sync.uploadsHeld
              ? 'Continue restore'
              : 'Sync now',
          busyLabel: sync.restoring ? 'Restoring…' : 'Syncing…',
          icon: Icons.sync_rounded,
          busy:
              (!reconnect && working) ||
              sync.connecting ||
              sync.manualSyncing ||
              sync.changingScope,
          disabled: sync.offline,
          onPressed: reconnect
              ? () => connectDrive(context, sync)
              : sync.uploadsHeld
              ? () => resumeDriveRestore(context, sync)
              : sync.syncNow,
        ),
      ],
    );
  }
}

/// Account-bound all-device sync preview. Starting it does not enable
/// combined reads; the separate scope confirmation remains underneath.
class _SyncPreviewOffer extends StatefulWidget {
  const _SyncPreviewOffer({
    super.key,
    required this.sync,
    required this.status,
  });
  final SyncController sync;
  final SyncStatus status;

  @override
  State<_SyncPreviewOffer> createState() => _SyncPreviewOfferState();
}

class _SyncPreviewOfferState extends State<_SyncPreviewOffer> {
  bool _busy = false;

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
      if (sync.status?.syncPreviewExpired == true) {
        showAppToast(
          context,
          'This Google account has already used its sync preview.',
        );
        return;
      }
      final active =
          sync.status?.syncPreviewActive == true ||
          await sync.activateSyncPreview();
      if (!mounted) return;
      showAppToast(
        context,
        active
            ? 'Sync preview active. Choose Enable all devices to combine.'
            : sync.previewError ?? 'Could not verify your sync preview.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sync = widget.sync;
    final status = widget.status;
    final active = status.syncPreviewActive;
    final expired = status.syncPreviewExpired;
    final busy =
        _busy ||
        sync.activatingPreview ||
        sync.connecting ||
        sync.restoring ||
        sync.managingData ||
        sync.changingScope ||
        sync.changingEncryption;
    final connected =
        status.enabled && !sync.uploadsHeld && !sync.needsAuthorization;
    final end = status.preview?.endsAt;
    final ends = end == null
        ? ''
        : DateFormat.yMMMd().add_jm().format(
            DateTime.fromMillisecondsSinceEpoch(end),
          );
    return MoneyCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.devices_rounded, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  active
                      ? 'All-device sync preview active'
                      : expired
                      ? 'All-device sync preview ended'
                      : 'Try all-device sync for 48 hours',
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
                ? 'This Google account’s sync preview ends $ends. Enable all devices separately to combine your ledger; your saved changes will stay after it ends.'
                : expired
                ? 'This Google account has used its 48-hour sync preview. Your own Google Drive backup remains free.'
                : 'Try combined sync once per Google account. Sign in also enables your private Drive backup. Your devices stay separate until you explicitly choose to combine them.',
            style: theme.textTheme.bodyMedium,
          ),
          if (!active && !expired) ...[
            const SizedBox(height: 8),
            Text(
              'This is separate from the local Pro preview. No payment or subscription starts here.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              key: const Key('activate-sync-preview'),
              onPressed: busy ? null : _activate,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.devices_outlined),
              label: Text(
                busy
                    ? 'Checking...'
                    : connected
                    ? (status.preview == null
                          ? 'Start 48-hour sync preview'
                          : 'Check sync preview')
                    : 'Sign in to try all-device sync',
              ),
            ),
            if (sync.previewError != null)
              Text(
                sync.previewError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ScopeCard extends StatelessWidget {
  const _ScopeCard({required this.sync, required this.status});
  final SyncController sync;
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final web = status.scopeWeb || kIsWeb;
    final label = status.combined
        ? 'All devices'
        : web
        ? 'Web browsers'
        : 'This device';
    final blocked =
        sync.changingScope ||
        sync.activatingPreview ||
        sync.connecting ||
        sync.restoring ||
        sync.managingData ||
        sync.uploadsHeld;
    return MoneyCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Sync scope', style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                status.combined
                    ? Icons.devices_rounded
                    : web
                    ? Icons.language_rounded
                    : Icons.phone_android_rounded,
                color: theme.colorScheme.primary,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: theme.textTheme.titleLarge)),
              if (status.combined)
                const Icon(Icons.verified_rounded, color: green, size: 21),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            status.combined
                ? 'Your Android devices and web browsers share one ledger through this Google account.'
                : web
                ? 'Your web browsers share data with each other. Android backups stay separate.'
                : 'This phone backs up to Google Drive. Other devices keep separate data.',
            style: theme.textTheme.bodyMedium,
          ),
          if (status.combinedConsent && !status.combined) ...[
            const SizedBox(height: 8),
            Text(
              'All-device sync is paused until Pro or the Google-account sync preview is verified. Your own backup and data are safe.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (status.combined &&
              status.proofExpires <= DateTime.now().millisecondsSinceEpoch &&
              status.preview?.active(DateTime.now().millisecondsSinceEpoch) ==
                  true) ...[
            const SizedBox(height: 6),
            Text(
              'All-device sync is included until the Google-account sync preview ends. Already merged data will stay.',
              style: theme.textTheme.bodySmall,
            ),
          ] else if (status.combined && status.proofExpires > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Pro sync verified through ${DateFormat.yMMMd().format(DateTime.fromMillisecondsSinceEpoch(status.proofExpires))}.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (sync.scopeError != null) ...[
            const SizedBox(height: 6),
            Text(
              sync.scopeError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (status.combined)
            OutlinedButton(
              onPressed: blocked
                  ? null
                  : () async {
                      if (await showConfirmationAlert(
                            context,
                            title: 'Keep this device separate?',
                            message: 'New changes from other scopes will stop syncing here. Data already merged stays on this device.',
                            confirmLabel: 'Keep separate',
                            destructive: false,
                          ) &&
                          context.mounted)
                        await sync.keepSeparate();
                    },
              child: const Text('Keep separate'),
            )
          else
            FilledButton.tonalIcon(
              onPressed: blocked
                  ? null
                  : () async {
                      final accepted = await showConfirmationAlert(
                        context,
                        title: 'Combine data across devices?',
                        message: 'Saved records from Android and web will combine. Independent accounts may both remain; review them after merging. Data already merged stays when Pro or the preview ends. A verified Play purchase or active Google-account sync preview can enable combined sync. The local Pro preview does not enable it.',
                        confirmLabel: 'Enable all devices',
                        destructive: false,
                      );
                      if (!accepted || !context.mounted) return;
                      final enabled = await sync.enableAllDevices();
                      if (!context.mounted) return;
                      showAppToast(
                        context,
                        enabled
                            ? 'All-device sync enabled'
                            : sync.scopeError ??
                                  'Pro sync is not verified yet.',
                      );
                    },
              icon: const Icon(Icons.devices_rounded),
              label: Text(
                sync.changingScope ? 'Checking Pro...' : 'Enable all devices',
              ),
            ),
          if (!status.combined &&
              !ProController.instance.isPro &&
              !status.syncPreviewActive)
            TextButton(
              onPressed: blocked
                  ? null
                  : () => Navigator.push(
                      context,
                      FeatureRoute<void>(const ProScreen()),
                    ),
              child: const Text('Explore Pro'),
            ),
          if (!status.combined && web && !status.syncPreviewActive)
            Text(
              'Start the separate sync preview here or enable Pro sync on Android with this same Google account.',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _BackupList extends StatefulWidget {
  const _BackupList({required this.sync});
  final SyncController sync;
  @override
  State<_BackupList> createState() => _BackupListState();
}

class _BackupListState extends State<_BackupList> {
  late Future<List<SyncBackupChoice>> _items = widget.sync.deviceBackups();
  bool _busy = false;
  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'Device backups',
    child: FutureBuilder<List<SyncBackupChoice>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError)
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not list backups.'),
                TextButton(
                  onPressed: () => setState(() {
                    _items = widget.sync.deviceBackups();
                  }),
                  child: const Text('Try again'),
                ),
              ],
            ),
          );
        final choices = snapshot.data ?? [];
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            Text(
              'Restore a saved backup or local recovery copy. Unsent data is kept in a private recovery copy before replacement. Connect to list Drive backups.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            if (choices.isEmpty)
              const MoneyCard(child: Text('No device backups found.')),
            for (final choice in choices) ...[
              MoneyCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_download_outlined),
                  title: Text(choice.label),
                  subtitle: Text(
                    '${choice.scopeLabel}\n${DateFormat.yMMMd().add_jm().format(choice.updatedAt)}${choice.transactions == null ? '' : ' · ${choice.transactions} entries'}',
                  ),
                  trailing: choice.local
                      ? IconButton(
                          tooltip: 'Delete local recovery copy',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (await showDeleteConfirmation(
                                        context,
                                        title:
                                            'Delete this local recovery copy?',
                                        message: 'This only deletes the saved recovery copy, not your current data or Drive backups.',
                                      ) &&
                                      mounted) {
                                    await widget.sync.deleteRecoveryCopy(
                                      choice.mirrorId,
                                    );
                                    if (mounted)
                                      setState(() {
                                        _items = widget.sync.deviceBackups();
                                      });
                                  }
                                },
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _busy ? null : () => _select(choice),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    ),
  );
  Future<void> _select(SyncBackupChoice choice) async {
    setState(() => _busy = true);
    final sync = widget.sync;
    try {
      var backup = await sync.findBackup(
        selectedMirrorId: choice.mirrorId,
        requirePin: true,
      );
      if (!mounted) return;
      if (sync.pinRequired != null) {
        final unlocked = await showBackupPinFlow(
          context,
          purpose: BackupPinPurpose.unlock,
          onSubmit: (pin) async {
            backup = await sync.unlockBackup(pin);
            if (sync.actionError != null) throw StateError(sync.actionError!);
          },
        );
        if (!unlocked || !mounted) return;
      }
      final selected = backup;
      if (selected == null) {
        showAppToast(
          context,
          sync.actionError ?? 'This backup has no saved data.',
        );
        return;
      }
      final ok = await showConfirmationAlert(
        context,
        title: 'Restore this backup?',
        message:
            '${selected.device ?? choice.label} · ${DateFormat.yMMMd().format(selected.updatedAt)}\n${selected.count('transactions')} entries. This replaces this device’s current ledger. Previous Drive backups are kept. Other devices in the sync scope may merge their saved records later.',
        confirmLabel: 'Restore backup',
        destructive: true,
      );
      if (!ok || !mounted) return;
      final restored = await sync.restore(selected);
      if (!mounted) return;
      showAppToast(
        context,
        restored
            ? 'Your backup is restored'
            : sync.actionError ?? 'Could not restore the backup.',
      );
      if (restored) Navigator.pop(context);
    } finally {
      sync.cancelBackupSelection();
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.busyLabel,
    required this.icon,
    required this.busy,
    required this.onPressed,
    this.disabled = false,
  });
  final String label, busyLabel;
  final IconData icon;
  final bool busy, disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => GlassButton(
    color: Theme.of(context).colorScheme.primary,
    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
    onPressed: busy || disabled ? null : onPressed,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        busy
            ? SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            : Icon(icon),
        const SizedBox(width: 8),
        Flexible(child: Text(busy ? busyLabel : label)),
      ],
    ),
  );
}

class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.onPressed, required this.label});
  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => GlassButton(
    onPressed: onPressed,
    foregroundColor: coral,
    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
    child: Text(label),
  );
}

String _ago(DateTime time) {
  final elapsed = DateTime.now().difference(time);
  if (elapsed.inMinutes < 1) return 'just now';
  if (elapsed.inMinutes < 60) return '${elapsed.inMinutes} min ago';
  if (elapsed.inHours < 24) return '${elapsed.inHours} h ago';
  return DateFormat.MMMd().add_jm().format(time);
}

class _HealthBadge extends StatelessWidget {
  const _HealthBadge(this.health);
  final _Health health;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (health) {
      _Health.restoring => (
        Icons.cloud_download_rounded,
        Theme.of(context).colorScheme.primary,
      ),
      _Health.locked => (
        Icons.lock_outline_rounded,
        Theme.of(context).colorScheme.primary,
      ),
      _Health.syncing => (
        Icons.sync_rounded,
        Theme.of(context).colorScheme.primary,
      ),
      _Health.error => (Icons.cloud_off_rounded, coral),
      _Health.offline => (
        Icons.cloud_off_rounded,
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      _Health.reconnect => (Icons.link_off_rounded, coral),
      _Health.ready => (
        Icons.cloud_queue_rounded,
        Theme.of(context).colorScheme.primary,
      ),
      _Health.pending => (
        Icons.cloud_queue_rounded,
        Theme.of(context).colorScheme.primary,
      ),
      _Health.pin => (Icons.key_rounded, coral),
      _Health.synced => (Icons.cloud_done_rounded, green),
    };
    return SizedBox.square(
      dimension: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .12),
            ),
            child: Icon(icon, color: color, size: 23),
          ),
        ],
      ),
    );
  }
}

class _AccountChip extends StatelessWidget {
  const _AccountChip({required this.status});
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = status.displayName;
    final email = status.email ?? '';
    final picture = status.pictureUrl;
    const fallback = Icon(
      Icons.person_outline_rounded,
      color: Colors.white,
      size: 20,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: .04),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).colorScheme.primary,
            ),
            child: picture == null
                ? fallback
                : CachedNetworkImage(
                    imageUrl: picture,
                    fit: BoxFit.cover,
                    fadeInDuration: Duration.zero,
                    errorWidget: (_, _, _) => fallback,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name ?? email,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontSize: 14),
                ),
                if (name != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    email,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          const GoogleLogo(size: 18),
        ],
      ),
    );
  }
}
