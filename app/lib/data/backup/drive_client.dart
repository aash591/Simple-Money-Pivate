import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart' show md5;
import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'sync_repository.dart';
import 'backup_encryption.dart';
import 'sync_scope.dart';
import 'pro_preview.dart';

class DriveSyncException implements Exception {
  const DriveSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Only an invalid changes cursor calls for a full rescan. Network, auth,
/// and quota errors keep the existing cursor so no earlier change is missed.
class DriveChangeTokenExpired extends DriveSyncException {
  const DriveChangeTokenExpired()
    : super('Google Drive change position expired. Refreshing sync.');
}

/// The format tags of a section file (see sync_sections.dart), of the single
/// file a phone of the previous version keeps, and of the batches older
/// versions uploaded. The last two are only read.
const sectionFileFormat = 'simple-money-section-v3';
const deviceFileFormat = 'simple-money-device-v2';
const legacyBatchFormat = 'simple-money-mirror-v1';

/// A SimpleMoney file in the app folder, as described by its Drive metadata:
/// one section of a phone's data ([section]), the single file of a phone on
/// the previous version ([isDeviceFile]), or one batch of an older version's
/// chain (neither).
class MirrorFile {
  const MirrorFile({
    required this.id,
    required this.mirrorId,
    required this.sequence,
    required this.modified,
    this.isDeviceFile = false,
    this.section,
    this.rows,
    this.newest,
    this.encryption,
    this.encryptionAt,
    this.scope,
    this.owner,
    this.deviceName,
  });
  final String id, mirrorId;
  final String? scope, owner, deviceName;

  /// Which upload of its phone it holds; it only grows, so a file whose
  /// number is higher than the one last merged has changed.
  final int sequence;
  final DateTime modified;
  final bool isDeviceFile;

  /// The section a section file holds, e.g. `transactions/2026-11`.
  final String? section;

  /// How many records a section file holds, for offering a restore without
  /// downloading it.
  final int? rows;

  /// The newest record version a section file holds (SyncBatch.newest).
  final int? newest;

  /// The uploading phone's encryption setting and when it was chosen
  /// (SyncBatch.encryption); null for files of older versions.
  final String? encryption;
  final int? encryptionAt;
}

/// A section file this phone made was deleted from Drive (e.g. by "Delete
/// data from Google Drive" on another phone): it is made again.
class DriveFileMissing implements Exception {
  const DriveFileMissing();
}

abstract interface class MirrorTransport {
  Future<String> newFileId();

  /// Creates [SyncBatch.fileId], or replaces its content when
  /// [SyncBatch.replace], and checks the stored bytes.
  Future<void> upload(SyncBatch batch);

  /// The SimpleMoney files in the app folder; with [modifiedAfter], only
  /// those changed since (Drive's own clock, not the phones').
  Future<List<MirrorFile>> listFiles({DateTime? modifiedAfter});
  Future<Uint8List> download(String fileId);
  Future<void> deleteFile(String fileId);
  void close();
}

/// Drive's change log for the app folder. Unlike a search ([MirrorTransport.listFiles]),
/// it shows a file the moment it's uploaded, so a phone sees another
/// phone's change right away.
abstract interface class ChangeFeed {
  /// Where the log stands now; changes after this are reported later.
  Future<String> startToken();

