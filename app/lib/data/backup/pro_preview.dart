import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Independent of Play purchases. Google Drive's creation timestamp is the
/// only start time. The original marker never changes or expires on Drive.
const proPreviewFormat = 'simple-money-pro-preview-v1';

class ProPreviewRecord {
  const ProPreviewRecord({
    required this.owner,
    required this.startedAt,
    required this.observedAt,
    this.verified = true,
  });

  static const duration = Duration(hours: 48);
  final String owner;
  final int startedAt, observedAt;
  final bool verified;
  int get endsAt => startedAt + duration.inMilliseconds;

  // A clock rollback or a missing/unverified record must not grant access.
  bool active(int now) =>
      verified &&
      startedAt > 0 &&
      now >= startedAt &&
      now >= observedAt &&
      now < endsAt;

  bool expired(int now) => startedAt > 0 && now >= endsAt;

  Map<String, Object> toJson() => {
    'owner': owner,
    'startedAt': startedAt,
    'observedAt': observedAt,
    'verified': verified,
  };

  static ProPreviewRecord? fromJson(Object? raw, String owner) {
    if (raw is! Map ||
        raw['owner'] != owner ||
        raw['startedAt'] is! int ||
        raw['observedAt'] is! int ||
        raw['verified'] is! bool)
      return null;
    final start = raw['startedAt'] as int;
    final observed = raw['observedAt'] as int;
    if (start <= 0 || observed < start) return null;
    return ProPreviewRecord(
      owner: owner,
      startedAt: start,
      observedAt: observed,
      verified: raw['verified'] as bool,
    );
  }
}

/// A local observation, not a purchase proof. Kept outside the ledger and
/// scoped to the hashed Google subject. A reinstall recovers it from Drive.
/// Not intended as fraud-proof licensing on a modified/clock-tampered device.
abstract final class ProPreviewCache {
  static const _prefix = 'pro_preview_v1_';
  static String _key(String owner) => '$_prefix$owner';

  static Future<ProPreviewRecord?> read(String owner) async {
    try {
      final value = await SharedPreferencesAsync().getString(_key(owner));
      return value == null
          ? null
          : ProPreviewRecord.fromJson(jsonDecode(value), owner);
    } catch (_) {
      return null;
    }
  }

  /// Store the earliest observed valid start. Never reset a known preview,
  /// even if the marker has disappeared. On a failed/uncertain observation
  /// callers must not create a fresh marker.
  static Future<ProPreviewRecord?> observe(
    String owner,
    int? driveStart,
    int now,
  ) async {
    // Freeze the one-time upgrade migration before any new sync-only
    // account observation. A new Drive marker cannot start local access.
    await LocalProPreviewStore.ensureMigration();
    final old = await read(owner);
    if (old == null && driveStart == null) return null;
    final start =
        driveStart == null || (old != null && old.startedAt < driveStart)
        ? old!.startedAt
        : driveStart;
    if (start <= 0) throw StateError('Invalid preview start.');
    final seen = [
      start,
      now,
      old?.observedAt ?? 0,
    ].reduce((a, b) => a > b ? a : b);
    final record = ProPreviewRecord(
      owner: owner,
      startedAt: start,
      observedAt: seen,
      verified:
          driveStart != null &&
          driveStart <= now &&
          start <= now &&
          (old == null || now >= old.observedAt),
    );
    await SharedPreferencesAsync().setString(
      _key(owner),
      jsonEncode({...record.toJson(), 'syncOnly': true}),
    );
    return record;
  }

  /// Persist forward time when a previously verified preview has run out;
  /// normal clock rollback must not renew it after relaunch.
  static Future<void> markExpired(ProPreviewRecord record, int now) async {
    if (!record.expired(now)) return;
    await LocalProPreviewStore.ensureMigration();
    final current = await read(record.owner);
    if (current == null ||
        current.startedAt != record.startedAt ||
        current.observedAt >= current.endsAt)
      return;
    await SharedPreferencesAsync().setString(
      _key(record.owner),
      jsonEncode({
        ...ProPreviewRecord(
          owner: current.owner,
          startedAt: current.startedAt,
          observedAt: current.endsAt,
          verified: current.verified,
        ).toJson(),
        'syncOnly': true,
      }),
    );
  }
}

/// A local installation's optional preview. No Google identity or Drive
/// permission is needed. It is deliberately not a [ProPreviewRecord] so it
/// cannot be mistaken for an account's all-device sync entitlement.
class LocalProPreviewRecord {
  const LocalProPreviewRecord({
    required this.startedAt,
    required this.observedAt,
    this.promotionKey = 'local-install',
  });

  final int startedAt, observedAt;
  final String promotionKey;
  static const duration = Duration(hours: 48);
  int get endsAt => startedAt + duration.inMilliseconds;
  bool active(int now) =>
      startedAt > 0 && now >= startedAt && now >= observedAt && now < endsAt;
  bool expired(int now) =>
      startedAt > 0 && (now >= endsAt || observedAt >= endsAt);

  Map<String, Object> toJson() => {
    'startedAt': startedAt,
    'observedAt': observedAt,
    'promotionKey': promotionKey,
  };

  static LocalProPreviewRecord? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['startedAt'] is! int ||
        raw['observedAt'] is! int ||
        raw['promotionKey'] is! String)
      return null;
    final start = raw['startedAt'] as int;
    final observed = raw['observedAt'] as int;
    final key = raw['promotionKey'] as String;
    if (start <= 0 ||
        observed < start ||
        (key != 'local-install' && !RegExp(r'^[0-9a-f]{64}$').hasMatch(key))) {
      return null;
    }
    return LocalProPreviewRecord(
      startedAt: start,
      observedAt: observed,
      promotionKey: key,
    );
  }
}

