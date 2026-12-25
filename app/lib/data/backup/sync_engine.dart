import 'dart:async';
import 'dart:math';

import 'package:drive_authorization/drive_authorization.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'drive_client.dart';
import 'backup_encryption.dart';
import 'backup_key_store.dart';
import 'sync_repository.dart';
import 'sync_notifications.dart';
import 'sync_restore.dart';
import 'sync_sections.dart';
import 'sync_scope.dart';
import 'pro_preview.dart';

typedef OpenMirrorTransport = Future<MirrorTransport> Function(String email);

class SyncEngine {
  SyncEngine(
    this.repository, {
    OpenMirrorTransport? openTransport,
    BackupKeyStore? keyStore,
    this.progress,
    Future<PlaySyncVerification?> Function()? verification,
    int Function()? now,
  }) : _verification = verification ?? PlaySyncVerification.read,
       _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
       _allowUnbound = openTransport != null,
       _openTransport = openTransport ?? _googleTransport,
       keyStore = keyStore ?? const SecureBackupKeyStore();
  final BackupKeyStore keyStore;
  final Future<PlaySyncVerification?> Function() _verification;
  final int Function() _now;
  final bool _allowUnbound;

  /// Told how each upload goes, e.g. to show it as a notification.
  final UploadProgress? progress;
  final SyncRepository repository;
  final OpenMirrorTransport _openTransport;

  static Future<MirrorTransport> _googleTransport(String email) async {
    final authorization = DriveAuthorization();
    Future<String> token() =>
        authorization.token(email: email).timeout(const Duration(seconds: 45));
    var accessToken = await token();
    return DriveClient(
      accessToken,
      rejectToken: (token) => authorization.forgetSession(token: token),
      refreshToken: () async {
        await authorization.forgetSession(token: accessToken);
        return accessToken = await token();
      },
    );
  }

  /// The connection to Drive, kept between checks: a check every minute
  /// then neither asks Google for a token nor sets up a new secure
  /// connection each time. Dropped when the account changes or a request
  /// fails, so the next check starts afresh.
  _SharedTransport? _shared;
  ({String email, Future<_SharedTransport> future})? _opening;
  var _openings = 0;

