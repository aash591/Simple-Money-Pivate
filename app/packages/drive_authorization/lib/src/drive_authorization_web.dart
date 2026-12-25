// JavaScript configs and responses use Google's exact field names.
// ignore_for_file: non_constant_identifier_names

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

@JS('isSecureContext')
external bool get _isSecureContext;

@JS('localStorage')
external _Storage get _localStorage;

extension type _Storage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
}

@JS('google.accounts.oauth2.initTokenClient')
external _TokenClient _initTokenClient(_TokenConfig config);

extension type _TokenConfig._(JSObject _) implements JSObject {
  external factory _TokenConfig({
    String client_id,
    String scope,
    String prompt,
    String? login_hint,
    JSFunction callback,
    JSFunction error_callback,
  });
}

extension type _TokenClient(JSObject _) implements JSObject {
  external void requestAccessToken();
}

extension type _TokenResponse(JSObject _) implements JSObject {
  external String? get access_token;
  external JSAny? get expires_in;
  external String? get scope;
  external String? get error;
}

extension type _PopupError(JSObject _) implements JSObject {
  external String? get type;
}

class DriveAuthorization {
  static const _clientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const _driveScope = 'https://www.googleapis.com/auth/drive.appdata';
  static const _scope =
      '$_driveScope https://www.googleapis.com/auth/userinfo.email '
      'https://www.googleapis.com/auth/userinfo.profile openid';
  static const _installationKey = 'simple_money.drive_installation';

  static const _sessionKey = 'simple_money.drive_session.$_clientId';
  static const _storage = FlutterSecureStorage();
  static ({String token, String? email, DateTime expires})? _grant;
  static int _generation = 0;
  static int _signOutGeneration = 0;
  static String? _rejectedToken;
  static ({String token, String? email, DateTime expires})? _pendingGrant;

  Future<void> restoreSession({String? email}) async {
    final current = _grant;
    if (current != null &&
        DateTime.now().isBefore(current.expires) &&
        (email == null || current.email == email))
      return;
    final generation = _generation;
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw == null || generation != _generation) return;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final expires = DateTime.fromMillisecondsSinceEpoch(
        saved['expires'] as int,
      );
      final token = saved['token'] as String;
      final owner = saved['email'] as String;
      if (token.isNotEmpty &&
          token != _rejectedToken &&
          (email == null || owner == email) &&
          DateTime.now().isBefore(expires)) {
        _grant = (token: token, email: owner, expires: expires);
      }
    } catch (_) {
      // Browsers that restrict storage still support in-memory grants.
    }
  }

  static bool _requesting = false;

  bool get webAvailable => _clientId.isNotEmpty && _isSecureContext;
  Future<int> sdkInt() async => 0;
  Future<String> deviceName() async => 'Web browser';

  Future<String> installationId() async {
    final existing = _localStorage.getItem(_installationKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = base64UrlEncode(List.generate(18, (_) => random.nextInt(256)));
    _localStorage.setItem(_installationKey, id);
    return id;
  }

  bool hasSession(String email) {
    final grant = _grant;
    return grant != null &&
        grant.email == email &&
        DateTime.now().isBefore(grant.expires);
  }

  Future<void> rememberAccount(String token, String email) async {
    final grant = _pendingGrant;
    // Reusing a verified, still-valid token does not write to storage again.
    if (grant == null || grant.token != token) return;
    _pendingGrant = null;
    _generation++;
    _rejectedToken = null;
    _grant = (token: token, email: email, expires: grant.expires);
    try {
      await _storage.write(
        key: _sessionKey,
        value: jsonEncode({
          'token': token,
          'email': email,
          'expires': grant.expires.millisecondsSinceEpoch,
        }),
      );
    } catch (_) {}
  }

  Future<void> forgetSession({String? token}) async {
    final matches = token == null || _grant?.token == token;
    final pendingMatches = token == null || _pendingGrant?.token == token;
    if (!matches && !pendingMatches) return;
    _generation++;
    if (token == null) _signOutGeneration++;
    if (matches) _grant = null;
    if (pendingMatches) _pendingGrant = null;
    if (token != null) _rejectedToken = token;
    try {
      // Don't delete a newer verified token written by a second tab while an
      // old request was rejected. Explicit sign-out clears the session.
      if (token != null) {
        final raw = await _storage.read(key: _sessionKey);
        if (raw == null || (jsonDecode(raw) as Map)['token'] != token) return;
      }
      await _storage.delete(key: _sessionKey);
    } catch (_) {}
  }

  Future<String> token({String? email, bool interactive = false}) async {
    // A verified grant is reusable even for an explicit Connect/Resume.
    // Only ask Google when the token is actually absent or expired.
    if (email != null && hasSession(email)) return _grant!.token;
    if (!interactive) {
      if (email != null) await restoreSession(email: email);
      if (email != null && hasSession(email)) return _grant!.token;
      throw PlatformException(code: 'authorization_required');
    }
    final pending = _pendingGrant;
    if (pending != null &&
        pending.email == email &&
        DateTime.now().isBefore(pending.expires)) {
      return pending.token; // Retry userinfo without another Google popup.
    }
    if (_requesting) throw PlatformException(code: 'busy');
    if (!webAvailable) throw PlatformException(code: 'authorization_required');

    final result = Completer<String>();
    void fail(String code, String message) {
      if (!result.isCompleted) {
        result.completeError(PlatformException(code: code, message: message));
      }
    }

    _requesting = true;
    final generation = _signOutGeneration;
    final timeout = Timer(
      const Duration(minutes: 5),
      () =>
          fail('authorization_failed', 'Google sign-in timed out. Try again.'),
    );
    try {
      try {
        _initTokenClient(
          _TokenConfig(
            client_id: _clientId,
            scope: _scope,
            login_hint: email,
            prompt: email == null ? 'select_account' : '',
            callback: ((_TokenResponse response) {
              if (result.isCompleted) return;
              if (generation != _signOutGeneration) {
                fail('canceled', 'Connection changed. Try again.');
                return;
              }
              if (response.error == 'access_denied') {
                fail('canceled', 'Connection canceled.');
                return;
              }
              final token = response.access_token;
              final seconds = switch (response.expires_in?.dartify()) {
                final num value => value.toInt(),
                final String value => int.tryParse(value),
                _ => null,
              };
              if (response.error != null ||
                  token == null ||
                  token.isEmpty ||
                  seconds == null ||
                  seconds <= 0) {
                fail(
                  'authorization_failed',
                  'Google could not authorize Drive access. Try again.',
                );
                return;
              }
              if (!(response.scope?.split(' ').contains(_driveScope) ??
                  false)) {
                fail(
                  'authorization_required',
                  'Allow Google Drive access to turn on sync.',
                );
                return;
              }
              // The account is not verified yet. Leave the previous grant
              // untouched until userinfo confirms which account owns this.
              _pendingGrant = (
                token: token,
                email: email,
                expires: DateTime.now().add(Duration(seconds: seconds)),
              );
              result.complete(token);
            }).toJS,
            error_callback: ((_PopupError error) {
              if (error.type == 'popup_closed') {
                fail('canceled', 'Connection canceled.');
              } else {
                fail(
                  'authorization_failed',
                  'Allow pop-ups for this site and try again.',
                );
              }
            }).toJS,
          ),
        ).requestAccessToken();
      } catch (_) {
        fail(
          'authorization_failed',
          'Google sign-in could not load. Check your connection and try again.',
        );
      }
      return await result.future;
    } finally {
      timeout.cancel();
      _requesting = false;
    }
  }
}
