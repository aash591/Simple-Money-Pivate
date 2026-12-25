import 'dart:js_interop';

import 'package:drive_authorization/drive_authorization.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

@JS('eval')
external JSAny? _eval(JSString source);
@JS('__driveAuthRequests')
external int get _requests;
@JS('location.search')
external String get _query;
@JS('document.title')
external set _title(String value);

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
}

Future<void> denied(Future<String> request) async {
  try {
    await request;
  } on PlatformException catch (e) {
    check(
      e.code == 'authorization_required',
      'expected authorization_required',
    );
    return;
  }
  throw StateError('credential unexpectedly available');
}

/// Browser-only verification. Build with a fake GOOGLE_WEB_CLIENT_ID, serve on
/// a fresh localhost port, and open ?phase=1 then ?phase=2 in the same test
/// browser profile. The production authorization implementation is used; Google
/// responses are synthetic. Never opens a real Google account or ledger.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: Text('Synthetic Drive authorization probe'),
    ),
  );
  final auth = DriveAuthorization();
  const email = 'test@example.invalid';
  try {
    check(auth.webAvailable, 'secure browser with fake client ID required');
    _eval(
      r"""
      window.__driveAuthRequests=0;
      window.google={accounts:{oauth2:{initTokenClient:function(config){
        return {requestAccessToken:function(){
          window.__driveAuthRequests++;
          config.callback({access_token:'test-token-'+window.__driveAuthRequests, expires_in:'3600', scope:'https://www.googleapis.com/auth/drive.appdata'});
        }};
      }}}};
    """
          .toJS,
    );
    if (_query.contains('phase=2')) {
      await auth.restoreSession(email: email);
      check(
        await auth.token(email: email) == 'test-token-2',
        'verified token survived reload',
      );
      check(_requests == 0, 'no new Google requests on reload');
      await auth.forgetSession();
      await denied(auth.token(email: email));
      _title = 'PASS phase 2: restored credential and signed out';
      return;
    }
    await auth.forgetSession();
    final token = await auth.token(email: email, interactive: true);
    check(_requests == 1, 'first token requested');
    check(
      await auth.token(email: email, interactive: true) == token,
      'pending token reused',
    );
    check(!auth.hasSession(email), 'unverified grant was not activated');
    await auth.rememberAccount(token, email);
    check(auth.hasSession(email), 'verified credential available');
    check(await auth.token(email: email) == token, 'noninteractive reuse');
    check(
      await auth.token(email: email, interactive: true) == token,
      'interactive reuse',
    );
    check(_requests == 1, 'no duplicate token requests');
    await denied(auth.token(email: 'other@example.invalid'));
    await auth.forgetSession(token: 'older');
    check(auth.hasSession(email), 'stale rejection kept active token');
    await auth.forgetSession(token: token);
    await denied(auth.token(email: email));
    check(_requests == 1, 'no background popup');
    final renewed = await auth.token(email: email, interactive: true);
    check(renewed != token, 'replacement token');
    await auth.rememberAccount(renewed, email);
    await auth.forgetSession(token: token);
    check(
      await auth.token(email: email) == renewed && _requests == 2,
      'renewed session retained',
    );
    _title = 'PASS phase 1: credential reuse and recovery';
  } catch (e) {
    _title = 'FAIL: $e';
  }
}
