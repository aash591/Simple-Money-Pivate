import '../data/platform_info.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/aurora_wallpaper.dart';
import '../data/backup/wallpaper_sync_local.dart';
import 'appearance_controller.dart';
import '../data/backup/sync_scope.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drive_authorization/drive_authorization.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/backup/drive_client.dart';
import '../data/backup/backup_encryption.dart';
import '../data/backup/sync_background.dart';
import '../data/backup/sync_engine.dart';
import '../data/backup/sync_repository.dart';
import '../data/backup/sync_notifications.dart';
import '../data/backup/sync_restore.dart';
import 'pro_controller.dart';

class SyncController extends ChangeNotifier with WidgetsBindingObserver {
  SyncController(this.repository, {SyncEngine? engine, this.appearance})
    : engine =
          engine ??
          SyncEngine(
            repository,
            progress: isAndroidPlatform ? SyncNotifications() : null,
          ) {
    appearance?.wallpaperSyncOwner = _selectionOwner;
    appearance?.onWallpaperSelected = () {
      _wallpaperNext = null;
      changedLocally();
    };
  }
  final AppearanceController? appearance;
  DateTime? _wallpaperNext;
  String? _wallpaperEmail;
  String? wallpaperSyncError;
  Future<String?> _selectionOwner() async {
    final email = status?.email;
    if (status?.enabled != true || email == null) return null;
    final subject = await repository.subject();
    return subject != null &&
            status?.email == email &&
            status?.accountChangePending != true
        ? syncOwner(subject)
        : 'unverified';
  }

  final SyncRepository repository;
  final SyncEngine engine;
  final _authorization = DriveAuthorization();
  final _background = SyncBackground();
  SyncStatus? status;
  String? actionError;
  bool connecting = false;
  bool changingEncryption = false;
  bool changingScope = false;
  bool activatingPreview = false;
  String? previewError;
  String? scopeError;
  String? _selectedBackupMirror;
  BackupEncryption? pinRequired;
  BackupEncryption? _restoreEncryption;
  bool get uploadsHeld => _uploadsHeld || status?.restorePending == true;

  /// Looking for or applying a backup from Drive.
  bool restoring = false;

  /// Keeps manual sync feedback visible long enough to acknowledge a tap,
  /// including when there is nothing new to upload.
  bool manualSyncing = false;

  /// Importing, or deleting data on the phone or Drive.
  bool managingData = false;

  /// Reloads whatever cached the ledger, after a restore replaced it.
  VoidCallback? onRestored;
  bool get uploading => _running != null;
  bool get supported => isAndroidPlatform || _authorization.webAvailable;
  bool get offline => _webOffline;
  bool get needsAuthorization {
    final current = status;
    final email = current?.email;
    return current?.enabled == true &&
        email != null &&
        (kIsWeb
            ? !_authorization.hasSession(email)
            : current?.error == _reconnectMessage || _requiresConsent);
  }

  static const _reconnectMessage =
      'Reconnect your Google account to resume sync.';
  bool _disposed = false, _uploadsHeld = false;
  bool _requiresConsent = false;
  DateTime? _lastSessionLookup;
  static const _offlineMessage =
      'Offline. Your saved changes will sync when you reconnect.';

  /// The check running now, if any.
  Future<void>? _check;

  /// A forced check (Sync now, pulling a list down, back to the app) was
  /// asked for and hasn't started yet: the next check to start is forced.
  bool _forcePending = false;

  /// The same for Sync now, whose check also lists every file on Drive.
  bool _fullPending = false;
  Timer? _timer;

  /// How often other phones' changes are checked for while the app is open.
  /// An idle check is one small request; see [SyncEngine.pull].
  ///
  /// Once a minute: people rarely use two phones at the same moment, and
  /// opening the app, Sync now and pulling a list down all check at once.
  /// It also keeps the Drive API well within its per-project request quota.
  static const pullEvery = Duration(minutes: 1);

  /// The same after leaving the app, while Android still keeps it running
  /// (usually a few minutes). Once Android stops it, the WorkManager job
  /// checks instead, at most every 15 minutes (Android's limit).
  static const backgroundPullEvery = Duration(minutes: 1);
  DateTime? _lastPull;

  /// How often this phone looks for its own edits waiting to go up (one
  /// small local query). An upload only replaces the few small files whose
  /// records changed, so each edit goes up right away.
  static const checkEvery = Duration(seconds: 1);
  bool _foreground = true;
  bool _webOffline = false;
  int? _seenProgress;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  Future<void>? _running;