  /// The SimpleMoney files changed since [token] (deleted ones left out),
  /// and the token to ask with next time.
  Future<(List<MirrorFile>, String)> changesSince(String token);
}

/// File IDs are allocated and saved before a file is created. Retrying a
/// create whose response was lost returns 409: the file exists, so its
/// content is replaced instead. Every upload is checked against Drive's MD5
/// before it counts.
abstract interface class SyncProofTransport {
  Future<List<SyncEntitlement>> listSyncProofs();
  Future<String> publishSyncProof(SyncEntitlement proof, {String? fileId});
}

/// A separate, immutable preview marker. It is never a Play entitlement.
abstract interface class ProPreviewTransport {
  Future<int?> listProPreviewStart(String owner);
  Future<int> createProPreview(String owner);
}

class DriveClient
    implements
        MirrorTransport,
        ChangeFeed,
        SyncProofTransport,
        ProPreviewTransport {
  /// With [refreshToken], a request Drive refuses with 401 (the token
  /// expired while this client was kept for reuse) gets a new token and is
  /// sent once more; a 401 changes nothing on Drive, so that's safe.
  DriveClient(
    String token, {
    http.Client? client,
    this.refreshToken,
    this.rejectToken,
  }) : _token = token,

       _client = client ?? http.Client();
  String _token;
  String? _expectedSubject;
  Future<String>? _renewal;
  String? _lastRejected;
  String? _failedRenewalToken;
  Object? _renewalError;
  String get token => _token;
  final Future<String> Function()? refreshToken;
  final Future<void> Function(String token)? rejectToken;
  final http.Client _client;
  Map<String, String> get _headers => {'Authorization': 'Bearer $_token'};

  static bool _authorizationRejected(http.Response response) =>
      response.statusCode == 401 ||
      (response.statusCode == 403 &&
          (response.body.contains('insufficientPermissions') ||
              response.body.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT')));

  Future<void> _invalidate(String token) async {
    if (_lastRejected == token) return;
    _lastRejected = token;
    try {
      await rejectToken?.call(token);
    } catch (_) {}
  }

  /// A stale token may be renewed once, shared by overlapping requests.
  /// Never renew for a transient network error or quota limit. If Google
  /// rejects the replacement, invalidate it rather than retrying endlessly.
  Future<http.Response> _authorized(
    Future<http.Response> Function() send,
  ) async {
    final usedToken = _token;
    final response = await send();
    if (!_authorizationRejected(response)) return response;
    final refresh = refreshToken;
    if (refresh == null) {
      await _invalidate(usedToken);
      return response;
    }
    if (_token == usedToken) {
      if (_failedRenewalToken == usedToken) throw _renewalError!;
      final renewal = _renewal ??= refresh().timeout(
        const Duration(seconds: 45),
      );
      try {
        final replacement = await renewal;
        if (_expectedSubject case final expected?) {
          final checked = await _client
              .get(
                Uri.https('www.googleapis.com', '/oauth2/v3/userinfo'),
                headers: {'Authorization': 'Bearer $replacement'},
              )
              .timeout(const Duration(seconds: 30));
          if (_json(checked)['sub'] != expected) {
            throw const DriveSyncException(
              'Reconnect your Google account to resume sync.',
            );
          }
        }
        _token = replacement;
      } catch (error) {
        _failedRenewalToken = usedToken;
        _renewalError = error;
        rethrow;
      } finally {
        if (identical(_renewal, renewal)) _renewal = null;
      }
    }
    final retryToken = _token;
    final retry = await send();
    if (_authorizationRejected(retry)) await _invalidate(retryToken);
    return retry;
  }

  Future<Map<String, dynamic>> account() async => _json(
    await _authorized(
      () => _client
          .get(
            Uri.https('www.googleapis.com', '/oauth2/v3/userinfo'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 30)),
    ),
  );

  Future<void> verifySubject(String subject) async {
    if (_expectedSubject == subject) return;
    if ((await account())['sub'] != subject) {
      throw const DriveSyncException(
        'Reconnect your Google account to resume sync.',
      );
    }
    _expectedSubject = subject;
  }

  /// IDs asked for ahead: each day and month makes a new file, and one
  /// request then covers several of them.
  final _spareIds = <String>[];
  static const _idsPerRequest = 10;

  @override
  Future<String> newFileId() async {
    if (_spareIds.isNotEmpty) return _spareIds.removeLast();
    final data = _json(
      await _authorized(
        () => _client
            .get(
              Uri.https('www.googleapis.com', '/drive/v3/files/generateIds', {
                'count': '$_idsPerRequest',
                'space': 'appDataFolder',
                'type': 'files',
              }),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 30)),
      ),
    );
    final ids = (data['ids'] as List).cast<String>();
    _spareIds.addAll(ids.skip(1));
    return ids.first;
  }

  @override
  Future<void> upload(SyncBatch batch) async {
    var response = await _authorized(
      () => _send(batch, replace: batch.replace),
    );
    if (!batch.replace && response.statusCode == 409) {
      // Made by an earlier try whose response was lost.
      response = await _authorized(() => _send(batch, replace: true));
    }
    if (response.statusCode == 404) throw const DriveFileMissing();
    final stored = _json(response);
    if (stored['id'] != batch.fileId ||
        stored['md5Checksum'] != batch.checksum ||
        stored['size'].toString() != '${batch.payload.length}') {
      throw const DriveSyncException(
        'Drive could not verify the upload. Your changes remain queued.',
      );
    }
  }

  Future<http.Response> _send(SyncBatch batch, {required bool replace}) async {
    final boundary = 'simplemoney_${batch.fileId}';
    final encrypted = backupBatchEncryption(batch.payload) != null;
    final mime = encrypted ? 'application/octet-stream' : 'application/gzip';
    final properties = {
      'format': batch.scope == null
          ? sectionFileFormat
          : scopedSectionFileFormat,
      if (batch.scope != null) 'scope': batch.scope,
      if (batch.owner != null) 'owner': batch.owner,
      if (batch.deviceName != null &&
          utf8.encode(batch.deviceName!).length <= 80)
        'device': batch.deviceName,
      'mirrorId': batch.mirrorId,
      'sequence': '${batch.sequence}',
      'section': batch.section,
      'rows': '${batch.rows}',
      // A previously rounded web summary may be higher than the exact
      // version. Clear the optional hint so older phones fetch the new
      // sequence and compare each record's version.
      if (!kIsWeb || replace) 'newest': kIsWeb ? null : '${batch.newest}',
      'enc': batch.encryption,
      'encAt': '${batch.encryptionAt}',
    };
    final metadata = jsonEncode(
      replace
          ? {'mimeType': mime, 'appProperties': properties}
          : {
              'id': batch.fileId,
              'name':
                  'simple-money-${batch.mirrorId}-'
                  '${batch.section.replaceAll('/', '-')}'
                  '.${encrypted ? 'json.enc' : 'json.gz'}',
              'parents': ['appDataFolder'],
              'mimeType': mime,
              'appProperties': properties,
            },
    );
    final body = <int>[
      ...utf8.encode(
        '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n'
        '--$boundary\r\nContent-Type: $mime\r\n\r\n',
      ),
      ...batch.payload,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    final request =
        http.Request(
            replace ? 'PATCH' : 'POST',
            Uri.https(
              'www.googleapis.com',
              replace
                  ? '/upload/drive/v3/files/${batch.fileId}'
                  : '/upload/drive/v3/files',
              {'uploadType': 'multipart', 'fields': 'id,md5Checksum,size'},
            ),
          )
          ..headers.addAll({
            ..._headers,
            'Content-Type': 'multipart/related; boundary=$boundary',
          })
          ..bodyBytes = body;
    return http.Response.fromStream(
      await _client.send(request).timeout(const Duration(seconds: 90)),
    ).timeout(const Duration(seconds: 90));
  }

  static const wallpaperFormat = 'simple-money-wallpaper-v1';

  Future<void> uploadWallpaper(String owner, String slot, Uint8List png) async {
    if (!validSyncOwner(owner) ||
        !const {'web', 'mobile'}.contains(slot) ||
        png.isEmpty ||
        png.length > 1500000)
      throw ArgumentError('Invalid wallpaper');
    final boundary = 'wallpaper-${DateTime.now().microsecondsSinceEpoch}';
    final metadata = jsonEncode({
      'name': 'simple-money-wallpaper-$slot.png',
      'parents': ['appDataFolder'],
      'mimeType': 'image/png',
      'appProperties': {
        'format': wallpaperFormat,
        'owner': owner,
        'slot': slot,
      },
    });
    final request =
        http.Request(
            'POST',
            Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
              'uploadType': 'multipart',
              'fields': 'id,size,md5Checksum,createdTime',
            }),
          )
          ..headers.addAll({
            ..._headers,
            'Content-Type': 'multipart/related; boundary=$boundary',
          })
          ..bodyBytes = [
            ...utf8.encode(
              '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n--$boundary\r\nContent-Type: image/png\r\n\r\n',
            ),
            ...png,
            ...utf8.encode('\r\n--$boundary--\r\n'),
          ];
    final response = await http.Response.fromStream(
      await _client.send(request).timeout(const Duration(seconds: 45)),
    ).timeout(const Duration(seconds: 45));
    final stored = _json(response);
    if (stored['id'] is! String ||
        int.tryParse('${stored['size']}') != png.length ||
        stored['md5Checksum'] != md5.convert(png).toString()) {
      throw const DriveSyncException('Wallpaper backup could not be verified.');
    }
    // Retain the latest three verified-slot files. Never delete the newly
    // uploaded file or any file created after it (concurrent other device).
    final created = DateTime.tryParse('${stored['createdTime']}');
    if (created != null) {
      try {
        final data = _json(
          await _authorized(
            () => _client
                .get(
                  Uri.https('www.googleapis.com', '/drive/v3/files', {
                    'spaces': 'appDataFolder',
                    'q':
                        "appProperties has { key='format' and value='$wallpaperFormat' } and appProperties has { key='owner' and value='$owner' } and appProperties has { key='slot' and value='$slot' } and trashed = false",
                    'orderBy': 'createdTime desc',
                    'fields':
                        'incompleteSearch,files(id,createdTime,appProperties)',
                    'pageSize': '100',
                  }),
                  headers: _headers,
                )
                .timeout(const Duration(seconds: 30)),
          ),
        );
        final files = data['files'] as List? ?? const [];
        // A truncated/incomplete list is never sufficient for deletion.
        if (data['incompleteSearch'] != true &&
            files.any((f) => f is Map && f['id'] == stored['id'])) {
          for (final candidate in files.skip(3)) {
            if (candidate is! Map) continue;
            final id = candidate['id'];
            final date = DateTime.tryParse('${candidate['createdTime']}');
            final props = candidate['appProperties'];
            if (id is String &&
                id != stored['id'] &&
                date != null &&
                date.isBefore(created) &&
                props is Map &&
                props['format'] == wallpaperFormat &&
                props['owner'] == owner &&
                props['slot'] == slot) {
              await deleteFile(id);
            }
          }
        }
      } catch (_) {
        /* Backup succeeded; retention can retry next time. */
      }
    }
  }

  Future<({String id, int size, String digest})?> latestWallpaper(
    String owner,
    String slot,
  ) async {
    if (!validSyncOwner(owner) || !const {'web', 'mobile'}.contains(slot)) {
      throw ArgumentError('Invalid wallpaper slot');
    }
    final data = _json(
      await _authorized(
        () => _client
            .get(
              Uri.https('www.googleapis.com', '/drive/v3/files', {
                'spaces': 'appDataFolder',
                'q':
                    "appProperties has { key='format' and value='$wallpaperFormat' } and appProperties has { key='owner' and value='$owner' } and appProperties has { key='slot' and value='$slot' } and trashed = false",
                'orderBy': 'createdTime desc',
                'fields':
                    'incompleteSearch,files(id,size,md5Checksum,appProperties)',
                'pageSize': '1',
              }),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 30)),
      ),
    );
    if (data['incompleteSearch'] == true)
      throw const DriveSyncException('Wallpaper search incomplete.');
    final files = data['files'] as List? ?? const [];
    if (files.isEmpty) return null;
    final file = files.first as Map;
    final properties = file['appProperties'];
    final size = int.tryParse('${file['size']}');
    if (file['id'] is! String ||
        size == null ||
        size <= 0 ||
        size > 1500000 ||
        properties is! Map ||
        properties['format'] != wallpaperFormat ||
        properties['owner'] != owner ||
        properties['slot'] != slot) {
      throw const DriveSyncException('Invalid wallpaper backup.');
    }
    final checksum = file['md5Checksum'];
    if (checksum is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(checksum)) {
      throw const DriveSyncException('Invalid wallpaper checksum.');
    }
    return (id: file['id'] as String, size: size, digest: checksum);
  }

