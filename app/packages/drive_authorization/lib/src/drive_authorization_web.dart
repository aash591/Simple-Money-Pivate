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

  Future<void> restoreSession() async {
    if (_grant != null) return;
    final generation = _generation;
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw == null || generation != _generation) return;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final expires = DateTime.fromMillisecondsSinceEpoch(
        saved['expires'] as int,
      );
      if (DateTime.now().isBefore(expires)) {
        _grant = (
          token: saved['token'] as String,
          email: saved['email'] as String,
          expires: expires,
        );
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
    final grant = _grant;
    if (grant != null && grant.token == token) {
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
  }

  Future<void> forgetSession({String? token}) async {
    if (token != null && _grant?.token != token) return;
    _generation++;
    _grant = null;
    try {
      await _storage.delete(key: _sessionKey);
    } catch (_) {}
  }

  Future<String> token({String? email, bool interactive = false}) async {
    if (!interactive) {
      if (email != null && hasSession(email)) return _grant!.token;
      throw PlatformException(code: 'authorization_required');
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
              _generation++;
              _grant = (
                token: token,
                email: null,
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