/// Stored only in the installation's preferences. Clearing app/browser data
/// may reset eligibility. There is no device fingerprint or backend check.
abstract final class LocalProPreviewStore {
  static const _key = 'simple_money_local_pro_preview_v1';
  static const _migrated = 'simple_money_local_pro_preview_migrated_v1';
  static const _expiredKey = 'simple_money_local_pro_preview_expired_v1';
  static Future<void>? _migration;
  static Future<LocalProPreviewRecord>? _starting;

  /// Existing versions granted local access from an account marker.
  /// Preserve the earliest already-verified start cached on this install
  /// exactly once. Subsequent sync-only account observations never seed it.
  static Future<void> ensureMigration() async {
    final running = _migration;
    if (running != null) {
      await running;
      return;
    }
    final task = _migrate(SharedPreferencesAsync());
    _migration = task;
    try {
      await task;
    } finally {
      if (identical(_migration, task)) _migration = null;
    }
  }

  static Future<void> _migrate(SharedPreferencesAsync prefs) async {
    if (await prefs.getBool(_migrated) == true) return;
    // An explicit local record (even malformed) must not be overwritten.
    if (await prefs.getString(_key) != null ||
        await prefs.getInt(_expiredKey) != null) {
      await prefs.setBool(_migrated, true);
      return;
    }
    ProPreviewRecord? earliest;
    for (final key in await prefs.getKeys()) {
      if (!key.startsWith(ProPreviewCache._prefix)) continue;
      final owner = key.substring(ProPreviewCache._prefix.length);
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(owner)) continue;
      final raw = await prefs.getString(key);
      if (raw == null) continue;
      ProPreviewRecord? record;
      try {
        final parsed = jsonDecode(raw);
        // A new sync-only cache never grants local preview access, even if
        // a platform backup restores only part of our preferences.
        if (parsed is Map && parsed['syncOnly'] == true) continue;
        record = ProPreviewRecord.fromJson(parsed, owner);
      } catch (_) {}
      if (record == null || !record.verified) continue;
      final old = earliest;
      if (old == null ||
          record.startedAt < old.startedAt ||
          (record.startedAt == old.startedAt &&
              record.observedAt > old.observedAt)) {
        earliest = record;
      }
    }
    // Another tab/engine might have completed migration while we listed.
    if (await prefs.getBool(_migrated) == true) return;
    if (await prefs.getString(_key) == null && earliest != null) {
      await _save(
        prefs,
        LocalProPreviewRecord(
          startedAt: earliest.startedAt,
          observedAt: earliest.observedAt,
          promotionKey: earliest.owner,
        ),
      );
    }
    await prefs.setBool(_migrated, true);
  }

  static Future<LocalProPreviewRecord?> _read(
    SharedPreferencesAsync prefs,
  ) async {
    final raw = await prefs.getString(_key);
    final expired = await prefs.getInt(_expiredKey);
    if (raw == null) {
      if (expired == null || expired <= 0) return null;
      return LocalProPreviewRecord(
        startedAt: expired,
        observedAt: expired + LocalProPreviewRecord.duration.inMilliseconds,
      );
    }
    final record = LocalProPreviewRecord.fromJson(jsonDecode(raw));
    if (record == null) throw StateError('Invalid local preview.');
    if (expired == record.startedAt && record.observedAt < record.endsAt) {
      return LocalProPreviewRecord(
        startedAt: record.startedAt,
        observedAt: record.endsAt,
        promotionKey: record.promotionKey,
      );
    }
    return record;
  }

  static Future<void> _save(
    SharedPreferencesAsync prefs,
    LocalProPreviewRecord record,
  ) => prefs.setString(_key, jsonEncode(record.toJson()));

  static Future<LocalProPreviewRecord?> restore() async {
    await ensureMigration();
    final pending = _starting;
    if (pending != null) return pending;
    return _read(SharedPreferencesAsync());
  }

  /// Explicit only; repeated activation never replaces the first start.
  /// Coalesce overlapping taps without retaining completed future/zone state.
  static Future<LocalProPreviewRecord> start(int now) async {
    final pending = _starting;
    if (pending != null) return pending;
    final task = _start(now);
    _starting = task;
    try {
      return await task;
    } finally {
      if (identical(_starting, task)) _starting = null;
    }
  }

  static Future<LocalProPreviewRecord> _start(int now) async {
    await ensureMigration();
    final prefs = SharedPreferencesAsync();
    final current = await _read(prefs);
    if (current != null) return current;
    if (now <= 0) throw StateError('Invalid device date.');
    final created = LocalProPreviewRecord(startedAt: now, observedAt: now);
    await _save(prefs, created);
    final saved = await _read(prefs);
    if (saved == null) throw StateError('Could not save the local preview.');
    return saved;
  }

  /// Keep a forward-time floor so ordinary clock rollback/relaunch does not
  /// restart a known preview. No fraud-proof guarantee on a changed device.
  static Future<void> markObserved(
    LocalProPreviewRecord record,
    int now,
  ) async {
    // Timer observations are best-effort and do not hold the activation or
    // restore queue. Expiry is recorded separately and never reset, so a
    // delayed earlier observation in another tab cannot reopen the preview.
    final prefs = SharedPreferencesAsync();
    final current = await _read(prefs);
    if (current == null || current.startedAt != record.startedAt) return;
    if (now >= current.endsAt) {
      await prefs.setInt(_expiredKey, current.startedAt);
    }
    final observed = now > current.endsAt ? current.endsAt : now;
    if (observed <= current.observedAt) return;
    await _save(
      prefs,
      LocalProPreviewRecord(
        startedAt: current.startedAt,
        observedAt: observed,
        promotionKey: current.promotionKey,
      ),
    );
  }
}
