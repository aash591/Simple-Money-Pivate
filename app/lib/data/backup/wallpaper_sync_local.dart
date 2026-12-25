import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Selection ownership is local metadata, never part of the finance ledger.
/// A null path is a deliberate local glow choice, not a remote deletion.
class WallpaperChoice {
  const WallpaperChoice({
    required this.revision,
    this.path,
    this.owner,
    this.pending = false,
    this.digest,
  });
  final String revision;
  final String? path, owner, digest;
  final bool pending;
  Map<String, dynamic> toJson() => {
    'revision': revision,
    'path': path,
    'owner': owner,
    'pending': pending,
    'digest': digest,
  };
  factory WallpaperChoice.fromJson(Map<String, dynamic> data) =>
      WallpaperChoice(
        revision: data['revision'] as String,
        path: data['path'] as String?,
        owner: data['owner'] as String?,
        pending: data['pending'] == true,
        digest: data['digest'] as String?,
      );
  WallpaperChoice linked(
    String owner, {
    required bool pending,
    String? digest,
  }) => WallpaperChoice(
    revision: revision,
    path: path,
    owner: owner,
    pending: pending,
    digest: digest,
  );
}

enum WallpaperSyncAction { none, upload, restore, suppress }

class WallpaperSyncLocal {
  static final _random = Random.secure();
  static const _choiceKey = 'aurora_wallpaper_sync_choice_v1';
  static const _glowPrefix = 'aurora_wallpaper_glow_owner_v1:';
  static WallpaperChoice? read(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_choiceKey);
      return raw == null
          ? null
          : WallpaperChoice.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<WallpaperChoice> select(
    SharedPreferences prefs,
    String? path,
    String? owner,
  ) async {
    final choice = WallpaperChoice(
      revision: List.generate(
        4,
        (_) => _random.nextInt(1 << 31).toRadixString(16),
      ).join("-"),
      path: path,
      owner: owner,
      pending: path != null,
    );
    await prefs.setString(_choiceKey, jsonEncode(choice.toJson()));
    if (owner != null) await prefs.setBool('$_glowPrefix$owner', path == null);
    return choice;
  }

  static bool same(SharedPreferences prefs, WallpaperChoice? choice) =>
      read(prefs)?.revision == choice?.revision;
  static Future<bool> replace(
    SharedPreferences prefs,
    WallpaperChoice? expected,
    WallpaperChoice choice,
  ) async {
    if (!same(prefs, expected)) return false;
    return prefs.setString(_choiceKey, jsonEncode(choice.toJson()));
  }

  static bool suppressed(SharedPreferences prefs, String owner) =>
      prefs.getBool('$_glowPrefix$owner') == true;
  static Future<void> setSuppressed(
    SharedPreferences prefs,
    String owner,
    bool value,
  ) => prefs.setBool('$_glowPrefix$owner', value);
  static WallpaperSyncAction action(
    SharedPreferences prefs,
    WallpaperChoice? choice,
    String? savedPath,
    String owner,
  ) {
    // Never adopt a pre-upgrade/untracked or other-account local photo.
    if (savedPath != null) {
      if (choice?.path != savedPath ||
          (choice!.owner != null && choice.owner != owner))
        return WallpaperSyncAction.none;
      return choice.pending
          ? WallpaperSyncAction.upload
          : WallpaperSyncAction.restore;
    }
    if (choice != null &&
        choice.path == null &&
        (choice.owner == null || choice.owner == owner))
      return WallpaperSyncAction.suppress;
    if (suppressed(prefs, owner)) return WallpaperSyncAction.none;
    return WallpaperSyncAction.restore;
  }
}
