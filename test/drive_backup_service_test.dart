import 'dart:convert';

import 'package:financeflow/data/backup/drive_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(Object value, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(value)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  test('two uploads create distinct files and preserve the old backup', () async {
    const oldName = DriveBackupService.legacyName;
    final stored = <String, String>{oldName: 'old full backup'};
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/upload/drive/v3/files');
      expect(request.url.queryParameters['uploadType'], 'multipart');
      expect(request.headers['authorization'], 'Bearer test-token');
      final boundary = request.headers['content-type']!.split('boundary=').last;
      final parts = utf8.decode(request.bodyBytes).split('--$boundary');
      final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map;
      expect(meta['parents'], ['appDataFolder']);
      final name = meta['name'] as String;
      expect(name, isNot(oldName));
      expect(stored.containsKey(name), false);
      stored[name] = parts[2].split('\r\n\r\n')[1].trim();
      return reply({'id': 'id-${stored.length}', 'name': name});
    });
    addTearDown(client.close);
    final drive = DriveBackupService(client: client, token: 'test-token');
    await drive.upload('{"note":"পূর্ণ হিসাব"}');
    await drive.upload('{"note":"নতুন ছোট হিসাব"}');
    expect(stored.length, 3);
    expect(stored[oldName], 'old full backup');
    expect(stored.values, containsAll([
      '{"note":"পূর্ণ হিসাব"}', '{"note":"নতুন ছোট হিসাব"}',
    ]));
  });

  test('listing follows pages, includes legacy, and downloads selected ID', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      if (request.url.queryParameters['alt'] == 'media') {
        expect(request.url.path, '/drive/v3/files/old');
        return reply({'note': 'পুরোনো হিসাব'});
      }
      expect(request.url.queryParameters['spaces'], 'appDataFolder');
      final token = request.url.queryParameters['pageToken'];
      if (token == null) {
        return reply({
          'files': [], // Even an empty page can have a continuation.
          'nextPageToken': 'page2',
        });
      }
      expect(token, 'page2');
      return reply({
        'files': [
          {'id': 'old', 'name': DriveBackupService.legacyName,
            'modifiedTime': '2026-09-01T00:00:00Z'},
          {'id': 'new', 'name': 'financeflow_backup_123_abc.json',
            'modifiedTime': '2026-09-02T00:00:00Z'},
          {'id': 'other', 'name': 'financeflow_backup_notes.txt'},
        ],
      });
    });
    addTearDown(client.close);
    final drive = DriveBackupService(client: client, token: 'test-token');
    final files = await drive.list();
    expect(files.map((f) => f.id), ['new', 'old']);
    expect(files.last.isLegacyName, true);
    expect(jsonDecode(await drive.download(files.last.id)), {'note': 'পুরোনো হিসাব'});
  });

  test('successful complete empty listing is empty', () async {
    final client = MockClient((_) async => reply({'files': []}));
    addTearDown(client.close);
    expect(await DriveBackupService(client: client, token: 'x').list(), isEmpty);
  });

  test('listing HTTP failure is not an empty backup list', () async {
    final client = MockClient((_) async => reply({}, 403));
    addTearDown(client.close);
    final drive = DriveBackupService(client: client, token: 'x');
    await expectLater(drive.list(), throwsStateError);
  });

  test('failure on a later page is not a partial successful list', () async {
    final client = MockClient((request) async =>
        request.url.queryParameters['pageToken'] == null
            ? reply({'files': [], 'nextPageToken': 'next'})
            : reply({}, 503));
    addTearDown(client.close);
    await expectLater(DriveBackupService(client: client, token: 'x').list(),
        throwsStateError);
  });

  test('incomplete or malformed listings fail', () async {
    final incomplete = MockClient((_) async => reply({
      'files': [], 'incompleteSearch': true,
    }));
    final malformed = MockClient((_) async => reply({'files': 'bad'}));
    addTearDown(incomplete.close);
    addTearDown(malformed.close);
    await expectLater(DriveBackupService(client: incomplete, token: 'x').list(),
        throwsStateError);
    await expectLater(DriveBackupService(client: malformed, token: 'x').list(),
        throwsFormatException);
  });

  test('failed upload never falls back to overwrite or delete', () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.method, 'POST');
      return reply({}, 500);
    });
    addTearDown(client.close);
    await expectLater(DriveBackupService(client: client, token: 'x').upload('{}'),
        throwsStateError);
    expect(requests, 1);
  });

  test('upload without a confirmed file ID fails', () async {
    final client = MockClient((_) async => reply({}));
    addTearDown(client.close);
    await expectLater(DriveBackupService(client: client, token: 'x').upload('{}'),
        throwsFormatException);
  });

  test('failed selected download never supplies content for restore', () async {
    final client = MockClient((_) async => reply({}, 404));
    addTearDown(client.close);
    await expectLater(DriveBackupService(client: client, token: 'x').download('old'),
        throwsStateError);
  });
}