  Future<_SharedTransport> _sharedTransport(String email) {
    final current = _shared;
    if (current != null && current.email == email) return Future.value(current);
    if (current != null) _retire(current);
    final opening = _opening;
    if (opening != null && opening.email == email) return opening.future;
    final generation = ++_openings;
    final future = Future.sync(() => _openTransport(email)).then((transport) {
      final shared = _SharedTransport(email, transport);
      // Asked for another account meanwhile: used once, then closed.
      if (generation == _openings) {
        _shared = shared;
      } else {
        shared.retired = true;
      }
      return shared;
    });
    _opening = (email: email, future: future);
    future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (generation == _openings) _opening = null;
    });
    return future;
  }

  void _retire(_SharedTransport shared) {
    shared.retired = true;
    if (identical(_shared, shared)) _shared = null;
    if (shared.users == 0) shared.transport.close();
  }

  /// Runs [use] with the shared connection for [email].
  Future<T> _withTransport<T>(
    String email,
    Future<T> Function(MirrorTransport transport) use,
  ) async {
    final shared = await _sharedTransport(email);
    shared.users++;
    try {
      await _verifyTransport(shared.transport);
      return await use(shared.transport);
    } catch (_) {
      _retire(shared);
      rethrow;
    } finally {
      shared.users--;
      if (shared.retired && shared.users == 0) shared.transport.close();
    }
  }

  Future<void> _verifyTransport(MirrorTransport transport) async {
    final access = await repository.scopeAccess();
    final subject = await repository.subject();
    if (access == null) {
      if (!_allowUnbound)
        throw const DriveSyncException(
          'Reconnect Google Drive to prepare this device.',
        );
      return;
    }
    if (subject == null || access.owner != syncOwner(subject)) {
      throw const DriveSyncException(
        'Sync account changed. Reconnect Google Drive.',
      );
    }
    if (transport is DriveClient) await transport.verifySubject(subject);
  }

  static const proofCheckEvery = Duration(minutes: 10);
  static const proofPublishEvery = Duration(hours: 12);

  /// Check proof occasionally, not on each upload. A failed check retains
  /// only a previously verified proof until its original expiry.
  Future<void> _refreshProof(
    MirrorTransport transport,
    String subject,
    String mirror, {
    bool force = false,
  }) async {
    await _guardLink(subject, mirror, () => repository.reconcileScope(_now()));
    final access = await repository.scopeAccess();
    if (access == null || transport is! SyncProofTransport) return;
    final proofTransport = transport as SyncProofTransport;
    final checked = _now();
    if (!force && checked - access.lastChecked < proofCheckEvery.inMilliseconds)
      return;
    if (transport is ProPreviewTransport) {
      try {
        await _observePreview(
          transport as ProPreviewTransport,
          subject,
          mirror,
        );
      } catch (_) {
        // No fresh marker can be fabricated by a failed read. A previously
        // verified timestamp continues only until its original expiry.
      }
    }
    try {
      if (access.publishAllowed && !access.web) {
        final lease = newLeaseOwner();
        // Serializes publisher writes across foreground and WorkManager.
        // An existing upload wins; retry publication on the next proof check.
        if (await repository.acquire(lease, force: true)) {
          try {
            final current = await repository.scopeAccess();
            final verification = await _verification();
            if (current != null &&
                current.publishAllowed &&
                current.owner == access.owner &&
                verification != null &&
                verification.recent(checked) &&
                (verification.owned || current.publishedAt > 0) &&
                verification.at > current.publishedAt &&
                (verification.owned != current.publishActive ||
                    verification.at - current.publishedAt >=
                        proofPublishEvery.inMilliseconds)) {
              await _guardLink(subject, mirror, () async {});
              final id = await proofTransport.publishSyncProof(
                SyncEntitlement(
                  owner: current.owner,
                  publisher: current.publisher,
                  verifiedAt: verification.at,
                  active: verification.owned,
                ),
                fileId: current.proofFileId,
              );
              await _guardLink(
                subject,
                mirror,
                () => repository.savePublishedProof(id, verification),
              );
            }
          } finally {
            await repository.release(lease);
          }
        }
      }
      final proofs = await proofTransport.listSyncProofs();
      final expiry = SyncEntitlement.latestExpiry(
        proofs,
        access.owner,
        checked,
      );
      await _guardLink(
        subject,
        mirror,
        () => repository.saveProofExpiry(expiry, checked),
      );
    } catch (_) {
      // A temporary entitlement read error does not block same-scope reads
      // or uploads, and cannot renew a cached expiry.
      await _guardLink(
        subject,
        mirror,
        () => repository.reconcileScope(_now()),
      );
    }
  }

  /// Explicit activation uses the same verified Google subject and transport
  /// as backups. Checking on ordinary sign-in never creates a marker.
  Future<ProPreviewRecord?> checkProPreview({bool activate = false}) async {
    final status = await repository.status();
    final subject = await repository.subject();
    final mirror = await repository.mirrorId();
    if (!status.enabled ||
        status.restorePending ||
        subject == null ||
        status.email == null) {
      throw const DriveSyncException('Connect your Google account first.');
    }
    return _withTransport(status.email!, (transport) async {
      if (transport is! ProPreviewTransport) {
        throw const DriveSyncException(
          'Pro preview is unavailable on this device.',
        );
      }
      final previewTransport = transport as ProPreviewTransport;
      return _observePreview(
        previewTransport,
        subject,
        mirror,
        activate: activate,
      );
    });
  }

  Future<ProPreviewRecord?> _observePreview(
    ProPreviewTransport transport,
    String subject,
    String mirror, {
    bool activate = false,
  }) async {
    final owner = syncOwner(subject);
    final old = await ProPreviewCache.read(owner);
    var started = await transport.listProPreviewStart(owner);
    if (activate && started == null && old == null) {
      await _guardLink(subject, mirror, () async {});
      started = await transport.createProPreview(owner);
    }
    return _guardLink(subject, mirror, () async {
      final at = _now();
      final record = await ProPreviewCache.observe(owner, started, at);
      await repository.reconcileScope(at);
      return record;
    });
  }

  Future<bool> enableCombined() async {
    final status = await repository.status();
    final subject = await repository.subject(),
        mirror = await repository.mirrorId();
    final access = await repository.scopeAccess();
    if (!status.enabled ||
        status.restorePending ||
        subject == null ||
        access == null)
      return false;
    final verification = access.web ? null : await _verification();
    final publish =
        access.publishAllowed ||
        (verification != null &&
            verification.owned &&
            verification.recent(_now()));
    return _withTransport(status.email!, (transport) async {
      await _guardLink(
        subject,
        mirror,
        () => repository.authorizeScope(
          consent: access.consent,
          publish: publish,
          now: _now(),
        ),
      );
      await _refreshProof(transport, subject, mirror, force: true);
      return _guardLink(subject, mirror, () async {
        final current = await repository.scopeAccess();
        if (current == null || !current.hasCombinedEntitlement(_now()))
          return false;
        await repository.authorizeScope(
          consent: true,
          publish: publish,
          now: _now(),
        );
        return true;
      });
    });
  }

  Future<void> checkCombined() async {
    final status = await repository.status();
    final subject = await repository.subject(),
        mirror = await repository.mirrorId();
    if (!status.enabled || status.restorePending || subject == null) return;
    await _withTransport(
      status.email!,
      (transport) => _refreshProof(transport, subject, mirror, force: true),
    );
  }

  Future<void> disableCombined() async {
    final access = await repository.scopeAccess();
    await repository.authorizeScope(
      consent: false,
      publish: access?.publishAllowed ?? false,
      now: _now(),
    );
  }

  bool _restorable(MirrorFile file, SyncScopeAccess? access) => access == null
      ? file.scope == null
      : file.scope == null || file.owner == access.owner;

  Future<List<SyncBackupChoice>> deviceBackups() async {
    final status = await repository.status();
    final local = await repository.recoveryCopies();
    if (!status.enabled) return local;
    final access = await repository.scopeAccess();
    try {
      return await _withTransport(status.email!, (transport) async {
        final files = (await transport.listFiles())
            .where((f) => _restorable(f, access))
            .toList();
        return [
          ...local,
          for (final phone in drivePhones(files))
            if (phone.sections.isNotEmpty ||
                phone.single != null ||
                phone.legacy.isNotEmpty)
              _backupChoice(phone, access),
        ];
      });
    } catch (_) {
      if (local.isNotEmpty)
        return local; // available offline, never hide recovery
      rethrow;
    }
  }

  SyncBackupChoice _backupChoice(DrivePhone phone, SyncScopeAccess? access) {
    final sample =
        phone.sections.values.firstOrNull ?? phone.single ?? phone.legacy.first;
    final sections = phone.sections.values
        .where(
          (f) =>
              f.section?.startsWith('transactions/') == true &&
              !f.section!.contains('/deleted/'),
        )
        .toList();
    final count = sections.isEmpty
        ? null
        : sections.fold<int>(0, (n, f) => n + (f.rows ?? 0));
    final label = sample.scope == null
        ? 'Older backup'
        : sample.scope == access?.scope
        ? 'Current sync scope'
        : sample.scope!.startsWith('w:')
        ? 'Web browsers'
        : 'Another device';
    return SyncBackupChoice(
      mirrorId: phone.mirrorId,
      label: sample.deviceName ?? label,
      updatedAt: phone.updated,
      scopeLabel: label,
      transactions: count,
    );
  }

  /// Closes the kept connection (e.g. when a background run ends).
  void close() {
    _openings++;
    _opening = null;
    if (_shared case final shared?) _retire(shared);
  }

  /// The newest backup on the connected account from another installation.
  Future<SyncBackup?> findBackup({
    bool requirePin = false,
    String? selectedMirrorId,
  }) async {
    if (selectedMirrorId?.startsWith('recovery:') == true)
      return repository.recoveryCopy(selectedMirrorId!);
    final status = await repository.status();
    if (!status.enabled) return null;
    final subject = await repository.subject();
    final keys = <String, BackupKey>{};
    final access = await repository.scopeAccess();
    final retired = await repository.retiredWriters();
    return _withTransport(status.email!, (transport) async {
      final backup = await findLatestBackup(
        transport,
        excludeMirrorId: selectedMirrorId == null
            ? await repository.mirrorId()
            : null,
        selectedMirrorId: selectedMirrorId,
        include: (file) => selectedMirrorId != null
            ? _restorable(file, access)
            : !retired.contains(file.mirrorId) &&
                  (access == null
                      ? file.scope == null
                      : access.canRead(file.owner, file.scope, _now())),
        keyLookup: (configuration) async {
          if (requirePin || subject == null) return null;
          if (keys.containsKey(configuration.encoded)) {
            return keys[configuration.encoded];
          }
          final key = await keyStore.read(subject, configuration);
          if (key != null) keys[configuration.encoded] = key;
          return key;
        },
      );
      if (backup == null || access == null) return backup;
      return SyncBackup(
        mirrorId: backup.mirrorId,
        updatedAt: backup.updatedAt,
        schemaVersion: backup.schemaVersion,
        tables: backup.tables,
        encryption: backup.encryption,
        versions: backup.versions,
        bases: backup.bases,
        device: backup.device,
        fromDrive: backup.fromDrive,
        counts: backup.counts,
        files: backup.files,
        sourceOwner: access.owner,
      );
    });
  }

  /// How long a check lists only files changed since the last one, and how
  /// far back each looks, to catch an upload Drive stamped as the previous
  /// listing ran. A full listing then catches anything missed.
  static const fullListingEvery = Duration(hours: 1);
  static const listingOverlap = Duration(minutes: 2);

  /// Merges every other phone's files that changed since they were last
  /// merged here, and returns how many records changed here (0: nothing new).
  ///
  /// A check reads Drive's change log since the previous one, which shows a
  /// file the moment it's uploaded (without one, it lists the files changed
  /// since, by Drive's own clock). Every so often, and when [full], it also
  /// lists all of them. Only files with a newer upload number than the one
  /// merged are downloaded.
  /// A pull can overlap another tab or Android WorkManager. Validate the
  /// account and mirror in the same DB transaction as each local write, so
  /// an old response cannot merge data or advance a new account's cursor.
  Future<T> _guardLink<T>(
    String subject,
    String mirror,
    Future<T> Function() action,
  ) => repository.db.transaction(() async {
    final status = await repository.status();
    if (!status.enabled ||
        status.restorePending ||
        await repository.subject() != subject ||
        await repository.mirrorId() != mirror) {
      throw const DriveSyncException(
        'Sync account changed. Try syncing again.',
      );
    }
    return action();
  });

  Future<T> _guardScoped<T>(
    String subject,
    String mirror,
    SyncScopeAccess? expected,
    bool cross,
    Future<T> Function() action,
  ) => _guardLink(subject, mirror, () async {
    final current = await repository.scopeAccess();
    if (current?.scope != expected?.scope ||
        current?.owner != expected?.owner ||
        (current?.combined(_now()) ?? false) != cross) {
      throw const DriveSyncException('Sync scope changed. Try syncing again.');
    }
    return action();
  });

  Future<int> pull({bool full = false}) async {
    final link = await repository.db.transaction(
      () async => (
        status: await repository.status(),
        subject: await repository.subject(),
        mirror: await repository.mirrorId(),
      ),
    );
    final status = link.status;
    final subject = link.subject;
    if (!status.enabled || status.restorePending || subject == null) return 0;
    final own = link.mirror;
    return _withTransport(status.email!, (transport) async {
      await _refreshProof(transport, subject, own);
      final access = await repository.scopeAccess();
      final cross = access?.combined(_now()) ?? false;
      Future<T> guard<T>(Future<T> Function() action) =>
          _guardScoped(subject, own, access, cross, action);
      await guard(() async {});
      final listing = await repository.listState();
      final listAll =
          full ||
          listing.cursor == null ||
          DateTime.now().difference(listing.listedAt) > fullListingEvery;
      final feed = transport is ChangeFeed ? transport as ChangeFeed : null;
      final token = await repository.changesToken();
      List<MirrorFile> files;
      String? nextToken;
      if (feed != null && token != null && !listAll) {
        // What changed since the last check, shown the moment it's uploaded.
        try {
          (files, nextToken) = await feed.changesSince(token);
        } on DriveChangeTokenExpired {
          // Rescan only for an explicitly invalid cursor. Reconnect and quota
          // failures retain it, including changes not yet visible in search.
          await guard(() => repository.saveChangesToken(null));
          return pull(full: true);
        }
      } else {
        // Taken before listing, so nothing uploaded meanwhile is missed.
        final start = feed == null ? null : await feed.startToken();
        final listed = await transport.listFiles(
          modifiedAfter: listAll
              ? null
              : listing.cursor!.subtract(listingOverlap),
        );
        // A search can lag behind a just-uploaded file; the change log
        // can't, so its entries are added in too.
        (List<MirrorFile>, String)? recent;
        if (feed != null && token != null) {
          try {
            recent = await feed.changesSince(token);
          } on DriveChangeTokenExpired {
            recent = null; // Invalid cursor: use the full listing.
          }
        }
        final byId = <String, MirrorFile>{for (final f in listed) f.id: f};
        for (final f in recent?.$1 ?? const <MirrorFile>[]) {
          final known = byId[f.id];
          if (known == null || f.sequence > known.sequence) byId[f.id] = f;
        }
        files = byId.values.toList();
        nextToken = recent?.$2 ?? start;
      }
      await guard(() async {});
      // Apply scope policy before considering encryption, cleanup, peer
      // versions, or any download. Legacy mirrors are explicit restores only.
      final retired = await repository.retiredWriters();
      files = files
          .where(
            (f) =>
                !retired.contains(f.mirrorId) &&
                (access == null
                    ? f.scope == null
                    : access.canRead(f.owner, f.scope, _now())),
          )
          .toList();
      DateTime? cursor;
      for (final file in files) {
        if (cursor == null || file.modified.isAfter(cursor)) {
          cursor = file.modified;
        }
      }
      if (listAll) await _cleanUpOwn(transport, files, own);
      // The newest encryption choice among the phones applies to all.
      try {
        await _followEncryption(
          transport,
          access == null
              ? files
              : files.where((f) => f.scope == access.scope).toList(),
          own,
          subject,
          access,
          cross,
        );
      } on StateError {
        // Busy (an upload finishing): tried again on the next check.
      }

      final peers = await repository.peers();
      final peersNewest = await repository.peersNewest();
      final keys = <String, BackupKey?>{};
      Future<BackupKey?> lookup(BackupEncryption configuration) async {
        return keys[configuration.encoded] ??= await keyStore.read(
          subject,
          configuration,
        );
      }

      Future<int> merge(String name, int sequence, SyncBackup data) {
        if (data.schemaVersion > repository.db.schemaVersion) {
          throw const DriveSyncException(
            'Update SimpleMoney to sync with your other phone.',
          );
        }
        return guard(() => repository.mergeSnapshot(name, sequence, data));
      }

      // What to download and merge, in the order it's merged.
      DriveSyncException? readError;
      Future<SyncBackup?> readPeer(
        Future<SyncBackup?> Function() read, {
        MirrorFile? file,
      }) async {
        final fromCross =
            access != null &&
            file?.scope != null &&
            file!.scope != access.scope;
        Future<void> requestPin(BackupEncryption configuration) async {
          await guard(() async {
            final waiting = await repository.peerEncryption();
            if (waiting == null || waiting.config == configuration) {
              await repository.setPeerEncryption(
                configuration,
                at: file?.encryptionAt ?? 0,
                cross: fromCross,
              );
            }
          });
        }

        try {
          final data = await read();
          // Never import a cross-scope encrypted record into a plaintext
          // backup. The user can unlock and enable protection explicitly.
          if (fromCross &&
              data?.encryption != null &&
              (await repository.status()).encryption == null) {
            await requestPin(data!.encryption!);
            return null;
          }
          return data;
        } on BackupPinRequired catch (error) {
          await requestPin(error.configuration);
          return null;
        } on BackupEncryptionException {
          readError ??= const DriveSyncException(
            'An encrypted sync file could not be verified. Sync will retry.',
          );
        } on DriveSyncException catch (error) {
          if (error.message.startsWith('Update') ||
              error.message.startsWith('Sync scope changed') ||
              error.message.startsWith('Sync account changed'))
            rethrow;
          readError ??= error;
        } on FormatException {
          readError ??= const DriveSyncException(
            'A sync file could not be decoded. Sync will retry.',
          );
        } on TypeError {
          readError ??= const DriveSyncException(
            'A sync file could not be read. Sync will retry.',
          );
        }
        return null;
      }

      final reads =
          <
            ({String name, int sequence, Future<SyncBackup?> Function() read})
          >[];
      for (final phone in drivePhones(files, excludeMirrorId: own)) {
        final sections = phone.sections.entries.toList()
          ..sort((a, b) => compareSections(a.key, b.key));
        for (final MapEntry(key: section, value: file) in sections) {
          final name = '${phone.mirrorId}/$section';
          final merged = peers[name];
          if (merged != null && file.sequence <= merged) continue;
          // Re-uploaded with nothing newer than what was merged from it
          // (a day folded into its month, a restore, new encryption): the
          // listing says so, and the file isn't downloaded.
          if (merged != null &&
              file.newest != null &&
              file.newest! <= (peersNewest[name] ?? 0)) {
            await guard(() => repository.markMerged(name, file.sequence));
            continue;
          }
          reads.add((
            name: name,
            sequence: file.sequence,
            read: () =>
                readPeer(() => readFile(transport, file, lookup), file: file),
          ));
        }
        // A phone on the previous version: its single file.
        if (phone.single case final single?) {
          final name = '${phone.mirrorId}/';
          if (single.sequence > (peers[name] ?? 0)) {
            reads.add((
              name: name,
              sequence: single.sequence,
              read: () => readPeer(
                () => readFile(transport, single, lookup),
                file: single,
              ),
            ));
          }
        }
        // An older version's chain: only whole listings show all of it.
        if (listAll && phone.legacy.isNotEmpty) {
          final end = chainEnd(phone.legacy);
          if (end > (peers[phone.mirrorId] ?? 0)) {
            reads.add((
              name: phone.mirrorId,
              sequence: end,
              read: () =>
                  readPeer(() => readChain(transport, phone.legacy, lookup)),
            ));
          }
        }
      }
      var changed = 0;
      await downloadAhead(reads, (read) => read.read(), (read, data) async {
        if (data == null) return;
        changed += await merge(read.name, read.sequence, data);
      });
      // A Drive cursor acknowledges the whole page. Keep it until each
      // downloadable change has been read, even if other files succeeded.
      if (readError case final error?) {
        if (full) throw error;
        return changed;
      }
      await guard(() async {
        await repository.saveListState(cursor, full: listAll);
        if (nextToken != null) await repository.saveChangesToken(nextToken);
      });
      return changed;
    });
  }

  /// How many files download at once while earlier ones are merged.
  static const downloadsAhead = 4;

  /// Runs [read] for [items], up to [downloadsAhead] at a time, and hands
  /// each result to [use] in the items' order, one at a time: the waiting
  /// is for the network, so it overlaps with merging what has arrived.
  static Future<void> downloadAhead<T, R>(
    List<T> items,
    Future<R> Function(T item) read,
    Future<void> Function(T item, R result) use,
  ) async {
    final started = <Future<R>?>[];
    for (var i = 0; i < items.length; i++) {
      while (started.length < items.length &&
          started.length < i + downloadsAhead) {
        final item = items[started.length];
        // Awaited in turn below; one stopped early isn't an unhandled error.
        final future = Future.sync(() => read(item))..ignore();
        started.add(future);
      }
      final result = await started[i]!;
      started[i] = null; // Merged: no need to keep it in memory.
      await use(items[i], result);
    }
  }

  /// Deletes what this phone no longer needs on Drive: the single file or
  /// batches an older version of it uploaded, once its sections are up, and
  /// section files it no longer tracks (e.g. a day file deleted mid-way).
  Future<void> _cleanUpOwn(
    MirrorTransport transport,
    List<MirrorFile> files,
    String own,
  ) async {
    if (!await repository.hasSectionFiles()) return;
    final mine = await repository.ownFileIds();
    for (final file in files) {
      if (file.mirrorId != own || mine.contains(file.id)) continue;
      try {
        await transport.deleteFile(file.id);
      } catch (_) {
        return; // Tried again on the next full listing.
      }
    }
  }

  /// Replaces the ledger with [backup]: an imported file, or synced data. A
  /// phone's section files are read one at a time, so a big ledger never
  /// has to fit in memory at once; then the next pull merges the others.
  Future<void> restore(
    SyncBackup backup, {
    bool confirmAccount = false,
  }) => _owning((owner) async {
    if (backup.fromDrive &&
        (await repository.status()).accountChangePending &&
        !confirmAccount)
      throw StateError(
        'Confirm the new Google Drive account before restoring.',
      );
    final subject = await repository.subject();
    final access = await repository.scopeAccess();
    if (backup.fromDrive &&
        access != null &&
        backup.sourceOwner != access.owner) {
      throw const DriveSyncException(
        'The backup belongs to another Google Drive account. Choose it again.',
      );
    }
    if (backup.encryption case final configuration?) {
      if (subject == null ||
          await keyStore.read(subject, configuration) == null) {
        throw BackupPinRequired(configuration);
      }
    }
    // A network failure half way through a multi-section restore must not
    // wipe local entries. Keep one SQLite transaction until every section
    // is verified; download-ahead bounds the number of sections in memory.
    await repository.db.transaction(() async {
      await repository.preserveUnsentRecovery();
      await repository.replaceLedger(owner, backup);
      if (backup.files.isNotEmpty) {
        final status = await repository.status();
        await _withTransport(status.email!, (transport) async {
          await downloadAhead(
            backup.files,
            (file) async {
              if (!_restorable(file, access))
                throw const DriveSyncException(
                  'Backup scope changed. Try again.',
                );
              return readFile(transport, file, (configuration) async {
                if (subject == null) return null;
                return keyStore.read(subject, configuration);
              });
            },
            (file, data) async {
              if (data.schemaVersion > repository.db.schemaVersion) {
                throw const DriveSyncException(
                  'Update SimpleMoney to use this data.',
                );
              }
              if (data.encryption case final config?) {
                await repository.protectRestoredData(owner, config);
              }
              await repository.mergeSnapshot(
                '${file.mirrorId}/${file.section}',
                file.sequence,
                data,
                quiet: true,
              );
            },
          );
        });
      }
      await repository.rotateScopedRestore();
      if (!backup.fromDrive && (await repository.status()).enabled)
        await repository.disconnect();
    });
  });

  Future<void> unlockEncryption(
    String pin,
    BackupEncryption configuration,
  ) async {
    final subject = await repository.subject();
    if (subject == null) throw StateError('Sign in to Google Drive first.');
    final key = await configuration.unlock(pin);
    await keyStore.save(subject, key);
  }

  Future<void> resumeUploads({
    BackupEncryption? encryption,
    bool confirmAccount = false,
  }) => _owning((owner) async {
    if (encryption != null) {
      final subject = await repository.subject();
      if (subject == null || await keyStore.read(subject, encryption) == null) {
        throw BackupPinRequired(encryption);
      }
    }
    await repository.resumeUploads(
      owner,
      encryption,
      confirmAccount: confirmAccount,
    );
  });

  /// Turns encryption on for the account. When another phone already did,
  /// [pin] must be that phone's PIN, and its key is used, so every phone
  /// reads every other phone's files; otherwise a new key is made from it.
  Future<void> enableEncryption(String pin) async {
    if (await repository.peerEncryption() case final peer?) {
      return joinEncryption(pin, peer: peer);
    }
    final key = await BackupEncryption.create(pin);
    await _owning((owner) async {
      final subject = await repository.subject();
      final status = await repository.status();
      if (subject == null || !status.enabled) {
        throw StateError('Sign in to Google Drive first.');
      }
      if (status.restorePending) {
        throw StateError('Finish restoring your backup first.');
      }
      // Persist the secret before atomically activating it and reseeding a full
      // mirror. A failed secure-storage write leaves the current backup intact.
      await keyStore.save(subject, key);
      await repository.changeEncryption(owner, key.configuration);
    });
  }

  /// Takes the encryption the account's other phones chose (see
  /// [SyncStatus.peerEncryption]), unlocked with their [pin]: their files
  /// can be read again, and this phone's go up with the same key.
  Future<void> joinEncryption(
    String pin, {
    ({BackupEncryption config, int at, bool cross})? peer,
  }) async {
    final chosen = peer ?? await repository.peerEncryption();
    if (chosen == null) {
      throw StateError('Your other phones don\'t use a PIN any more.');
    }
    final subject = await repository.subject(),
        mirror = await repository.mirrorId();
    if (subject == null) throw StateError('Sign in to Google Drive first.');
    final BackupKey key;
    try {
      key = await chosen.config.unlock(pin);
    } on BackupEncryptionException {
      throw const BackupEncryptionException(
        'That isn\'t the PIN your other phone uses. Try again.',
      );
    }
    await _owning(
      (owner) => _guardLink(subject, mirror, () async {
        final current = await repository.peerEncryption();
        if (current?.config != chosen.config ||
            current?.cross != chosen.cross) {
          throw StateError('The encrypted backup changed. Check it again.');
        }
        final access = await repository.scopeAccess();
        if (chosen.cross && access?.combined(_now()) != true) {
          throw StateError('All-device sync is not active.');
        }
        await keyStore.save(subject, key);
        if (chosen.cross && (await repository.status()).encryption != null) {
          // Unlock another scope's data without changing this scope's PIN.
          await repository.setPeerEncryption(null);
        } else {
          await repository.changeEncryption(
            owner,
            chosen.config,
            at: chosen.cross ? _now() : chosen.at,
          );
        }
      }),
    );
  }

  /// Makes this phone use the newest encryption choice among the account's
  /// phones, as their files' metadata tells: turned off elsewhere, it turns
  /// off here; turned on with a key this phone has, it switches to it; with
  /// one it doesn't have, it waits for that PIN ([SyncStatus.peerEncryption])
  /// and keeps uploading its own changes meanwhile. A choice made here that
  /// is newer is left for the others to follow.
  Future<void> _followEncryption(
    MirrorTransport transport,
    List<MirrorFile> files,
    String own,
    String subject,
    SyncScopeAccess? access,
    bool cross,
  ) async {
    Future<T> guard<T>(Future<T> Function() action) =>
        _guardScoped(subject, own, access, cross, action);
    await guard(() async {});
    MirrorFile? newest;
    for (final file in files) {
      final choice = file.encryption;
      if (file.mirrorId == own || choice == null) continue;
      final best = newest;
      final order = best == null
          ? 1
          : compareEncryptionChoices(
              (file.encryptionAt ?? 0, choice),
              (best.encryptionAt ?? 0, best.encryption!),
            );
      // The same choice: its smallest file, to read the key settings from.
      if (order > 0 || (order == 0 && (file.rows ?? 0) < (best!.rows ?? 0))) {
        newest = file;
      }
    }
    if (newest == null) return;
    final theirs = (newest.encryptionAt ?? 0, newest.encryption!);
    final status = await repository.status();
    if (status.restorePending) return;
    final mine = (
      await repository.encryptionAt(),
      encryptionFingerprint(status.encryption),
    );
    if (theirs.$2 == mine.$2) {
      if (theirs.$1 > mine.$1)
        await guard(() => repository.setEncryptionAt(theirs.$1));
      if (status.peerEncryption != null &&
          (await repository.peerEncryption())?.cross != true) {
        await guard(() => repository.setPeerEncryption(null));
      }
      return;
    }
    if (compareEncryptionChoices(theirs, mine) <= 0) return;
    if (theirs.$2 == 'off') {
      await _owning(
        (owner) => guard(
          () => repository.changeEncryption(owner, null, at: theirs.$1),
        ),
      );
      return;
    }
    final waiting = await repository.peerEncryption();
    BackupEncryption? config;
    if (waiting != null && encryptionFingerprint(waiting.config) == theirs.$2) {
      config = waiting.config;
    } else {
      config = backupBatchEncryption(await transport.download(newest.id));
      // Replaced while being read: tried again on the next check.
      if (config == null || encryptionFingerprint(config) != theirs.$2) return;
    }
    await guard(() async {});
    final key = await keyStore.read(subject, config);
    if (key != null) {
      final chosen = config;
      await _owning(
        (owner) => guard(
          () => repository.changeEncryption(owner, chosen, at: theirs.$1),
        ),
      );
    } else if (waiting == null ||
        waiting.at != theirs.$1 ||
        waiting.config != config) {
      await guard(() => repository.setPeerEncryption(config, at: theirs.$1));
    }
  }

  Future<void> disableEncryption(String pin) async {
    final configuration = (await repository.status()).encryption;
    if (configuration == null) return;
    await configuration.unlock(pin);
    await _owning((owner) async {
      if ((await repository.status()).encryption != configuration) {
        throw StateError('Backup settings changed. Try again.');
      }
      await repository.changeEncryption(owner, null);
    });
  }

  /// Deletes everything on this phone; categories go back to the defaults.
  /// The Drive copy is untouched, and sync turns off: left on, it would
  /// bring everything back from the other phones' files.
  Future<void> eraseDevice() => _owning((owner) async {
    await repository.db.transaction(() async {
      await repository.replaceLedger(
        owner,
        SyncBackup(
          mirrorId: 'erase',
          updatedAt: DateTime.now(),
          schemaVersion: 0,
          tables: const {},
        ),
        defaultCategories: true,
      );
      await repository.eraseRecoveryCopies();
      await repository.rotateScopedRestore(ignorePrior: false);
      if ((await repository.status()).enabled) await repository.disconnect();
    });
  });

  /// Turns sync off, then deletes every SimpleMoney file from the account's
  /// Drive. Turning sync on again uploads all of this phone's data.
  Future<void> eraseDrive() async {
    final email = (await repository.status()).email;
    if (email == null) throw StateError('Sign in to Google Drive first.');
    final access = await repository.scopeAccess();
    await _owning((owner) async {
      // Off before listing, so no upload can land after the wipe.
      await repository.disconnect();
      await _withTransport(email, (transport) async {
        final files = (await transport.listFiles())
            .where(
              (f) => access == null
                  ? f.scope == null
                  : f.owner == access.owner && f.scope == access.scope,
            )
            .toList();
        var next = 0;
        Future<void> worker() async {
          while (next < files.length) {
            await transport.deleteFile(files[next++].id);
          }
        }

        await Future.wait([
          for (var i = 0; i < min(6, files.length); i++) worker(),
        ]);
      });
      await repository.forgetFiles();
      await repository.restartMirror();
    });
  }

  /// Waits briefly for an upload another runner (e.g. WorkManager) is
  /// finishing, then runs [action] while no one else can upload.
  Future<void> _owning(Future<void> Function(String owner) action) async {
    final owner = newLeaseOwner();
    var attempts = 0;
    while (!await repository.acquire(
      owner,
      force: true,
      requireEnabled: false,
    )) {
      if (++attempts == 30) {
        throw StateError('An upload is finishing. Try again shortly.');
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    try {
      await action(owner);
    } finally {
      await repository.release(owner);
    }
  }

  /// Uploads the sections whose records changed. False asks WorkManager to
  /// retry; everything stays queued until every section is verified on
  /// Drive.
  Future<bool> run({bool force = false}) async {
    final owner = newLeaseOwner();
    final initial = await repository.status();
    if (!initial.enabled) return true;
    if (initial.restorePending) return false;
    if (initial.pending == 0) return true;
    if (!await repository.acquire(owner, force: force)) return false;
    _SharedTransport? shared;
    try {
      // Re-read after acquiring ownership: an account change could have happened
      // between the initial status check and the lease acquisition.
      final current = await repository.status();
      if (!current.enabled || current.restorePending) return true;
      BackupKey? key;
      if (current.encryption case final configuration?) {
        final subject = await repository.subject();
        key = subject == null
            ? null
            : await keyStore.read(subject, configuration);
        if (key == null) throw BackupPinRequired(configuration);
      }
      final mirror = await repository.mirrorId();
      final choice = (
        encryptionFingerprint(current.encryption),
        await repository.encryptionAt(),
      );
      shared = await _sharedTransport(current.email!);
      shared.users++;
      final transport = shared.transport;
      await _verifyTransport(transport);
      final access = await repository.scopeAccess();
      final device = await repository.deviceName();
      // Edits made during an upload go up with the next. Bounded so a
      // background run ends.
      var reported = false;
      for (var round = 0; round < 3; round++) {
        final plan = await repository.uploadPlan();
        if (plan == null) {
          if (reported) progress?.finished();
          return true;
        }
        final total = plan.sections.length;
        progress?.started(total);
        reported = true;
        // A few at a time. The small tables (accounts, categories, ...) go
        // up before the transactions and messages using them, as before.
        var done = 0;
        var stop = false;
        for (final group in [
          [
            for (final s in plan.sections)
              if (!s.contains('/')) s,
          ],
          [
            for (final s in plan.sections)
              if (s.contains('/')) s,
          ],
        ]) {
          var next = 0;
          Future<void> worker() async {
            while (!stop && next < group.length) {
              final section = group[next++];
              if (!await repository.renew(owner)) {
                stop = true;
                return;
              }
              try {
                await _uploadSection(
                  transport,
                  mirror,
                  section,
                  key,
                  choice,
                  access,
                  device,
                );
              } catch (_) {
                stop = true; // The others finish; nothing more starts.
                rethrow;
              }
              progress?.advanced(++done, total);
            }
          }

          await Future.wait([
            for (var i = 0; i < min(uploadsAtOnce, group.length); i++) worker(),
          ]);
          // Ownership lost: another runner carries on.
          if (stop) return true;
        }
        for (final MapEntry(key: section, value: fileId)
            in plan.retire.entries) {
          try {
            await transport.deleteFile(fileId);
          } catch (_) {
            // Left behind; deleted by the next full listing's clean-up.
          }
          await repository.forgetFile(section);
        }
        if (!await repository.renew(owner)) return true;
        await repository.acknowledge(owner, plan);
      }
      final waiting = (await repository.status()).pending;
      if (reported) {
        if (waiting == 0) {
          progress?.finished();
        } else {
          progress?.failed(waiting);
        }
      }
      return waiting == 0;
    } catch (error) {
      // The next try starts with a new connection (and token).
      if (shared != null) _retire(shared);
      final message = switch (error) {
        DriveSyncException(:final message) => message,
        BackupEncryptionException(:final message) => message,
        PlatformException(code: 'authorization_required') =>
          'Reconnect your Google account to resume sync.',
        _ => 'Waiting for a connection. Your changes are saved on this device.',
      };
      await repository.failed(owner, message);
      progress?.failed((await repository.status()).pending);
      return false;
    } finally {
      if (shared != null) {
        shared.users--;
        if (shared.retired && shared.users == 0) shared.transport.close();
      }
      await repository.release(owner);
    }
  }

  /// How many section files upload at once.
  static const uploadsAtOnce = 3;

  /// Uploads [section] as it is now, making its file first when needed. The
  /// file's ID is saved before it is created, so a lost response never
  /// leaves a second copy.
  Future<void> _uploadSection(
    MirrorTransport transport,
    String mirror,
    String section,
    BackupKey? key,
    (String, int) choice,
    SyncScopeAccess? access,
    String? device,
  ) async {
    for (var attempt = 0; ; attempt++) {
      var file = await repository.sectionFile(section);
      final sequence = await repository.nextSequence();
      final built = await repository.buildSection(section, sequence);
      // Nothing in it and no file yet (an unused table): nothing to make.
      if (file == null && built.empty) return;
      if (file == null) {
        final id = await transport.newFileId();
        await repository.reserveFile(section, id);
        file = (id: id, created: false);
      }
      final payload = key == null
          ? built.bytes
          : await key.encrypt(built.bytes, mirror, sequence);
      try {
        await transport.upload(
          SyncBatch(
            fileId: file.id,
            mirrorId: mirror,
            sequence: sequence,
            payload: payload,
            checksum: md5.convert(payload).toString(),
            replace: file.created,
            section: section,
            rows: built.rows,
            newest: built.newest,
            encryption: choice.$1,
            encryptionAt: choice.$2,
            scope: access?.scope,
            owner: access?.owner,
            deviceName: device,
          ),
        );
      } on DriveFileMissing {
        // Deleted from Drive (e.g. by another phone): made again.
        await repository.forgetFile(section);
        if (attempt > 0) rethrow;
        continue;
      }
      await repository.fileUploaded(section, file.id, sequence);
      return;
    }
  }
}

/// The kept connection to Drive for one account, and how many runs use it
/// now: once [retired], the last of them closes it.
class _SharedTransport {
  _SharedTransport(this.email, this.transport);
  final String email;
  final MirrorTransport transport;
  int users = 0;
  bool retired = false;
}

/// Which of two encryption choices (when chosen, fingerprint) is newer and
/// so applies to every phone. Ties (choices from before phones recorded
/// when, both 0) go to encryption over none, then by fingerprint, so every
/// phone settles on the same one.
int compareEncryptionChoices((int, String) a, (int, String) b) {
  if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
  final aOn = a.$2 != 'off', bOn = b.$2 != 'off';
  if (aOn != bOn) return aOn ? 1 : -1;
  return a.$2.compareTo(b.$2);
}
