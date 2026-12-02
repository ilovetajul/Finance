import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

/// A Drive file, not a new FinanceFlow backup format.
class DriveBackupFile {
  final String id;
  final String name;
  final DateTime modifiedAt;

  const DriveBackupFile({
    required this.id,
    required this.name,
    required this.modifiedAt,
  });

  bool get isLegacyName => name == DriveBackupService.legacyName;
}

/// Append-only Drive appDataFolder transport. The caller owns the client.
class DriveBackupService {
  static const legacyName = 'financeflow_backup.json';
  static final _snapshotName = RegExp(
    r'^financeflow_backup_[0-9]+_[0-9a-f-]+\.json$',
  );
  static const _timeout = Duration(seconds: 30);

  final http.Client _client;
  final String _token;

  DriveBackupService({required http.Client client, required String token})
      : _client = client,
        _token = token;

  Map<String, String> get _headers => {'Authorization': 'Bearer $_token'};

  static void _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Do not expose response bodies, tokens or financial data in errors.
      throw StateError('Drive request failed (${response.statusCode})');
    }
  }

  static Map<String, dynamic> _object(http.Response response) {
    final value = jsonDecode(utf8.decode(response.bodyBytes));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid Drive response');
    }
    return value;
  }

  /// Never PATCH, DELETE or look up a file to overwrite.
  /// A failed/ambiguous POST is not retried automatically here.
  Future<void> upload(String content) async {
    final uuid = const Uuid().v4();
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final name = 'financeflow_backup_${stamp}_$uuid.json';
    final boundary = 'ff_${uuid.replaceAll('-', '')}';
    final metadata = jsonEncode({
      'name': name,
      'mimeType': 'application/json',
      'parents': ['appDataFolder'],
    });
    final body = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$content\r\n'
        '--$boundary--\r\n';
    final response = await _client.post(
      Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': 'id,name',
      }),
      headers: {
        ..._headers,
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: utf8.encode(body),
    ).timeout(_timeout);
    _check(response);
    final result = _object(response);
    final id = result['id'];
    if (id is! String || id.isEmpty || result['name'] != name) {
      throw const FormatException('Unconfirmed Drive upload');
    }
  }

  /// Fetch every page, including legacy fixed-name backups. Only a successful
  /// complete listing may return an empty list. Sort using Drive timestamps.
  Future<List<DriveBackupFile>> list() async {
    final files = <String, DriveBackupFile>{};
    final seenTokens = <String>{};
    String? pageToken;
    do {
      final response = await _client.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'q': "trashed = false and name contains 'financeflow_backup'",
          'fields': 'nextPageToken,incompleteSearch,files(id,name,modifiedTime)',
          'orderBy': 'modifiedTime desc',
          'pageSize': '100',
          if (pageToken != null) 'pageToken': pageToken,
        }),
        headers: _headers,
      ).timeout(_timeout);
      _check(response);
      final result = _object(response);
      if (result['incompleteSearch'] == true) {
        throw StateError('Incomplete Drive listing');
      }
      final rows = result['files'];
      if (rows is! List) {
        throw const FormatException('Invalid Drive file list');
      }
      for (final row in rows) {
        if (row is! Map<String, dynamic> || row['name'] is! String) {
          throw const FormatException('Invalid Drive file');
        }
        final name = row['name'] as String;
        if (name != legacyName && !_snapshotName.hasMatch(name)) continue;
        final id = row['id'];
        final modified = row['modifiedTime'];
        if (id is! String || id.isEmpty || modified is! String) {
          throw const FormatException('Invalid backup metadata');
        }
        files[id] = DriveBackupFile(
          id: id,
          name: name,
          modifiedAt: DateTime.parse(modified),
        );
      }
      final next = result['nextPageToken'];
      if (next != null && (next is! String || next.isEmpty)) {
        throw const FormatException('Invalid Drive page token');
      }
      pageToken = next as String?;
      if (pageToken != null && !seenTokens.add(pageToken)) {
        throw const FormatException('Repeated Drive page token');
      }
    } while (pageToken != null);
    return files.values.toList()
      ..sort((a, b) {
        final byTime = b.modifiedAt.compareTo(a.modifiedAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
  }

  /// Downloads only the file explicitly selected by the user.
  Future<String> download(String id) async {
    if (id.isEmpty) throw ArgumentError('Empty Drive file ID');
    final response = await _client.get(
      Uri(
        scheme: 'https',
        host: 'www.googleapis.com',
        pathSegments: ['drive', 'v3', 'files', id],
        queryParameters: {'alt': 'media'},
      ),
      headers: _headers,
    ).timeout(_timeout);
    _check(response);
    return utf8.decode(response.bodyBytes);
  }
}