  Future<Uint8List> downloadWallpaper(
    ({String id, int size, String digest}) file,
  ) async {
    final bytes = await download(file.id);
    if (bytes.length != file.size ||
        md5.convert(bytes).toString() != file.digest) {
      throw const DriveSyncException('Wallpaper backup could not be verified.');
    }
    return bytes;
  }

  Future<Uint8List?> restoreWallpaper(String owner, String slot) async {
    final file = await latestWallpaper(owner, slot);
    return file == null ? null : downloadWallpaper(file);
  }

  @override
  Future<List<MirrorFile>> listFiles({DateTime? modifiedAfter}) async {
    final files = <MirrorFile>[];
    String? pageToken;
    final formats =
        [
              sectionFileFormat,
              scopedSectionFileFormat,
              deviceFileFormat,
              legacyBatchFormat,
            ]
            .map((f) => "appProperties has { key='format' and value='$f' }")
            .join(' or ');
    final since = modifiedAfter == null
        ? ''
        : " and modifiedTime > '${modifiedAfter.toUtc().toIso8601String()}'";
    do {
      final page = pageToken;
      final data = _json(
        await _authorized(
          () => _client
              .get(
                Uri.https('www.googleapis.com', '/drive/v3/files', {
                  'spaces': 'appDataFolder',
                  'q': '($formats) and trashed = false$since',
                  'fields':
                      'nextPageToken,files(id,modifiedTime,appProperties)',
                  'pageSize': '1000',
                  'pageToken': ?page,
                }),
                headers: _headers,
              )
              .timeout(const Duration(seconds: 30)),
        ),
      );
      for (final file in data['files'] as List? ?? const []) {
        if (_fileOf(file) case final parsed?) files.add(parsed);
      }
      pageToken = data['nextPageToken'] as String?;
    } while (pageToken != null);
    return files;
  }

