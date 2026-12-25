import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_money/data/backup/drive_client.dart';
import 'package:simple_money/data/backup/sync_engine.dart';

void main() {
  test('overlapping sync requests share one token renewal', () async {
    final renewed = Completer<String>();
    final bothRejected = Completer<void>();
    var rejected = 0;
    var renewals = 0;
    final client = DriveClient(
      'old',
      refreshToken: () {
        renewals++;
        return renewed.future;
      },
      client: MockClient((request) async {
        if (request.headers['Authorization'] == 'Bearer old') {
          if (++rejected == 2) bothRejected.complete();
          return http.Response('{}', 401);
        }
        return http.Response('{"startPageToken":"42"}', 200);
      }),
    );
    addTearDown(client.close);
    final checks = Future.wait([client.startToken(), client.startToken()]);
    await bothRejected.future;
    await Future<void>.delayed(Duration.zero);
    renewed.complete('new');
    expect(await checks, ['42', '42']);
    expect(renewals, 1);
  });

  test('an expired token is renewed once and the request sent again', () async {
    final seen = <String?>[];
    var refreshes = 0;
    final client = DriveClient(
      'old',
      refreshToken: () async {
        refreshes++;
        return 'new';
      },
      client: MockClient((request) async {
        final auth = request.headers['Authorization'];
        seen.add(auth);
        if (auth == 'Bearer old') return http.Response('{}', 401);
        return http.Response(jsonEncode({'startPageToken': '42'}), 200);
      }),
    );
    expect(await client.startToken(), '42');
    expect(seen, ['Bearer old', 'Bearer new']);
    expect(refreshes, 1);
    // The new token is kept for the next request.
    expect(await client.startToken(), '42');
    expect(seen.last, 'Bearer new');
    expect(refreshes, 1);
    client.close();
  });

  test('without a way to renew, a 401 still asks to reconnect', () async {
    final client = DriveClient(
      'old',
      client: MockClient((_) async => http.Response('{}', 401)),
    );
    await expectLater(
      client.startToken(),
      throwsA(
        isA<DriveSyncException>().having(
          (e) => e.message,
          'message',
          startsWith('Reconnect'),
        ),
      ),
    );
    client.close();
  });

  test(
    'rate limits and unavailable Drive do not regenerate credentials',
    () async {
      var renewals = 0;
      for (final code in [429, 503, 403]) {
        final client = DriveClient(
          'valid',
          refreshToken: () async {
            renewals++;
            return 'new';
          },
          client: MockClient(
            (_) async => http.Response('{"error":"rateLimitExceeded"}', code),
          ),
        );
        await expectLater(
          client.startToken(),
          throwsA(isA<DriveSyncException>()),
        );
        client.close();
      }
      expect(renewals, 0);
    },
  );

  test(
    'rejected replacement token is invalidated once; no renewal loop',
    () async {
      final invalidated = <String>[];
      var renewals = 0;
      final client = DriveClient(
        'old',
        refreshToken: () async {
          renewals++;
          return 'new';
        },
        rejectToken: (token) async => invalidated.add(token),
        client: MockClient((_) async => http.Response('{}', 401)),
      );
      addTearDown(client.close);
      await expectLater(
        client.startToken(),
        throwsA(isA<DriveSyncException>()),
      );
      expect(renewals, 1);
      expect(invalidated, ['new']);
    },
  );

  test(
    'a late 401 after failed renewal cannot start another authentication',
    () async {
      final late = Completer<void>();
      var requests = 0, renewals = 0;
      final client = DriveClient(
        'old',
        refreshToken: () async {
          renewals++;
          throw StateError('Reconnect');
        },
        client: MockClient((_) async {
          if (++requests == 2) await late.future;
          return http.Response('{}', 401);
        }),
      );
      addTearDown(client.close);
      final first = expectLater(client.startToken(), throwsStateError);
      final second = expectLater(client.startToken(), throwsStateError);
      await first;
      late.complete();
      await second;
      expect(renewals, 1);
    },
  );

  test('file IDs are asked for several at a time', () async {
    var requests = 0;
    final client = DriveClient(
      'token',
      client: MockClient((request) async {
        requests++;
        final count = int.parse(request.url.queryParameters['count']!);
        return http.Response(
          jsonEncode({
            'ids': [for (var i = 0; i < count; i++) 'id-$requests-$i'],
          }),
          200,
        );
      }),
    );
    final ids = [for (var i = 0; i < 12; i++) await client.newFileId()];
    expect(ids.toSet(), hasLength(12));
    expect(requests, 2);
    client.close();
  });

  test('downloads start ahead, results are used in order', () async {
    final gates = [for (var i = 0; i < 6; i++) Completer<int>()];
    final started = <int>[];
    final used = <int>[];
    final done = SyncEngine.downloadAhead<int, int>([0, 1, 2, 3, 4, 5], (i) {
      started.add(i);
      return gates[i].future;
    }, (i, result) async => used.add(result));
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3]);
    // Later ones finishing first wait for the earlier ones.
    gates[2].complete(2);
    gates[1].complete(1);
    await pumpEventQueue();
    expect(used, isEmpty);
    gates[0].complete(0);
    await pumpEventQueue();
    expect(used, [0, 1, 2]);
    expect(started, [0, 1, 2, 3, 4, 5]);
    for (final i in [3, 4, 5]) {
      gates[i].complete(i);
    }
    await done;
    expect(used, [0, 1, 2, 3, 4, 5]);
  });

  test('a failed download stops the rest without unhandled errors', () async {
    final used = <int>[];
    await expectLater(
      SyncEngine.downloadAhead<int, int>(
        [0, 1, 2, 3],
        (i) async => i == 1 ? throw StateError('offline') : i,
        (i, result) async => used.add(result),
      ),
      throwsStateError,
    );
    expect(used, [0]);
  });
}