  bool _prepared = false;
  Future<void> _prepareInstallation() async {
    if (_prepared || !supported) return;
    await repository.bindInstallation(await _authorization.installationId());
    if (kIsWeb) await repository.prepareWebUploads();
    _prepared = true;
    unawaited(
      _authorization
          .deviceName()
          .then(repository.setDeviceName)
          .catchError((Object _) {}),
    );
  }

  Future<void> _startMonitoring() async {
    if (!supported || _disposed || _timer != null) return;
    // Browser connectivity APIs are best effort. Failure to access them must
    // not stop the foreground timer or make a valid account look disconnected.
    _timer = Timer.periodic(checkEvery, (_) => unawaited(_tick()));
    try {
      final connectivity = Connectivity();
      var receivedNetworkEvent = false;
      Set<ConnectivityResult>? previousNetworks;
      _connectivity = connectivity.onConnectivityChanged.listen((networks) {
        receivedNetworkEvent = true;
        final current = networks.toSet();
        final previous = previousNetworks;
        previousNetworks = current;
        if (previous != null &&
            current.length == previous.length &&
            current.containsAll(previous))
          return;
        final wasOffline = _webOffline;
        _webOffline =
            kIsWeb &&
            networks.isNotEmpty &&
            networks.every((network) => network == ConnectivityResult.none);
        if (wasOffline != _webOffline) _notify();
        if (networks.any((network) => network != ConnectivityResult.none)) {
          engine.close();
          unawaited(_tick(force: true, full: kIsWeb));
        }
      }, onError: (Object _) {});
      if (kIsWeb) {
        final networks = await connectivity.checkConnectivity();
        if (!receivedNetworkEvent) {
          previousNetworks = networks.toSet();
          _webOffline =
              networks.isNotEmpty &&
              networks.every((network) => network == ConnectivityResult.none);
        }
      }
    } catch (_) {
      // Real request failures still use the existing retry/backoff path.
    }
  }

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      if (supported) {
        await _authorization.restoreSession();
        await _prepareInstallation();
      }
      await refresh();
      _seenProgress = await repository.peerProgress();
      if (!supported || _disposed) return;
      await _startMonitoring();
      if (status?.enabled == true) {
        await _background.enable().catchError((Object _) {});
      }
      await _tick(force: true, full: kIsWeb);
    } catch (_) {
      try {
        await refresh();
      } catch (_) {}
      actionError = 'Sync could not start. Reconnect Google Drive to retry.';
      _notify();
    }
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final next = await repository.status();
    if (_disposed) return;
    final previous = status;
    status = next;
    // Google-account preview is for sync scope only. It must not affect
    // local premium tools or the local preview timer.
    // Polling is needed to observe background uploads, but unchanged results
    // should not rebuild the profile and sync screens.
    if (previous == next) return;
    _notify();
  }

  /// Uploads this phone's waiting edits, then merges the other phones'
  /// changes. A regular check while one is running is skipped; a [force]d
  /// one waits for it and then runs, so Sync now and pulling a list down
  /// always fetch what is on Drive by then.
  bool get _blocked =>
      _disposed ||
      connecting ||
      restoring ||
      managingData ||
      changingEncryption ||
      changingScope ||
      activatingPreview ||
      uploadsHeld ||
      !supported;

  Future<void> _tick({bool force = false, bool full = false}) async {
    if (_blocked) return;
    if (force) _forcePending = true;
    if (full) _fullPending = _forcePending = force = true;
    while (true) {
      final running = _check;
      if (running == null) break;
      if (!force) return;
      await running;
      if (!_forcePending) {
        // A check that started since took this request: wait for it.
        final taken = _check;
        if (taken != null) await taken;
        return;
      }
    }
    if (_blocked) return; // A connection or data action started while waiting.
    final check = _runCheck(force: _forcePending, full: _fullPending);
    _forcePending = _fullPending = false;
    _check = check;
    try {
      await check;
    } finally {
      if (identical(_check, check)) _check = null;
    }
  }

  Future<void> _runCheck({required bool force, bool full = false}) async {
    try {
      await refresh();
      if (status?.enabled != true) return;
      if (kIsWeb && !_webOffline && needsAuthorization) {
        final last = _lastSessionLookup;
        if (force ||
            last == null ||
            DateTime.now().difference(last) >= pullEvery) {
          _lastSessionLookup = DateTime.now();
          await _authorization.restoreSession(email: status?.email);
          if (!needsAuthorization) {
            // A still-valid grant was restored (e.g. another tab reconnected).
            engine.close();
            _lastPull = null;
            force = true;
            full = true;
          }
        }
      }
      if (_webOffline || needsAuthorization) {
        final message = _webOffline ? _offlineMessage : _reconnectMessage;
        if (actionError != message) {
          actionError = message;
          _notify();
        }
        return;
      }
      if (actionError == _offlineMessage || actionError == _reconnectMessage) {
        actionError = null;
        _notify();
      }
      if (force) {
        actionError = null;
        _notify();
      }
      if (status!.pending > 0 &&
          (force || status!.retryAt <= DateTime.now().millisecondsSinceEpoch)) {
        // Uploaded here; a background job is only queued when this one
        // fails (or the app is left with edits waiting), so it doesn't
        // repeat the upload and the pull after it.
        _running = engine.run(force: force).then((success) async {
          if (success) {
            actionError = null;
          } else if (!_disposed) {
            await _background.enqueue().catchError((Object _) {});
          }
        });
        _notify();
        await _running;
        await refresh();
      }
      if (needsAuthorization) {
        actionError = _reconnectMessage;
        _notify();
        return;
      }
      await _pull(force: force, full: full || status?.lastSynced == null);
      await _autoWallpaper(force: force);
    } catch (_) {
      actionError = 'Sync will retry. Your changes are saved on this device.';
      _notify();
    } finally {
      final wasUploading = _running != null;
      _running = null;
      if (wasUploading) _notify();
    }
  }

  /// Merges other phones' changes every [pullEvery] while the app is open,
  /// every [backgroundPullEvery] after leaving it while Android keeps it
  /// running, and at once when [force]d (opening the app, Sync now, pulling
  /// a list down). Once Android stops the app, WorkManager's periodic run
  /// does it instead.
  Future<void> _pull({bool force = false, bool full = false}) async {
    final last = _lastPull;
    if (_disposed || status?.enabled != true) return;
    final every = _foreground ? pullEvery : backgroundPullEvery;
    if (!force && last != null && DateTime.now().difference(last) < every) {
      return;
    }
    _lastPull = DateTime.now();
    try {
      // Only Sync now lists every file; the other checks read Drive's change
      // log, which already shows every upload (and a full listing still
      // runs hourly to catch anything it missed).
      final changed = await engine.pull(full: full);
      // Also catches what the background job merged while the app was away.
      final progress = await repository.peerProgress();
      final seen = _seenProgress;
      _seenProgress = progress;
      if (_disposed) return;
      await refresh();
      if (full &&
          status?.enabled == true &&
          status?.pending == 0 &&
          status?.error == null &&
          !needsAuthorization) {
        actionError = null;
        await repository.touchLastSynced();
        await refresh();
      }
      if (changed > 0 || (seen != null && seen != progress)) {
        onRestored?.call();
        _notify(); // e.g. an open activity log
      }
    } on DriveSyncException catch (error) {
      // Only a version mismatch needs the user; the rest retries next time.
      if (error.message == _reconnectMessage) _requiresConsent = true;
      if (full ||
          error.message.startsWith('Update') ||
          error.message == _reconnectMessage) {
        actionError = error.message;
        _notify();
      }
    } catch (error) {
      if (error is PlatformException && error.code == 'authorization_required')
        _requiresConsent = true;
      if (full || _requiresConsent) {
        actionError = describeError(
          error,
          'Could not check other devices for changes. Try syncing again.',
        );
        _notify();
      }
    }
  }

  /// After an undo in the activity log: the reverted record syncs to the
  /// other phones like any edit made here.
  void changedLocally() => unawaited(_tick(force: true));

  Future<bool> hasLocalData() => repository.hasLedgerData();

  /// When the account already holds synced data from another install and
  /// this phone is new to it, returns that data and holds uploads until
  /// [restore] or [skipRestore].
  Future<SyncBackup?> connect() async {
    if (connecting ||
        changingEncryption ||
        managingData ||
        restoring ||
        !supported) {
      return null;
    }
    connecting = true;
    actionError = null;
    _notify();
    DriveClient? client;
    var needsRestore = false;
    var linked = false;
    try {
      // The browser popup must open directly from the user's click.
      if (!kIsWeb) await _check;
      final token = await _authorization.token(
        email: status?.email,
        interactive: true,
      );
      if (kIsWeb) await _check;
      await _prepareInstallation();
      await refresh();
      client = DriveClient(
        token,
        rejectToken: (token) => _authorization.forgetSession(token: token),
      );
      final account = await client.account();
      final email = account['email'];
      final subject = account['sub'];
      if (email is! String ||
          subject is! String ||
          account['email_verified'] != true) {
        throw const DriveSyncException(
          'Google could not verify the connected account.',
        );
      }
      final displayName = account['name'];
      final pictureUrl = account['picture'];
      needsRestore =
          !await repository.matchesSubject(subject) ||
          status?.restorePending == true ||
          !await repository.hasLedgerData();
      // The token has been validated against userinfo. Remember it even
      // if a background upload temporarily holds the repository lease.
      await _authorization.rememberAccount(token, email);
      await repository.connect(
        email,
        subject,
        holdUploads: needsRestore,
        displayName: displayName is String && displayName.trim().isNotEmpty
            ? displayName.trim()
            : null,
        pictureUrl:
            pictureUrl is String && Uri.tryParse(pictureUrl)?.hasScheme == true
            ? pictureUrl
            : null,
      );
      linked = true;
      _requiresConsent = false;
      _lastProfileRefresh = DateTime.now();
      _lastPull = null;
      engine.close();
      // A new link, or a phone with nothing entered yet, first checks Drive
      // for data to restore; nothing uploads until that is settled.
      _uploadsHeld =
          needsRestore || (await repository.status()).accountChangePending;
      if (!_uploadsHeld) await _background.enable().catchError((Object _) {});
      await refresh();
      await _startMonitoring();
    } on PlatformException catch (error) {
      if (error.code != 'canceled') {
        actionError = error.message ?? 'Could not connect to Google Drive.';
      }
    } catch (error) {
      actionError = describeError(
        error,
        'Could not connect. Check your internet connection and try again.',
      );
    } finally {
      client?.close();
      connecting = false;
      _notify();
    }
    if (!linked) return null;
    if (_uploadsHeld) {
      final backup = await findBackup(requirePin: true);
      if (backup != null) return backup;
      if (actionError != null ||
          pinRequired != null ||
          status?.accountChangePending == true)
        return null;
      await skipRestore();
      return null;
    }
    await _tick(force: true, full: true);
    return null;
  }

  /// The newest backup from another installation, or null when there is none
  /// or Drive could not be checked (then [actionError] says why).
  Future<SyncBackup?> findBackup({
    bool requirePin = false,
    String? selectedMirrorId,
  }) async {
    if (restoring || !supported) return null;
    restoring = true;
    _selectedBackupMirror = selectedMirrorId;
    actionError = null;
    _notify();
    try {
      await _check;
      final backup = await engine.findBackup(
        requirePin: requirePin,
        selectedMirrorId: selectedMirrorId,
      );
      pinRequired = null;
      _restoreEncryption = backup?.encryption;
      return backup;
    } on BackupPinRequired catch (error) {
      pinRequired = error.configuration;
      actionError = error.message;
      return null;
    } catch (error) {
      actionError = describeError(
        error,
        'Could not check Google Drive. Check your internet connection and try again.',
      );
      return null;
    } finally {
      restoring = false;
      _notify();
    }
  }

  /// Replaces this device's data with [backup], then uploads it as this
  /// device's own mirror.
  Future<bool> restore(SyncBackup backup, {bool confirmAccount = false}) async {
    if (restoring) return false;
    restoring = true;
    actionError = null;
    _notify();
    try {
      await _check;
      await engine.restore(backup, confirmAccount: confirmAccount);
      onRestored?.call();
      return true;
    } catch (error) {
      actionError = describeError(
        error,
        'Could not restore the backup. Please try again.',
      );
      return false;
    } finally {
      restoring = false;
      if (actionError == null) {
        await skipRestore(confirmAccount: confirmAccount);
      } else {
        await refresh();
        _notify();
      }
    }
  }

  Future<SyncBackup?> unlockBackup(String pin) async {
    final configuration = pinRequired;
    if (configuration == null)
      return findBackup(selectedMirrorId: _selectedBackupMirror);
    await engine.unlockEncryption(pin, configuration);
    return findBackup(selectedMirrorId: _selectedBackupMirror);
  }

  Future<List<SyncBackupChoice>> deviceBackups() async {
    await _check;
    return engine.deviceBackups();
  }

  Future<void> deleteRecoveryCopy(String mirror) =>
      repository.deleteRecoveryCopy(mirror);

  void cancelBackupSelection() {
    if (_selectedBackupMirror == null) return;
    _selectedBackupMirror = null;
    pinRequired = null;
    _restoreEncryption = null;
    actionError = null;
    _notify();
  }

  /// Explicit activation only, from a user-selected preview action. Does
  /// not enable combined sync or start a Play trial or paid subscription.
  Future<bool> activateSyncPreview() async {
    if (activatingPreview ||
        connecting ||
        restoring ||
        managingData ||
        changingEncryption ||
        changingScope ||
        uploadsHeld)
      return false;
    activatingPreview = true;
    previewError = null;
    _notify();
    try {
      await _check;
      final record = await engine.checkProPreview(activate: true);
      await refresh();
      final current = status;
      final active =
          record != null &&
          current?.enabled == true &&
          current?.restorePending == false &&
          current?.accountChangePending == false &&
          current?.preview?.owner == record.owner &&
          current?.syncPreviewActive == true;
      if (!active)
        previewError = current?.syncPreviewExpired == true
            ? 'This Google account has used its 48-hour sync preview.'
            : 'Could not verify your sync preview. Check the date, connection and Google account.';
      return active;
    } catch (error) {
      previewError = describeError(
        error,
        'Could not start your sync preview. Try again when online.',
      );
      return false;
    } finally {
      activatingPreview = false;
      _notify();
    }
  }

  Future<bool> enableAllDevices() async {
    if (changingScope ||
        activatingPreview ||
        connecting ||
        restoring ||
        managingData ||
        changingEncryption ||
        uploadsHeld)
      return false;
    changingScope = true;
    scopeError = null;
    _notify();
    try {
      await _check;
      // Recheck Play only on the explicit link action; normal background
      // sync relies on the last successful timestamp and Drive proof.
      if (isAndroidPlatform) await ProController.instance.refresh();
      final enabled = await engine.enableCombined();
      await refresh();
      if (!enabled) scopeError = 'No active sync preview or recent Pro sync verification found. Start the sync preview here, or link this Google account on Android that owns Pro.';
      return enabled;
    } catch (error) {
      scopeError = describeError(
        error,
        'Could not verify Pro sync. Your own backup remains active.',
      );
      return false;
    } finally {
      changingScope = false;
      _notify();
      if (status?.combined == true) unawaited(_tick(force: true, full: true));
    }
  }

  Future<void> keepSeparate() async {
    if (changingScope ||
        connecting ||
        restoring ||
        managingData ||
        changingEncryption)
      return;
    changingScope = true;
    _notify();
    try {
      await _check;
      await engine.disableCombined();
      await refresh();
    } finally {
      changingScope = false;
      _notify();
      unawaited(_tick(force: true, full: true));
    }
  }

  Future<void> unlockUploads(String pin) async {
    final configuration = status?.encryption;
    if (configuration == null) {
      throw StateError('No encrypted backup is configured.');
    }
    await engine.unlockEncryption(pin, configuration);
    actionError = null;
    unawaited(_tick(force: true));
  }

  Future<void> setEncryption(bool enabled, String pin) async {
    if (changingEncryption ||
        connecting ||
        restoring ||
        managingData ||
        uploadsHeld) {
      throw StateError('Finish the current sync action first.');
    }
    changingEncryption = true;
    _notify();
    try {
      await _check;
      if (enabled) {
        await engine.enableEncryption(pin);
      } else {
        await engine.disableEncryption(pin);
      }
      actionError = null;
      await refresh();
    } finally {
      changingEncryption = false;
      _notify();
      unawaited(_tick(force: true));
    }
  }

  /// Enters the PIN the account's other phones use ([SyncStatus.peerEncryption]),
  /// so their files can be read again; then syncs at once.
  Future<void> joinEncryption(String pin) async {
    if (changingEncryption || connecting || restoring || managingData) {
      throw StateError('Finish the current sync action first.');
    }
    changingEncryption = true;
    _notify();
    try {
      await _check;
      await engine.joinEncryption(pin);
      actionError = null;
      await refresh();
    } finally {
      changingEncryption = false;
      _notify();
      unawaited(_tick(force: true, full: true));
    }
  }

  /// Keeps this device's data and resumes uploading it.
  Future<void> skipRestore({bool confirmAccount = false}) async {
    // A locked backup cannot be skipped into an unencrypted upload by mistake.
    if (pinRequired != null) {
      throw StateError('Unlock your backup before continuing.');
    }
    await engine.resumeUploads(
      encryption: _restoreEncryption,
      confirmAccount: confirmAccount,
    );
    _restoreEncryption = null;
    _uploadsHeld = false;
    try {
      await refresh();
      if (status?.enabled == true) await _background.enable();
    } catch (_) {
      // The foreground timer still uploads; WorkManager is re-armed on start.
    }
    unawaited(_tick(force: true, full: true));
  }

  /// Replaces this phone's data with an imported file.
  Future<void> importData(SyncBackup data) =>
      _manageData(() => engine.restore(data));

  /// Adds a UPI statement's new transactions to the ledger.
  Future<void> addStatementTransactions(Future<void> Function() add) =>
      _manageData(add);

  /// Deletes everything on this phone; the Drive copy stays.
  Future<void> eraseDevice() => _manageData(engine.eraseDevice);

  /// Deletes the synced copy from Google Drive and turns sync off.
  Future<void> eraseDrive() => _manageData(() async {
    await engine.eraseDrive();
    await _background.disable();
  });

  /// Uploads wait while [action] runs; screens reload afterwards.
  Future<void> _manageData(Future<void> Function() action) async {
    if (managingData || restoring || connecting || changingEncryption) {
      throw StateError('Sync is busy. Try again shortly.');
    }
    managingData = true;
    _notify();
    try {
      await _check;
      await action();
      onRestored?.call();
    } finally {
      managingData = false;
      try {
        await refresh();
        // Deleting this phone's data or importing a file turns sync off.
        if (status?.enabled != true) await _background.disable();
      } catch (_) {
        // The next tick refreshes the status.
      }
      unawaited(_tick(force: true));
    }
  }

  Future<void> disconnect() async {
    if (connecting ||
        changingEncryption ||
        managingData ||
        restoring ||
        activatingPreview)
      return;
    connecting = true;
    _notify();
    try {
      await _background.disable().catchError((Object _) {});
      await _check;
      await repository.disconnect();
      engine.close();
      actionError = null;
      await refresh();
    } catch (_) {
      actionError = 'Could not pause sync. Please try again.';
      _notify();
    } finally {
      connecting = false;
      _notify();
    }
  }

  /// Turns sync off and forgets the connected Google account.
  Future<void> signOut() async {
    if (connecting ||
        changingEncryption ||
        managingData ||
        restoring ||
        activatingPreview)
      return;
    connecting = true;
    _notify();
    try {
      await _background.disable().catchError((Object _) {});
      await _check;
      final subject = await repository.subject();
      await repository.signOut();
      await _authorization.forgetSession();
      engine.close();
      _requiresConsent = false;
      _lastSessionLookup = null;
      _lastProfileRefresh = null;
      _lastPull = null;
      if (subject != null) await engine.keyStore.forget(subject);
      pinRequired = null;
      _uploadsHeld = false;
      _restoreEncryption = null;
      _selectedBackupMirror = null;
      scopeError = null;
      previewError = null;
      actionError = null;
      await refresh();
    } catch (_) {
      await refresh();
      actionError = 'Could not sign out. Please try again.';
      _notify();
    } finally {
      connecting = false;
      _notify();
    }
  }

  Future<void> syncNow() async {
    if (manualSyncing ||
        connecting ||
        restoring ||
        changingEncryption ||
        uploadsHeld ||
        !supported) {
      return;
    }
    manualSyncing = true;
    actionError = null;
    _notify();
    final stopwatch = Stopwatch()..start();
    try {
      await _tick(force: true, full: true);
      // Nothing pending still means this device is confirmed up to date —
      // show that as of now rather than leaving the last real upload's time.
      if (status?.enabled == true &&
          status?.pending == 0 &&
          status?.error == null &&
          actionError == null &&
          !needsAuthorization) {
        await repository.touchLastSynced();
        await refresh();
      }
      unawaited(_refreshProfile());
      final remaining = const Duration(milliseconds: 500) - stopwatch.elapsed;
      if (!remaining.isNegative) await Future<void>.delayed(remaining);
    } finally {
      manualSyncing = false;
      _notify();
    }
  }

  /// Best-effort: picks up a changed Google name/photo. Never blocks or fails
  /// the actual sync, which is why errors here are swallowed.
  DateTime? _lastProfileRefresh;
  Future<void> _refreshProfile() async {
    final email = status?.email;
    final last = _lastProfileRefresh;
    if (!supported ||
        email == null ||
        needsAuthorization ||
        offline ||
        (last != null &&
            DateTime.now().difference(last) < const Duration(hours: 1)))
      return;
    _lastProfileRefresh = DateTime.now();
    DriveClient? client;
    try {
      final token = await _authorization
          .token(email: email)
          .timeout(const Duration(seconds: 10));
      client = DriveClient(
        token,
        rejectToken: (token) => _authorization.forgetSession(token: token),
      );
      final account = await client.account();
      final displayName = account['name'];
      final rawPictureUrl = account['picture'];
      final pictureUrl =
          rawPictureUrl is String &&
              Uri.tryParse(rawPictureUrl)?.hasScheme == true
          ? rawPictureUrl
          : null;
      // Google reuses the same URL when a user changes their photo, so the
      // disk cache can't tell the file went stale on its own — evict it.
      if (pictureUrl != null) {
        await CachedNetworkImage.evictFromCache(pictureUrl);
      }
      await repository.updateProfile(
        email,
        displayName: displayName is String && displayName.trim().isNotEmpty
            ? displayName.trim()
            : null,
        pictureUrl: pictureUrl,
      );
      await refresh();
    } catch (_) {
      // Stale name/photo is fine until the next sync attempt.
    } finally {
      client?.close();
    }
  }

  bool get wallpaperBackupAvailable {
    final current = status;
    return current?.enabled == true &&
        current?.email != null &&
        !needsAuthorization &&
        !offline &&
        !uploadsHeld &&
        current?.accountChangePending != true &&
        current?.encryption == null &&
        current?.peerEncryption == null &&
        !changingEncryption &&
        !connecting &&
        !restoring &&
        !managingData &&
        pinRequired == null;
  }

  Future<T> _wallpaperDrive<T>(
    Future<T> Function(DriveClient, String, String) action,
  ) async {
    if (!wallpaperBackupAvailable)
      throw StateError(
        'Connect Drive and use unencrypted backup before managing wallpaper.',
      );
    final email = status!.email!;
    final token = await _authorization.token(email: email);
    final client = DriveClient(token);
    try {
      final account = await client.account();
      final subject = account['sub'];
      if (subject is! String ||
          account['email'] != email ||
          account['email_verified'] != true ||
          !await repository.matchesSubject(subject) ||
          status?.email != email ||
          !wallpaperBackupAvailable) {
        throw StateError('Google account changed. Try again.');
      }
      final result = await action(
        client,
        syncOwner(subject),
        kIsWeb ? 'web' : 'mobile',
      );
      if (status?.email != email ||
          !wallpaperBackupAvailable ||
          !await repository.matchesSubject(subject))
        throw StateError('Google account changed. Try again.');
      return result;
    } finally {
      client.close();
    }
  }

  Future<void> _autoWallpaper({required bool force}) async {
    final controller = appearance;
    if (controller == null ||
        !wallpaperBackupAvailable ||
        !_foreground ||
        !ProController.instance.featuresUnlocked ||
        controller.previewEnd(PreviewLook.wallpaper) != null)
      return;
    final now = DateTime.now();
    if (_wallpaperEmail != status?.email) {
      _wallpaperEmail = status?.email;
      _wallpaperNext = null;
    }
    if (_wallpaperNext != null && now.isBefore(_wallpaperNext!)) return;
    _wallpaperNext = now.add(const Duration(minutes: 1));
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPreference = prefs.getString('aurora_wallpaper');
      final saved =
          savedPreference != null &&
              AuroraWallpaper.exists(savedPreference, prefs)
          ? savedPreference
          : null;
      final choice = WallpaperSyncLocal.read(prefs);
      final subject = await repository.subject();
      if (subject == null) return;
      final owner = syncOwner(subject);
      final action = WallpaperSyncLocal.action(prefs, choice, saved, owner);
      if (action == WallpaperSyncAction.none) return;
      if (action == WallpaperSyncAction.suppress) {
        if (choice?.owner == null && choice != null)
          await WallpaperSyncLocal.replace(
            prefs,
            choice,
            choice.linked(owner, pending: false),
          );
        await WallpaperSyncLocal.setSuppressed(prefs, owner, true);
        return;
      }
      // The Drive wrapper re-verifies OAuth identity, not just local metadata.
      await _wallpaperDrive((client, verified, slot) async {
        if (verified != owner ||
            !WallpaperSyncLocal.same(prefs, choice) ||
            prefs.getString('aurora_wallpaper') != savedPreference)
          return;
        if (action == WallpaperSyncAction.upload) {
          final current = choice!;
          final linked = current.linked(owner, pending: true);
          if (!await WallpaperSyncLocal.replace(prefs, current, linked)) return;
          final bytes = await AuroraWallpaper.normalize(
            await AuroraWallpaper.readBytes(saved!),
          );
          final digest = md5.convert(bytes).toString();
          if (!WallpaperSyncLocal.same(prefs, linked) ||
              prefs.getString('aurora_wallpaper') != savedPreference)
            return;
          final remote = await client.latestWallpaper(owner, slot);
          if (!WallpaperSyncLocal.same(prefs, linked) ||
              prefs.getString('aurora_wallpaper') != savedPreference ||
              !wallpaperBackupAvailable ||
              controller.previewEnd(PreviewLook.wallpaper) != null ||
              await repository.subject() != subject)
            return;
          if (remote?.digest != digest)
            await client.uploadWallpaper(owner, slot, bytes);
          await WallpaperSyncLocal.replace(
            prefs,
            linked,
            linked.linked(owner, pending: false, digest: digest),
          );
          if (WallpaperSyncLocal.same(prefs, linked))
            await WallpaperSyncLocal.setSuppressed(prefs, owner, false);
        } else {
          final remote = await client.latestWallpaper(owner, slot);
          if (remote == null ||
              (saved != null && remote.digest == choice?.digest))
            return;
          final bytes = await client.downloadWallpaper(remote);
          if (!WallpaperSyncLocal.same(prefs, choice) ||
              prefs.getString('aurora_wallpaper') != savedPreference ||
              !wallpaperBackupAvailable ||
              controller.previewEnd(PreviewLook.wallpaper) != null ||
              await repository.subject() != subject)
            return;
          final path = await AuroraWallpaper.saveBytes(bytes);
          if (!WallpaperSyncLocal.same(prefs, choice) ||
              prefs.getString('aurora_wallpaper') != savedPreference ||
              !wallpaperBackupAvailable ||
              controller.previewEnd(PreviewLook.wallpaper) != null ||
              await repository.subject() != subject) {
            await AuroraWallpaper.delete(path);
            return;
          }
          await controller.setWallpaper(path, syncOrigin: true);
          if (!WallpaperSyncLocal.same(prefs, choice) ||
              !wallpaperBackupAvailable ||
              await repository.subject() != subject) {
            // Account/selection changed during preference commit. Do not
            // retain a restored photo for an unrelated current account.
            if (prefs.getString('aurora_wallpaper') == path &&
                WallpaperSyncLocal.same(prefs, choice)) {
              await controller.setWallpaper(saved, syncOrigin: true);
              await AuroraWallpaper.delete(path);
            }
            return;
          }
          await WallpaperSyncLocal.select(prefs, path, owner);
          final committed = WallpaperSyncLocal.read(prefs);
          if (committed?.path == path)
            await WallpaperSyncLocal.replace(
              prefs,
              committed,
              committed!.linked(owner, pending: false, digest: remote.digest),
            );
          if (prefs.getString('aurora_wallpaper') == path &&
              WallpaperSyncLocal.read(prefs)?.path == path)
            await AuroraWallpaper.tidy(keep: path);
        }
      });
      if (wallpaperSyncError != null) {
        wallpaperSyncError = null;
        _notify();
      }
    } catch (_) {
      if (wallpaperSyncError == null) {
        wallpaperSyncError =
            'Wallpaper sync will retry. Local wallpaper is kept.';
        _notify();
      }
    }
  }

  Future<void> backupWallpaper(Uint8List png) =>
      _wallpaperDrive((client, owner, slot) async {
        final prefs = await SharedPreferences.getInstance();
        final path = prefs.getString('aurora_wallpaper');
        await client.uploadWallpaper(owner, slot, png);
        if (path != null && prefs.getString('aurora_wallpaper') == path) {
          final choice = await WallpaperSyncLocal.select(prefs, path, owner);
          await WallpaperSyncLocal.replace(
            prefs,
            choice,
            choice.linked(
              owner,
              pending: false,
              digest: md5.convert(png).toString(),
            ),
          );
        }
      });
  Future<Uint8List?> restoreWallpaper() => _wallpaperDrive(
    (client, owner, slot) => client.restoreWallpaper(owner, slot),
  );

  Future<void> markWallpaperRestored(
    String path,
    Uint8List original, {
    String? expectedEmail,
  }) async {
    if (status?.email != expectedEmail) return;
    final owner = await _selectionOwner();
    final prefs = await SharedPreferences.getInstance();
    if (status?.email != expectedEmail) return;
    if (owner == null ||
        owner == 'unverified' ||
        prefs.getString('aurora_wallpaper') != path)
      return;
    final choice = await WallpaperSyncLocal.select(prefs, path, owner);
    await WallpaperSyncLocal.replace(
      prefs,
      choice,
      choice.linked(
        owner,
        pending: false,
        digest: md5.convert(original).toString(),
      ),
    );
  }

  String describeError(Object error, String fallback) => switch (error) {
    DriveSyncException(:final message) => message,
    BackupEncryptionException(:final message) => message,
    StateError(:final message) => message,
    PlatformException(code: 'authorization_required') => _reconnectMessage,
    _ => fallback,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    final notifications = engine.progress is SyncNotifications
        ? engine.progress as SyncNotifications
        : null;
    if (state == AppLifecycleState.resumed) {
      notifications?.cameBack();
      unawaited(refresh());
      unawaited(_tick(force: true));
    }
    if (state == AppLifecycleState.paused && status?.enabled == true) {
      // Shows an upload still running, or edits not up yet, until they are.
      notifications?.leftApp(waiting: status?.pending ?? 0);
      // Edits not up yet go up even if the app is swiped away. With
      // nothing waiting, the periodic job covers pulling.
      unawaited(() async {
        try {
          await refresh();
          if ((status?.pending ?? 0) > 0 || uploading) {
            await _background.enqueue();
          }
        } catch (_) {}
      }());
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _connectivity?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// The Pro page can invoke the exact existing Google backup sign-in flow
/// from anywhere, without creating a second controller or session.
class SyncScope extends InheritedNotifier<SyncController> {
  const SyncScope({
    super.key,
    required SyncController controller,
    required super.child,
  }) : super(notifier: controller);

  static SyncController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SyncScope>()?.notifier;
}