  /// A SimpleMoney file from Drive's metadata, or null for anything else.
  static MirrorFile? _fileOf(Object? file) {
    if (file is! Map || file['trashed'] == true) return null;
    final properties = file['appProperties'] as Map? ?? const {};
    final format = properties['format'];
    if (format != sectionFileFormat &&
        format != scopedSectionFileFormat &&
        format != deviceFileFormat &&
        format != legacyBatchFormat) {
      return null;
    }
    final scoped = format == scopedSectionFileFormat;
    final scope = properties['scope'], owner = properties['owner'];
    if (scoped &&
        (!validSyncScope(scope is String ? scope : null) ||
            !validSyncOwner(owner is String ? owner : null) ||
            properties['section'] is! String))
      return null;
    final mirrorId = properties['mirrorId'];
    final sequence = int.tryParse('${properties['sequence']}');
    final modified = DateTime.tryParse('${file['modifiedTime']}');
    if (mirrorId is! String || sequence == null || modified == null) {
      return null;
    }
    return MirrorFile(
      id: file['id'] as String,
      mirrorId: mirrorId,
      sequence: sequence,
      modified: modified,
      isDeviceFile: format == deviceFileFormat,
      section: format == sectionFileFormat || scoped
          ? properties['section'] as String?
          : null,
      scope: scoped ? scope as String : null,
      owner: scoped ? owner as String : null,
      deviceName: properties['device'] is String
          ? properties['device'] as String
          : null,
      rows: int.tryParse('${properties['rows']}'),
      newest: int.tryParse('${properties['newest']}'),
      encryption: properties['enc'] as String?,
      encryptionAt: int.tryParse('${properties['encAt']}'),
    );
  }

