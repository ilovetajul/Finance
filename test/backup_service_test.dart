import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:financeflow/data/backup/backup_service.dart';
import 'package:financeflow/data/backup/drive_backup_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:financeflow/data/local/database_helper.dart';
import 'package:financeflow/data/security/secret_store.dart';
import 'package:financeflow/domain/models/debt_model.dart';
import 'package:financeflow/domain/models/transaction.dart';
import 'test_helpers.dart';

class _MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async { values[key] = value; }
  @override
  Future<void> delete(String key) async { values.remove(key); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initFfi);

  late DatabaseHelper h;
  late Directory tmp;
  late BackupService svc;
  late _MemorySecretStore secrets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'user_name': 'Tajul', 'user_phone': '0170'});
    h = await openTestDb();
    tmp = Directory.systemTemp.createTempSync('ff_bk');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '${tmp.path}/docs',
    );
    secrets = _MemorySecretStore();
    svc = BackupService(helper: h, emergencyDir: () async => tmp, secretStore: secrets);
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'), null);
    await DatabaseHelper.resetForTesting();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<void> seed() async {
    await h.insertCategoryRow({'id': 'c1', 'name': 'খাবার', 'icon': '🍜', 'type': 'expense'});
    await h.insertTransaction(tx('t1', amount: 120.5));
    await h.insertTransaction(tx('t2', type: TransactionType.income, amount: 5000));
    await h.insertPerson(person('p1'));
    await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5000),
        mirror: tx('m1', amount: 5000, sourceId: 'd1'));
    await h.insertDebtTransaction(dtx('d2', 'p1', DebtType.received, 1000));
  }

  group('create backup', () {
    test('Drive snapshots keep the v2 payload and old data readable', () async {
      await seed();
      final full = await svc.buildBackupJson();
      // Use a second valid, smaller JSON snapshot without changing the DB.
      final smaller = jsonDecode(full) as Map<String, dynamic>;
      final rows = smaller['database']['transactions'] as List;
      smaller['database']['transactions'] = rows.where((r) => r['id'] == 't1').toList();
      smaller['debt']['persons'] = <Object>[];
      smaller['debt']['transactions'] = <Object>[];
      final partial = jsonEncode(smaller);
      final stored = <String, String>{'legacy': full};
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          final id = request.url.pathSegments.last;
          return http.Response.bytes(utf8.encode(stored[id]!), 200);
        }
        expect(request.method, 'POST');
        final boundary = request.headers['content-type']!.split('boundary=').last;
        final parts = utf8.decode(request.bodyBytes).split('--$boundary');
        final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map;
        final id = 'snapshot-${stored.length}';
        stored[id] = parts[2].split('\r\n\r\n')[1].trim();
        return http.Response.bytes(utf8.encode(jsonEncode({
          'id': id, 'name': meta['name'],
        })), 200);
      });
      addTearDown(client.close);
      final drive = DriveBackupService(client: client, token: 'test-token');
      await drive.upload(full);
      await drive.upload(partial);
      expect(stored['legacy'], full);
      expect(stored['snapshot-1'], full);
      expect(stored['snapshot-2'], partial);
      final restored = svc.parse(await drive.download('snapshot-1'));
      expect(restored.version, 3);
      expect(restored.transactions.length, 3);
      expect(restored.debtTransactions.length, 2);
      expect(svc.parse(await drive.download('snapshot-2')).transactions.length, 1);
      expect((await h.getAllTransactions()).length, 3);
      await h.insertTransaction(tx('extra', amount: 7));
      await svc.restore(restored, RestoreMode.replace);
      expect((await h.getAllTransactions()).map((t) => t.id).toSet(),
          {'t1', 't2', 'm1'});
      expect((await h.getAllDebtTransactions()).length, 2);
    });
    test('archived person state survives backup and merges to another phone', () async {
      await seed();
      await h.archivePerson('p1');

      final parsed = svc.parse(await svc.buildBackupJson());
      expect(parsed.persons.single['isArchived'], isTrue);

      // Simulate the same person being active on a second phone. An archived
      // snapshot must win during Merge and must not remove any ledger history.
      await (await h.database).update(
        'debt_persons',
        {'isArchived': 0},
        where: 'id = ?',
        whereArgs: ['p1'],
      );
      expect(await h.getAllPersons(), hasLength(1));

      await svc.restore(parsed, RestoreMode.merge);

      expect(await h.getAllPersons(), isEmpty);
      expect((await h.getAllPersonsIncludingArchived()).single.isArchived, isTrue);
      expect((await h.getAllDebtTransactions()).map((t) => t.id).toSet(), {'d1', 'd2'});
      expect((await h.getAllTransactions()).map((t) => t.id).toSet(), {'t1', 't2', 'm1'});
    });

    test('contains transactions, categories, debt persons, debt transactions, settings',
        () async {
      await seed();
      final j = jsonDecode(await svc.buildBackupJson()) as Map<String, dynamic>;
      expect(j['backupVersion'], 3);
      expect(j['appName'], 'FinanceFlow');
      expect(j['appVersion'], isNotNull);
      expect(j['schemaVersion'], 3);
      expect((j['createdAt'] as String).endsWith('Z'), true); // unambiguous UTC
      expect((j['database']['transactions'] as List).length, 3);
      expect((j['database']['categories'] as List).length, 1);
      expect((j['debt']['persons'] as List).length, 1);
      expect((j['debt']['transactions'] as List).length, 2);
      expect(j['settings']['userName'], 'Tajul');
      expect(jsonEncode(j).contains('pin'), false); // no PIN material
    });

    test('file name is Android-safe and descriptive', () {
      expect(BackupService.fileName(DateTime(2026, 9, 30, 20, 15)),
          'FinanceFlow_Backup_2026-09-30_2015.json');
    });
  });

  group('PIN / security data is never part of a backup', () {
    test('backup JSON contains no PIN, hash or lock settings', () async {
      SharedPreferences.setMockInitialValues({
        'user_name': 'Tajul',
        'pin_enabled': true,
        'app_pin': '7391',
        'lock_timeout_seconds': 60,
        'pin_fail_count': 2,
      });
      await seed();
      final json = await svc.buildBackupJson();
      expect(json, isNot(contains('7391')));
      for (final k in ['app_pin', 'pin_enabled', 'pin_hash', 'lock_timeout', 'pin_fail']) {
        expect(json, isNot(contains(k)), reason: k);
      }
    });

    test('restoring a backup does not touch the PIN or lock settings', () async {
      SharedPreferences.setMockInitialValues({
        'pin_enabled': true, 'lock_timeout_seconds': 300, 'user_name': 'Old',
      });
      await seed();
      final parsed = svc.parse(await svc.buildBackupJson());
      await svc.restore(parsed, RestoreMode.replace);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('pin_enabled'), true);
      expect(p.getInt('lock_timeout_seconds'), 300);
    });
  });

  group('portable image backup', () {
    test('profile and debt-person photos are included and restored to managed storage', () async {
      final docs = Directory('${tmp.path}/docs');
      final profile = Directory('${docs.path}/financeflow_media/profile');
      final debt = Directory('${docs.path}/financeflow_media/debt_people');
      await profile.create(recursive: true);
      await debt.create(recursive: true);
      final profileFile = File('${profile.path}/profile.jpg');
      final debtFile = File('${debt.path}/person.png');
      await profileFile.writeAsBytes([1, 2, 3, 4]);
      await debtFile.writeAsBytes([5, 6, 7, 8]);
      SharedPreferences.setMockInitialValues({
        'user_name': 'Tajul', 'user_photo': profileFile.path,
      });
      await h.insertPerson(DebtPerson(
        id: 'photo-person', name: 'Photo Person', phone: '017',
        imagePath: debtFile.path,
      ));

      final encrypted = await svc.buildEncryptedBackupJson(
        password: 'portable-safe-passphrase',
      );
      expect(encrypted, isNot(contains('profile.jpg')));
      final parsed = await svc.parseBackup(
        encrypted, password: 'portable-safe-passphrase',
      );
      expect(parsed.mediaFiles.keys, containsAll(['profile', 'debt_person:photo-person']));

      await svc.restore(parsed, RestoreMode.replace);
      final prefs = await SharedPreferences.getInstance();
      final restoredProfile = File(prefs.getString('user_photo')!);
      final restoredPerson = (await h.getAllPersons()).single;
      final restoredDebtPhoto = File(restoredPerson.imagePath!);
      expect(await restoredProfile.readAsBytes(), [1, 2, 3, 4]);
      expect(await restoredDebtPhoto.readAsBytes(), [5, 6, 7, 8]);
      expect(restoredProfile.path, isNot(profileFile.path));
      expect(restoredDebtPhoto.path, isNot(debtFile.path));
    });

    test('oversized base64 media is rejected before decoding', () async {
      const maxImageBytes = 10 * 1024 * 1024;
      const maxBase64Chars = ((maxImageBytes + 2) ~/ 3) * 4;
      final oversized = jsonEncode({
        'backupVersion': 3,
        'appName': 'FinanceFlow',
        'appVersion': '1.0.0',
        'schemaVersion': 3,
        'createdAt': DateTime.utc(2026).toIso8601String(),
        'database': {'transactions': [], 'categories': []},
        'debt': {'persons': [], 'transactions': []},
        'settings': {},
        'mediaFiles': {
          'profile': {'extension': '.jpg', 'data': 'A' * (maxBase64Chars + 4)},
        },
      });
      expect(() => svc.parse(oversized), throwsA(isA<BackupException>()));
    });

    test('images outside the managed media folder are never embedded', () async {
      final outside = File('${tmp.path}/private.jpg')..writeAsBytesSync([9, 8, 7]);
      SharedPreferences.setMockInitialValues({'user_photo': outside.path});
      await h.insertPerson(DebtPerson(
        id: 'external', name: 'External', phone: '',
        imagePath: outside.path,
      ));
      final parsed = await svc.parse(await svc.buildBackupJson());
      expect(parsed.mediaFiles, isEmpty);
      expect(parsed.persons.single['imagePath'], isNull);
    });
  });

  group('encrypted backup codec', () {
    test('encrypted backup hides payload and restores through async parser', () async {
      await seed();
      const password = 'portable-safe-passphrase';
      final encrypted = await svc.buildEncryptedBackupJson(password: password);
      expect(encrypted, contains('financeflow-encrypted-backup'));
      expect(encrypted, isNot(contains('Tajul')));
      expect(encrypted, isNot(contains('পূর্ণ হিসাব')));
      final parsed = await svc.parseBackup(encrypted, password: password);
      expect(parsed.transactions.length, 3);
      expect(parsed.persons.length, 1);
      expect(parsed.debtTransactions.length, 2);
    });

    test('encrypted backup rejects missing and incorrect passwords', () async {
      await seed();
      final encrypted = await svc.buildEncryptedBackupJson(
        password: 'portable-safe-passphrase',
      );
      await expectLater(
        svc.parseBackup(encrypted),
        throwsA(isA<BackupException>()),
      );
      await expectLater(
        svc.parseBackup(encrypted, password: 'another-wrong-passphrase'),
        throwsA(isA<BackupException>()),
      );
    });

    test('async parser keeps old plaintext v2 backups readable', () async {
      await seed();
      final current = jsonDecode(await svc.buildBackupJson()) as Map<String, dynamic>;
      current['backupVersion'] = 2;
      current.remove('mediaFiles');
      final legacyCompatible = jsonEncode(current);
      final parsed = await svc.parseBackup(legacyCompatible);
      expect(parsed.version, 2);
      expect(parsed.transactions.length, 3);
    });
  });

  group('encrypted emergency backup', () {
    test('pre-restore snapshot is encrypted and can be validated with its password', () async {
      await seed();
      final path = await svc.createEmergencyBackup();
      final content = await File(path).readAsString();
      expect(content, contains('financeflow-encrypted-backup'));
      expect(content, isNot(contains('Tajul')));
      final parsed = await svc.parseEmergencyBackup(path);
      expect(parsed.transactions.length, 3);
      expect(parsed.debtTransactions.length, 2);
    });
  });

  group('validation', () {
    Future<String> validJson() async {
      await seed();
      return svc.buildBackupJson();
    }

    void expectInvalid(String text) {
      expect(() => svc.parse(text),
          throwsA(isA<BackupException>().having((e) => e.userMessage, 'msg', Msg.invalid)));
    }

    test('valid backup parses', () async {
      final b = svc.parse(await validJson());
      expect(b.transactions.length, 3);
      expect(b.persons.length, 1);
      expect(b.includesDebt, true);
    });

    test('garbage / not JSON / wrong shape', () {
      expectInvalid('not json at all');
      expectInvalid('[]');
      expectInvalid('{}');
      expectInvalid('');
    });

    test('missing required collection', () async {
      final m = jsonDecode(await validJson()) as Map<String, dynamic>;
      (m['debt'] as Map).remove('transactions');
      expectInvalid(jsonEncode(m));
    });

    test('bad amount, bad date, bad type, duplicate id, dangling reference', () async {
      final text = await validJson(); // seed once
      Map<String, dynamic> base0() => jsonDecode(text) as Map<String, dynamic>;
      Future<Map<String, dynamic>> base() async => base0();

      var m = await base();
      m['database']['transactions'][0]['amount'] = 'abc';
      expectInvalid(jsonEncode(m));

      m = await base();
      m['database']['transactions'][0]['amount'] = -5;
      expectInvalid(jsonEncode(m));

      m = await base();
      m['database']['transactions'][0]['amount'] = 1000000000;
      expectInvalid(jsonEncode(m));

      m = await base();
      m['database']['transactions'][0]['date'] = 'yesterday';
      expectInvalid(jsonEncode(m));

      m = await base();
      m['database']['transactions'][0]['type'] = 'transfer';
      expectInvalid(jsonEncode(m));

      m = await base();
      m['database']['transactions'][1]['id'] = m['database']['transactions'][0]['id'];
      expectInvalid(jsonEncode(m));

      m = await base();
      m['debt']['transactions'][0]['personId'] = 'nobody';
      expectInvalid(jsonEncode(m));
    });

    test('maximum supported amount is preserved as exact integer poisha in backup', () async {
      final m = jsonDecode(await validJson()) as Map<String, dynamic>;
      m['database']['transactions'][0]['amount'] = 999999999.99;
      final parsed = svc.parse(jsonEncode(m));
      expect(parsed.transactions[0]['amount'], 999999999.99);
      expect(parsed.transactions[0]['amountPaise'], 99999999999);
    });

    test('newer backup version is rejected with the dedicated message', () async {
      final m = jsonDecode(await validJson()) as Map<String, dynamic>;
      m['backupVersion'] = 4;
      expect(() => svc.parse(jsonEncode(m)),
          throwsA(isA<BackupException>().having((e) => e.userMessage, 'msg', Msg.newer)));
    });

    test('legacy (old app) backup is upgraded and has no debt section', () {
      final legacy = jsonEncode({
        'version': 2,
        'exportedAt': '2026-09-01T10:00:00.000',
        'transactions': [
          {'id': 'x', 'type': 'income', 'category': 'বেতন', 'amount': 10.0,
           'note': 'n', 'date': '2026-09-01T10:00:00.000', 'icon': '💼'}
        ],
        'categories': [
          {'id': 'i1', 'name': 'বেতন', 'icon': '💼', 'type': 'income'}
        ],
      });
      final b = svc.parse(legacy);
      expect(b.isLegacy, true);
      expect(b.includesDebt, false);
      expect(b.transactions.single['sourceId'], isNull);
    });
  });

  group('restore', () {
    test('replace: restores everything, writes a valid emergency backup of old data',
        () async {
      // backup of data set B
      await seed();
      final backupB = await svc.buildBackupJson();
      // current data = something else (A)
      await h.deleteDebtTransaction('d1');
      await h.deleteDebtTransaction('d2');
      await h.deletePersonCascade('p1');
      await h.insertTransaction(tx('onlyA', amount: 7));

      final parsed = svc.parse(backupB);
      final report = await svc.restore(parsed, RestoreMode.replace);

      expect((await h.getAllTransactions()).map((t) => t.id).toSet(), {'t1', 't2', 'm1'});
      expect((await h.getAllPersons()).length, 1);
      expect((await h.getAllDebtTransactions()).length, 2);
      expect((await h.getCategoryRows()).length, 1);
      expect(report.persons, 1);

      // emergency backup exists, is valid, and holds the PRE-restore data (A)
      final f = File(report.emergencyBackupPath);
      expect(f.existsSync(), true);
      final emergency = await svc.parseEmergencyBackup(f.path);
      expect(emergency.transactions.map((e) => e['id']), contains('onlyA'));
    });

    test('dates survive backup -> restore unchanged (no timezone shift)', () async {
      await h.insertTransaction(tx('late', date: '2026-09-30T23:59:59.000'));
      await h.insertTransaction(tx('early', date: '2026-09-30T00:00:00.000'));
      final b = svc.parse(await svc.buildBackupJson());
      await svc.restore(b, RestoreMode.replace);
      final db = await h.database;
      final rows = await db.query('transactions', orderBy: 'id');
      expect(rows.map((r) => r['date']),
          ['2026-09-30T00:00:00.000', '2026-09-30T23:59:59.000']);
    });

    test('failed restore does not destroy current data (atomic rollback)', () async {
      await seed();
      final before = (await h.getAllTransactions()).length;

      // Bypass parse(): two rows share an id, so the insert fails midway.
      final broken = ParsedBackup(
        version: 2, isLegacy: false, appVersion: null, createdAt: null,
        transactions: [
          {'id': 'z', 'type': 'income', 'category': 'c', 'amount': 1.0, 'note': '',
           'date': '2026-01-01T00:00:00.000', 'icon': '', 'sourceId': null},
          {'id': 'z', 'type': 'income', 'category': 'c', 'amount': 2.0, 'note': '',
           'date': '2026-01-01T00:00:00.000', 'icon': '', 'sourceId': null},
        ],
        categories: const [], persons: const [], debtTransactions: const [],
        settings: const {}, includesCategories: true, includesDebt: true,
      );
      await expectLater(
          svc.restore(broken, RestoreMode.replace),
          throwsA(isA<BackupException>()
              .having((e) => e.userMessage, 'msg', Msg.restoreFailed)));

      expect((await h.getAllTransactions()).length, before);
      expect((await h.getAllPersons()).length, 1);
      expect((await h.getAllDebtTransactions()).length, 2);
      expect((await h.getCategoryRows()).length, 1);
    });

    test('restore is aborted (data untouched) if the emergency backup cannot be written',
        () async {
      await seed();
      final failing = BackupService(
          helper: h, emergencyDir: () async => throw const FileSystemException('disk'), secretStore: secrets);
      final parsed = svc.parse(await svc.buildBackupJson());
      await expectLater(
          failing.restore(parsed, RestoreMode.replace),
          throwsA(isA<BackupException>()
              .having((e) => e.userMessage, 'msg', Msg.emergencyFailed)));
      expect((await h.getAllTransactions()).length, 3);
    });

    String legacyJson(int version, {String? sourceId}) => jsonEncode({
      'version': version,
      'transactions': [
        {'id': 'x', 'type': 'income', 'category': 'বেতন', 'amount': 10.0,
          'note': 'n', 'date': '2026-09-01T10:00:00.000', 'icon': '💼',
          if (sourceId != null) 'sourceId': sourceId},
      ],
      if (version == 2) 'categories': [
        {'id': 'i1', 'name': 'বেতন', 'icon': '💼', 'type': 'income'},
      ],
    });

    Future<String> databaseSnapshot() async {
      final db = await h.database;
      return jsonEncode({
        for (final table in ['transactions', 'categories', 'debt_persons', 'debt_transactions'])
          table: await db.query(table, orderBy: 'id'),
      });
    }

    for (final version in [1, 2]) {
      test('legacy v$version replace refuses to delete debt-linked ledger', () async {
        await seed();
        final before = await databaseSnapshot();
        final legacy = svc.parse(legacyJson(version));
        await expectLater(svc.restore(legacy, RestoreMode.replace),
            throwsA(isA<BackupException>().having(
                (e) => e.userMessage, 'msg', Msg.legacyLinkedReplace)));
        expect(await databaseSnapshot(), before);
        final mirror = (await h.getAllTransactions()).firstWhere((t) => t.id == 'm1');
        expect(mirror.sourceId, 'd1');
        expect(mirror.amount, 5000);
        expect((await h.getAllDebtTransactions()).length, 2);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('user_name'), 'Tajul');
      });

      test('legacy v$version merge keeps linked ledger and adds new rows', () async {
        await seed();
        final legacy = svc.parse(legacyJson(version));
        final result = await svc.restore(legacy, RestoreMode.merge);
        expect(result.transactions, 1);
        final rows = await h.getAllTransactions();
        expect(rows.map((t) => t.id).toSet(), {'t1', 't2', 'm1', 'x'});
        expect(rows.firstWhere((t) => t.id == 'm1').sourceId, 'd1');
        expect(rows.firstWhere((t) => t.id == 'm1').amount, 5000);
        expect((await h.getAllDebtTransactions()).length, 2);
        final before = await databaseSnapshot();
        expect((await svc.restore(legacy, RestoreMode.merge)).transactions, 0);
        expect(await databaseSnapshot(), before);
      });

      test('legacy v$version replace remains allowed without linked ledger', () async {
        await h.insertCategoryRow({'id': 'c1', 'name': 'খাবার', 'icon': '🍜', 'type': 'expense'});
        await h.insertTransaction(tx('ordinary', amount: 100));
        await h.insertPerson(person('p1'));
        await h.insertDebtTransaction(dtx('d2', 'p1', DebtType.received, 1000));
        final db = await h.database;
        final people = await db.query('debt_persons');
        final debts = await db.query('debt_transactions');
        await svc.restore(svc.parse(legacyJson(version)), RestoreMode.replace);
        expect((await h.getAllTransactions()).map((t) => t.id), ['x']);
        expect(await db.query('debt_persons'), people);
        expect(await db.query('debt_transactions'), debts);
        expect((await h.getCategoryRows()).single['id'], version == 1 ? 'c1' : 'i1');
      });

      test('legacy v$version parser refuses incoming sourceId without debt', () {
        expect(() => svc.parse(legacyJson(version, sourceId: 'd1')),
            throwsA(isA<BackupException>().having(
                (e) => e.userMessage, 'msg', Msg.legacySourceId)));
      });
    }

    test('restore refuses incoming legacy sourceId even when parser bypassed', () async {
      await seed();
      final before = await databaseSnapshot();
      final b = svc.parse(legacyJson(1));
      b.transactions.single['sourceId'] = 'd1';
      for (final mode in RestoreMode.values) {
        await expectLater(svc.restore(b, mode),
            throwsA(isA<BackupException>().having(
                (e) => e.userMessage, 'msg', Msg.legacySourceId)));
        expect(await databaseSnapshot(), before);
      }
    });

    test('merge never duplicates and never deletes', () async {
      await seed();
      final parsed = svc.parse(await svc.buildBackupJson());
      await h.insertTransaction(tx('extra', amount: 1));

      final r1 = await svc.restore(parsed, RestoreMode.merge);
      expect(r1.transactions, 0);
      expect(r1.persons, 0);
      expect(r1.debtTransactions, 0);
      expect(r1.categories, 0);
      expect((await h.getAllTransactions()).length, 4); // 3 + extra, nothing lost
    });

    test('merge adds only the missing records', () async {
      await seed();
      final parsed = svc.parse(await svc.buildBackupJson());
      await h.deleteTransaction('t1');
      final r = await svc.restore(parsed, RestoreMode.merge);
      expect(r.transactions, 1);
      expect((await h.getAllTransactions()).length, 3);
    });
  });

  group('merge: ID conflicts', () {
    Future<String> snapshot() async {
      final db = await h.database;
      final out = <String, Object?>{};
      for (final t in ['transactions', 'categories', 'debt_persons', 'debt_transactions']) {
        out[t] = await db.query(t, orderBy: 'id');
      }
      return jsonEncode(out);
    }

    Future<ParsedBackup> backupOfSeed() async {
      await seed();
      return svc.parse(await svc.buildBackupJson());
    }

    Future<void> update(String table, Map<String, Object?> values, String id) async {
      final db = await h.database;
      await db.update(table, values, where: 'id = ?', whereArgs: [id]);
    }

    Matcher conflictOn(String table, String id) => throwsA(isA<BackupConflictException>().having(
        (e) => e.conflicts.map((c) => '${c.table}:${c.id}').toList(), 'conflicts', contains('$table:$id')));

    test('same ID + same content is treated as already existing (no conflict, nothing duplicated)', () async {
      final b = await backupOfSeed();
      final before = await snapshot();
      final r = await svc.restore(b, RestoreMode.merge);
      expect([r.transactions, r.categories, r.persons, r.debtTransactions], [0, 0, 0, 0]);
      expect(await snapshot(), before);
    });

    test('same ID + different content is an ID conflict: refused, with a clear message, nothing changed', () async {
      final b = await backupOfSeed();
      // existing d1 now looks like "Karim, 10000" while the backup says "Rahim, 5000"
      await h.insertPerson(person('p2', 'Karim'));
      await update('debt_transactions', {'personId': 'p2', 'amount': 10000.0, 'amountPaise': 1000000}, 'd1');
      final before = await snapshot();

      try {
        await svc.restore(b, RestoreMode.merge);
        fail('expected a BackupConflictException');
      } on BackupConflictException catch (e) {
        expect(e, isA<BackupException>()); // so the existing UI shows e.userMessage
        expect(e.userMessage, contains('Merge করা যায়নি'));
        expect(e.userMessage, isNot(contains('d1'))); // no IDs in the user-facing text
        expect(e.conflicts.map((c) => '${c.table}:${c.id}'), contains('debt_transactions:d1'));
      }
      expect(await snapshot(), before); // atomic: the refused merge wrote nothing
    });

    test('a ledger entry whose sourceId points at a CONFLICTED debt transaction is never linked to it', () async {
      final b = await backupOfSeed(); // contains m1 (sourceId = d1)
      // Simulate an absent mirror row directly; the public helper correctly blocks
      // deleting debt-linked rows, so this fixture intentionally bypasses that API.
      final db = await h.database;
      await db.delete('transactions', where: 'id = ?', whereArgs: ['m1']);
      await update('debt_transactions', {'amount': 9999.0}, 'd1'); // d1 exists with different content
      final before = await snapshot();

      await expectLater(svc.restore(b, RestoreMode.merge), conflictOn('debt_transactions', 'd1'));

      final all = await h.getAllTransactions();
      expect(all.where((t) => t.id == 'm1'), isEmpty); // not inserted
      expect(all.where((t) => t.sourceId == 'd1'), isEmpty); // nothing attached to the wrong d1
      expect(await snapshot(), before);
    });

    test('a normal merge still adds new records and links them to the right debt transaction', () async {
      await seed();
      await h.insertPerson(person('p2', 'Karim'));
      await h.insertDebtTransaction(dtx('d3', 'p2', DebtType.gave, 70),
          mirror: tx('m3', amount: 70, sourceId: 'd3'));
      final b = svc.parse(await svc.buildBackupJson());
      await h.deletePersonCascade('p2'); // the database no longer has p2 / d3 / m3

      final r = await svc.restore(b, RestoreMode.merge);

      expect([r.persons, r.debtTransactions, r.transactions], [1, 1, 1]);
      final all = await h.getAllTransactions();
      expect(all.firstWhere((t) => t.id == 'm3').sourceId, 'd3');
      expect((await h.getAllDebtTransactions()).map((d) => d.id), containsAll(['d1', 'd2', 'd3']));
      expect((await h.getAllPersons()).map((p) => p.id), containsAll(['p1', 'p2']));
      expect((await h.getAllDebtTransactions()).firstWhere((d) => d.id == 'd1').amount, 5000);
    });

    test('Replace restore is unaffected by ID conflicts', () async {
      final b = await backupOfSeed();
      await update('debt_transactions', {'amount': 9999.0}, 'd1');
      await svc.restore(b, RestoreMode.replace);
      expect((await h.getAllDebtTransactions()).firstWhere((d) => d.id == 'd1').amount, 5000);
    });

    test('every record type is checked: person, category, ledger entry and its sourceId', () async {
      final b = await backupOfSeed();
      await update('debt_persons', {'name': 'Someone else'}, 'p1');
      await update('categories', {'name': 'Renamed'}, 'c1');
      await update('transactions', {'amount': 1.0}, 't1');
      await update('transactions', {'sourceId': null}, 'm1');
      final before = await snapshot();

      try {
        await svc.restore(b, RestoreMode.merge);
        fail('expected a BackupConflictException');
      } on BackupConflictException catch (e) {
        final ids = e.conflicts.map((c) => '${c.table}:${c.id}').toSet();
        expect(ids, containsAll(['debt_persons:p1', 'categories:c1', 'transactions:t1', 'transactions:m1']));
      }
      expect(await snapshot(), before);
    });

    test('cosmetic / device-local differences (icons, a person photo path) are NOT conflicts', () async {
      final b = await backupOfSeed();
      await update('transactions', {'icon': '🎯'}, 't1');
      await update('categories', {'icon': '🎯'}, 'c1');
      await update('debt_persons', {'imagePath': '/some/other/device/photo.jpg'}, 'p1');
      final r = await svc.restore(b, RestoreMode.merge);
      expect([r.transactions, r.categories, r.persons, r.debtTransactions], [0, 0, 0, 0]);
    });
  });
}
