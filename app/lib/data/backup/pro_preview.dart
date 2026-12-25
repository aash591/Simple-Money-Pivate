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
  static String _key(String owner) => 'pro_preview_v1_$owner';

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
      jsonEncode(record.toJson()),
    );
    return record;
  }

  /// Persist forward time when a previously verified preview has run out;
  /// normal clock rollback must not renew it after relaunch.
  static Future<void> markExpired(ProPreviewRecord record, int now) async {
    if (!record.expired(now)) return;
    final current = await read(record.owner);
    if (current == null ||
        current.startedAt != record.startedAt ||
        current.observedAt >= current.endsAt)
      return;
    await SharedPreferencesAsync().setString(
      _key(record.owner),
      jsonEncode(
        ProPreviewRecord(
          owner: current.owner,
          startedAt: current.startedAt,
          observedAt: current.endsAt,
          verified: current.verified,
        ).toJson(),
      ),
    );
  }
}