  /// Native Drive responses include a trusted HTTP date. Browser CORS may
  /// hide it; in that case fall back to the immutable Drive creation stamp
  /// and the local forward-time observation. Do not grant a fresh marker
  /// based on a visibly incorrect system clock.
  void _checkPreviewClock(http.Response response) {
    final date = response.headers['date'];
    if (date == null) return;
    DateTime server;
    try {
      server = DateFormat(
        "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
        'en_US',
      ).parseUtc(date);
    } catch (_) {
      throw const DriveSyncException(
        'Could not verify the current time for your Pro preview.',
      );
    }
    if (DateTime.now().difference(server).abs() > const Duration(minutes: 5)) {
      throw const DriveSyncException(
        'Set your device date and time automatically, then try again.',
      );
    }
  }

  int _previewCreatedAt(Map file, String owner) {
    final properties = file['appProperties'];
    final stamp = DateTime.tryParse('${file['createdTime']}');
    if (properties is! Map ||
        properties['format'] != proPreviewFormat ||
        properties['owner'] != owner ||
        stamp == null ||
        stamp.millisecondsSinceEpoch <= 0) {
      throw const DriveSyncException(
        'Could not verify the Pro preview record.',
      );
    }
    return stamp.millisecondsSinceEpoch;
  }

  @override
  Future<int?> listProPreviewStart(String owner) async {
    if (!validSyncOwner(owner)) throw ArgumentError('Invalid preview account.');
    int? earliest;
    String? token;
    final seen = <String>{};
    do {
      final page = token;
      final response = await _authorized(
        () => _client
            .get(
              Uri.https('www.googleapis.com', '/drive/v3/files', {
                'spaces': 'appDataFolder',
                'q':
                    "appProperties has { key='format' and value='$proPreviewFormat' } and appProperties has { key='owner' and value='$owner' } and trashed = false",
                'fields': 'nextPageToken,incompleteSearch,files(createdTime,appProperties)',
                'pageSize': '1000',
                'pageToken': ?page,
              }),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 30)),
      );
      _checkPreviewClock(response);
      final data = _json(response);
      if (data['incompleteSearch'] == true || data['files'] is! List) {
        throw const DriveSyncException('Could not check your Pro preview yet.');
      }
      for (final file in data['files'] as List) {
        if (file is! Map)
          throw const DriveSyncException('Invalid preview record.');
        final at = _previewCreatedAt(file, owner);
        if (earliest == null || at < earliest) earliest = at;
      }
      token = data['nextPageToken'] as String?;
      if (token != null && !seen.add(token)) {
        throw const DriveSyncException(
          'Could not finish checking your preview.',
        );
      }
    } while (token != null);
    return earliest;
  }

  @override
  Future<int> createProPreview(String owner) async {
    // Check before creation; a concurrent activation may still race, so the
    // earliest Google-generated timestamp wins on every subsequent listing.
    final previous = await listProPreviewStart(owner);
    if (previous != null) return previous;
    final body = jsonEncode({
      'name': 'simple-money-pro-preview',
      'parents': ['appDataFolder'],
      'appProperties': {'format': proPreviewFormat, 'owner': owner},
    });
    final response = await _authorized(
      () => _client
          .post(
            Uri.https('www.googleapis.com', '/drive/v3/files', {
              'fields': 'id,createdTime,appProperties',
            }),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 30)),
    );
    _checkPreviewClock(response);
    final saved = _json(response);
    if (saved['id'] is! String) {
      throw const DriveSyncException(
        'Could not create the Pro preview record.',
      );
    }
    final created = _previewCreatedAt(saved, owner);
    final listed = await listProPreviewStart(owner);
    if (listed == null) {
      throw const DriveSyncException(
        'Could not confirm your Pro preview yet. Try again.',
      );
    }
    return listed < created ? listed : created;
  }

  @override
  Future<List<SyncEntitlement>> listSyncProofs() async {
    final proofs = <SyncEntitlement>[];
    String? token;
    do {
      final page = token;
      final data = _json(
        await _authorized(
          () => _client
              .get(
                Uri.https('www.googleapis.com', '/drive/v3/files', {
                  'spaces': 'appDataFolder',
                  'q':
                      "appProperties has { key='format' and value='$syncProofFormat' } and trashed = false",
                  'fields': 'nextPageToken,files(appProperties)',
                  'pageSize': '1000',
                  'pageToken': ?page,
                }),
                headers: _headers,
              )
              .timeout(const Duration(seconds: 30)),
        ),
      );
      for (final file in data['files'] as List? ?? const []) {
        if (file is Map && file['appProperties'] is Map) {
          final proof = SyncEntitlement.fromProperties(
            file['appProperties'] as Map,
          );
          if (proof != null) proofs.add(proof);
        }
      }
      token = data['nextPageToken'] as String?;
    } while (token != null);
    return proofs;
  }

  @override
  Future<String> publishSyncProof(
    SyncEntitlement proof, {
    String? fileId,
  }) async {
    if (!validSyncOwner(proof.owner) || !validSyncOwner(proof.publisher))
      throw ArgumentError('Invalid sync proof.');
    var id = fileId ?? await newFileId();
    Future<http.Response> send(bool replace) {
      final uri = Uri.https(
        'www.googleapis.com',
        replace ? '/drive/v3/files/$id' : '/drive/v3/files',
        {'fields': 'id,appProperties'},
      );
      final body = jsonEncode({
        if (!replace) ...{
          'id': id,
          'name': 'simple-money-pro-sync',
          'parents': ['appDataFolder'],
        },
        'appProperties': proof.properties,
      });
      final headers = {..._headers, 'Content-Type': 'application/json'};
      return (replace
              ? _client.patch(uri, headers: headers, body: body)
              : _client.post(uri, headers: headers, body: body))
          .timeout(const Duration(seconds: 30));
    }

    var response = await _authorized(() => send(fileId != null));
    if (response.statusCode == 404) {
      id = await newFileId();
      response = await _authorized(() => send(false));
    }
    if (response.statusCode == 409)
      response = await _authorized(() => send(true));
    final saved = _json(response);
    final properties = saved['appProperties'];
    if (saved['id'] != id ||
        properties is! Map ||
        proof.properties.entries.any((e) => properties[e.key] != e.value)) {
      throw const DriveSyncException('Could not verify the Pro sync record.');
    }
    return id;
  }

  @override
  Future<String> startToken() async =>
      _json(
            await _authorized(
              () => _client
                  .get(
                    Uri.https(
                      'www.googleapis.com',
                      '/drive/v3/changes/startPageToken',
                    ),
                    headers: _headers,
                  )
                  .timeout(const Duration(seconds: 30)),
            ),
          )['startPageToken']
          as String;

  @override
  Future<(List<MirrorFile>, String)> changesSince(String token) async {
    final files = <MirrorFile>[];
    var pageToken = token;
    while (true) {
      final page = pageToken;
      final response = await _authorized(
        () => _client
            .get(
              Uri.https('www.googleapis.com', '/drive/v3/changes', {
                'pageToken': page,
                'spaces': 'appDataFolder',
                'pageSize': '1000',
                'fields':
                    'nextPageToken,newStartPageToken,'
                    'changes(removed,file(id,modifiedTime,trashed,appProperties))',
              }),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 30)),
      );
      if (response.statusCode == 410 ||
          (response.statusCode == 400 && response.body.contains('pageToken'))) {
        throw const DriveChangeTokenExpired();
      }
      final data = _json(response);
      for (final change in data['changes'] as List? ?? const []) {
        if (change is! Map || change['removed'] == true) continue;
        if (_fileOf(change['file']) case final parsed?) files.add(parsed);
      }
      if (data['newStartPageToken'] case final String next) {
        return (files, next);
      }
      final next = data['nextPageToken'];
      if (next is! String) return (files, pageToken);
      pageToken = next;
    }
  }

  @override
  Future<Uint8List> download(String fileId) async {
    final response = await _authorized(
      () => _client
          .get(
            Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
              'alt': 'media',
            }),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 45)),
    );
    // Not JSON on success; _json only raises the matching sync error.
    if (response.statusCode >= 300) _json(response);
    return response.bodyBytes;
  }

  @override
  Future<void> deleteFile(String fileId) async {
    final response = await _authorized(
      () => _client
          .delete(
            Uri.https('www.googleapis.com', '/drive/v3/files/$fileId'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 30)),
    );
    // Already gone counts as deleted.
    if (response.statusCode == 404) return;
    if (response.statusCode >= 300) _json(response);
  }

  Map<String, dynamic> _json(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    if (_authorizationRejected(response)) {
      throw const DriveSyncException(
        'Reconnect your Google account to resume sync.',
      );
    }
    if (response.body.contains('storageQuotaExceeded')) {
      throw const DriveSyncException(
        'Google Drive is full. Free some space to resume sync.',
      );
    }
    if (response.statusCode == 429 ||
        response.body.contains('rateLimitExceeded') ||
        response.body.contains('userRateLimitExceeded')) {
      throw const DriveSyncException(
        'Google Drive is busy. Sync will retry automatically.',
      );
    }
    if (response.statusCode == 403) {
      throw const DriveSyncException(
        'Google Drive access is unavailable. Check app setup or reconnect your account.',
      );
    }
    throw const DriveSyncException(
      'Could not reach Google Drive. Sync will retry automatically.',
    );
  }

  @override
  void close() => _client.close();
}
