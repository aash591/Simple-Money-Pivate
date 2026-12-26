import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pro_preview.dart';

const scopedSectionFileFormat = 'simple-money-section-v4';
const scopedSectionSnapshotFormat = 'simple-money-section-snapshot-v4';
const syncProofFormat = 'simple-money-pro-sync-v1';
const ledgerSchemaVersion = 61;

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();
String syncOwner(String subject) => _digest('simple-money-owner-v1:$subject');
String syncScope(String owner, String installation, {required bool web}) =>
    '${web ? 'w' : 'd'}:${_digest('simple-money-scope-v1:$owner:${web ? 'web' : installation}')}';
String syncPublisher(String owner, String installation) =>
    _digest('simple-money-publisher-v1:$owner:$installation');
bool validSyncOwner(String? value) =>
    value != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(value);
bool validSyncScope(String? value) =>
    value != null && RegExp(r'^[wd]:[0-9a-f]{64}$').hasMatch(value);

/// Scope permissions are local policy, not an anti-tampering entitlement.
/// A verified Play result can only publish proof with explicit authorization
/// to the linked Google Drive subject; a cached purchase/debug flag cannot.
class PlaySyncVerification {
  const PlaySyncVerification({required this.at, required this.owned});
  final int at;
  final bool owned;
  static const _key = 'sync_play_verification_v1';
  static Future<void> save(bool owned, {DateTime? now}) =>
      SharedPreferencesAsync().setString(
        _key,
        jsonEncode({
          'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
          'owned': owned,
        }),
      );
  static Future<PlaySyncVerification?> read() async {
    try {
      final raw = await SharedPreferencesAsync().getString(_key);
      if (raw == null) return null;
      final v = jsonDecode(raw);
      if (v is! Map || v['at'] is! int || v['owned'] is! bool) return null;
      return PlaySyncVerification(at: v['at'], owned: v['owned']);
    } catch (_) {
      return null;
    }
  }

  bool recent(int now) =>
      at > 0 &&
      at <= now + 60000 &&
      now - at < SyncEntitlement.validFor.inMilliseconds;
}

/// Account-bound, per-publisher convenience proof in Drive appDataFolder.
/// Google Play is authoritative; another client cannot independently verify
/// a refund offline. Never contains purchase token, email or ledger data.
class SyncEntitlement {
  const SyncEntitlement({
    required this.owner,
    required this.publisher,
    required this.verifiedAt,
    required this.active,
  });
  static const validFor = Duration(days: 7);
  final String owner, publisher;
  final int verifiedAt;
  final bool active;
  int get expiresAt =>
      active ? verifiedAt + validFor.inMilliseconds : verifiedAt;
  bool valid(int now) =>
      validSyncOwner(owner) &&
      validSyncOwner(publisher) &&
      verifiedAt > 0 &&
      verifiedAt <= now + 60000;

  Map<String, String> get properties => {
    'format': syncProofFormat,
    'owner': owner,
    'publisher': publisher,
    'verifiedAt': '$verifiedAt',
    'active': active ? '1' : '0',
  };
  static SyncEntitlement? fromProperties(Map properties) {
    if (properties['format'] != syncProofFormat) return null;
    final owner = properties['owner'], publisher = properties['publisher'];
    final stamp = int.tryParse('${properties['verifiedAt']}');
    final active = properties['active'];
    if (owner is! String ||
        publisher is! String ||
        stamp == null ||
        (active != '0' && active != '1'))
      return null;
    return SyncEntitlement(
      owner: owner,
      publisher: publisher,
      verifiedAt: stamp,
      active: active == '1',
    );
  }

  /// A successful negative check cancels only that publisher. Network
  /// failures never fabricate a negative proof or extend an old positive one.
  static int latestExpiry(
    Iterable<SyncEntitlement> proofs,
    String owner,
    int now,
  ) {
    final latest = <String, SyncEntitlement>{};
    for (final proof in proofs) {
      if (proof.owner != owner || !proof.valid(now)) continue;
      final old = latest[proof.publisher];
      if (old == null ||
          proof.verifiedAt > old.verifiedAt ||
          (proof.verifiedAt == old.verifiedAt && !proof.active)) {
        latest[proof.publisher] = proof;
      }
    }
    return latest.values
        .where((p) => p.active && p.expiresAt > now)
        .fold(0, (best, p) => p.expiresAt > best ? p.expiresAt : best);
  }
}

/// One installation has one immutable writer, but multiple web writers
/// share the same scope key. Combined mode expands reads, never upload IDs.
class SyncScopeAccess {
  const SyncScopeAccess({
    required this.owner,
    required this.scope,
    required this.web,
    required this.consent,
    required this.expiresAt,
    required this.lastChecked,
    required this.publishAllowed,
    required this.publishedAt,
    required this.publishActive,
    required this.proofFileId,
    required this.publisher,
    required this.crossMode,
    this.preview,
  });
  final String owner, scope, publisher;
  final bool web, consent, publishAllowed, publishActive, crossMode;
  final int expiresAt, lastChecked, publishedAt;
  final String? proofFileId;
  bool proofValid(int now) => expiresAt > now;
  final ProPreviewRecord? preview;
  bool previewValid(int now) => preview?.active(now) == true;
  bool hasCombinedEntitlement(int now) => proofValid(now) || previewValid(now);
  bool combined(int now) => consent && hasCombinedEntitlement(now);
  bool canRead(String? fileOwner, String? fileScope, int now) =>
      fileOwner == owner &&
      validSyncScope(fileScope) &&
      (fileScope == scope || combined(now));
}
