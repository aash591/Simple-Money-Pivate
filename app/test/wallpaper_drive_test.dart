import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_money/data/backup/drive_client.dart';
import 'package:simple_money/data/backup/sync_scope.dart';

void main() {
  final owner = syncOwner('synthetic-owner');
  final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
  Map<String, dynamic> file(
    String id,
    String date,
    String slot, {
    String? who,
  }) => {
    'id': id,
    'createdTime': date,
    'size': '${png.length}',
    'appProperties': {
      'format': DriveClient.wallpaperFormat,
      'owner': who ?? owner,
      'slot': slot,
    },
  };
  test(
    'upload keeps web and mobile slots separate and verifies checksum',
    () async {
      final deleted = <String>[];
      final client = DriveClient(
        'mock',
        client: MockClient((request) async {
          if (request.method == 'POST') {
            expect(request.url.path, '/upload/drive/v3/files');
            final body = latin1.decode(request.bodyBytes);
            expect(body, contains('"parents":["appDataFolder"]'));
            expect(body, contains('"slot":"web"'));
            expect(body, contains(DriveClient.wallpaperFormat));
            return http.Response(
              jsonEncode({
                'id': 'new',
                'size': '${png.length}',
                'md5Checksum': md5.convert(png).toString(),
                'createdTime': '2026-12-25T12:00:00Z',
              }),
              200,
            );
          }
          if (request.method == 'DELETE') {
            deleted.add(request.url.pathSegments.last);
            return http.Response('', 204);
          }
          expect(request.url.queryParameters['q'], contains("value='web'"));
          return http.Response(
            jsonEncode({
              'files': [
                file('future', '2026-12-25T13:00:00Z', 'web'),
                file('new', '2026-12-25T12:00:00Z', 'web'),
                file('previous', '2026-12-25T11:00:00Z', 'web'),
                file('old', '2026-12-25T10:00:00Z', 'web'),
                file('mobile', '2026-12-25T09:00:00Z', 'mobile'),
                file(
                  'other-owner',
                  '2026-12-25T08:00:00Z',
                  'web',
                  who: syncOwner('different'),
                ),
              ],
            }),
            200,
          );
        }),
      );
      await client.uploadWallpaper(owner, 'web', png);
      expect(deleted, ['old']);
      client.close();
    },
  );
  test(
    'restore only accepts exact linked owner and platform metadata',
    () async {
      var downloads = 0;
      final client = DriveClient(
        'mock',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/files')) {
            expect(
              request.url.queryParameters['q'],
              contains("value='mobile'"),
            );
            return http.Response(
              jsonEncode({
                'files': [file('web-file', '2026-12-25T12:00:00Z', 'web')],
              }),
              200,
            );
          }
          downloads++;
          return http.Response.bytes(png, 200);
        }),
      );
      await expectLater(
        client.restoreWallpaper(owner, 'mobile'),
        throwsA(isA<DriveSyncException>()),
      );
      expect(downloads, 0);
      client.close();
    },
  );
}
