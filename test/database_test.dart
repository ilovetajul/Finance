import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart' as p;
import 'package:financeflow/data/local/database_helper.dart';
import 'package:financeflow/data/local/migration_service.dart';
import 'package:financeflow/domain/models/debt_model.dart';
import 'package:financeflow/domain/models/transaction.dart';
import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initFfi);
  tearDown(() async => DatabaseHelper.resetForTesting());

  group('transactions', () {
    test('add income / expense, edit, delete', () async {
      final h = await openTestDb();
      await h.insertTransaction(tx('a', type: TransactionType.income, amount: 500));
      await h.insertTransaction(tx('b', amount: 120.5));
      var all = await h.getAllTransactions();
      expect(all.length, 2);

      await h.updateTransaction(tx('b', amount: 99.25, type: TransactionType.income));
      all = await h.getAllTransactions();
      final b = all.firstWhere((t) => t.id == 'b');
      expect(b.amount, 99.25);
      expect((await (await h.database).query('transactions', where: 'id = ?', whereArgs: ['b'])).single['amountPaise'], 9925);
      expect(b.type, TransactionType.income);

      await h.deleteTransaction('a');
      expect((await h.getAllTransactions()).map((t) => t.id), ['b']);
    });

    test('duplicate ledger IDs are rejected without replacing existing financial rows', () async {
      final h = await openTestDb();
      await h.insertTransaction(tx('same', amount: 100));
      await expectLater(
        h.insertTransaction(tx('same', amount: 900)),
        throwsA(anything),
      );
      final stored = (await h.getAllTransactions()).single;
      expect(stored.id, 'same');
      expect(stored.amount, 100);

      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(
        dtx('d1', 'p1', DebtType.gave, 500),
        mirror: tx('linked', amount: 500, sourceId: 'd1'),
      );
      await expectLater(
        h.insertTransaction(tx('linked', amount: 999)),
        throwsA(anything),
      );
      final linked = (await h.getAllTransactions())
          .singleWhere((t) => t.id == 'linked');
      expect(linked.amount, 500);
      expect(linked.sourceId, 'd1');
    });


    test('concurrent ledger writes persist distinct rows and reject duplicate IDs safely', () async {
      final h = await openTestDb();

      // Independent writes started together must both survive.
      await Future.wait([
        h.insertTransaction(tx('parallel-a', amount: 125.25)),
        h.insertTransaction(tx('parallel-b', amount: 275.50)),
      ]);
      final distinct = await h.getAllTransactions();
      expect(distinct.map((t) => t.id).toSet(), {'parallel-a', 'parallel-b'});

      // Competing writes for one primary key: exactly one may win, and the
      // losing write must never replace the winner's financial amount.
      final outcomes = await Future.wait([
        () async {
          try {
            await h.insertTransaction(tx('parallel-duplicate', amount: 100));
            return true;
          } catch (_) {
            return false;
          }
        }(),
        () async {
          try {
            await h.insertTransaction(tx('parallel-duplicate', amount: 200));
            return true;
          } catch (_) {
            return false;
          }
        }(),
      ]);
      expect(outcomes.where((inserted) => inserted).length, 1);
      expect(outcomes.where((inserted) => !inserted).length, 1);
      final duplicate = (await h.getAllTransactions())
          .where((t) => t.id == 'parallel-duplicate').toList();
      expect(duplicate.length, 1);
      expect([100.0, 200.0], contains(duplicate.single.amount));
    });
    test('bulk ledger insert rejects duplicate IDs without replacing or partially inserting', () async {
      final h = await openTestDb();
      await h.insertTransaction(tx('existing', amount: 100));
      await expectLater(
        h.insertAll([
          tx('new-row', amount: 200),
          tx('existing', amount: 900),
        ]),
        throwsA(anything),
      );
      final stored = await h.getAllTransactions();
      expect(stored.map((t) => t.id).toSet(), {'existing'});
      expect(stored.single.amount, 100);
    });

    test('database write boundary rejects amounts outside supported range', () async {
      final h = await openTestDb();
      await expectLater(
        h.insertTransaction(tx('too-large', amount: 1000000000)),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        h.insertTransaction(tx('negative', amount: -1)),
        throwsA(isA<ArgumentError>()),
      );
      expect(await h.getAllTransactions(), isEmpty);

      await h.insertPerson(person('p1'));
      await expectLater(
        h.insertDebtTransaction(dtx('bad-debt', 'p1', DebtType.gave, 1000000000)),
        throwsA(isA<ArgumentError>()),
      );
      expect(await h.getAllDebtTransactions(), isEmpty);
    });

    test('null note in database does not crash parsing', () async {
      final h = await openTestDb();
      final db = await h.database;
      await db.insert('transactions', {
        'id': 'n', 'type': 'income', 'category': 'বেতন', 'amount': 1.0,
        'note': null, 'date': '2026-01-01T00:00:00.000', 'icon': '💼',
      });
      final all = await h.getAllTransactions();
      expect(all.single.note, '');
    });
  });

  group('debt', () {
    test('balance = gave - received; summary counts', () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5000));
      await h.insertDebtTransaction(dtx('d2', 'p1', DebtType.received, 1000));
      final s = await h.getPersonDeletionSummary('p1');
      expect(s.debtTransactionCount, 2);
      expect(s.balance, 4000);
      expect(s.linkedLedgerCount, 0);
    });

    test('foreign key rejects debt transaction for unknown person', () async {
      final h = await openTestDb();
      await expectLater(
          h.insertDebtTransaction(dtx('d1', 'ghost', DebtType.gave, 10)),
          throwsA(anything));
    });

    test('archiving a person preserves debt history and linked ledger entries', () async {
      final h = await openTestDb();
      await h.insertPerson(person('archived-person'));
      await h.insertDebtTransaction(
        dtx('archived-debt', 'archived-person', DebtType.gave, 4200),
        mirror: tx('archived-ledger', amount: 4200, sourceId: 'archived-debt'),
      );

      await h.archivePerson('archived-person');

      expect(await h.getAllPersons(), isEmpty);
      final archived = await h.getAllPersonsIncludingArchived();
      expect(archived.single.id, 'archived-person');
      expect(archived.single.isArchived, isTrue);
      expect((await h.getAllDebtTransactions()).single.id, 'archived-debt');
      expect((await h.getAllTransactions()).single.id, 'archived-ledger');
    });

    test('deleting a person removes ALL their debt records and linked ledger entries',
        () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertPerson(person('p2', 'Karim'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5000),
          mirror: tx('m1', amount: 5000, sourceId: 'd1'));
      await h.insertDebtTransaction(dtx('d2', 'p1', DebtType.received, 1000));
      await h.insertDebtTransaction(dtx('d3', 'p2', DebtType.gave, 70));
      await h.insertTransaction(tx('keep'));

      final summary = await h.getPersonDeletionSummary('p1');
      expect(summary.linkedLedgerCount, 1);

      await h.deletePersonCascade('p1');

      final persons = await h.getAllPersons();
      final debts = await h.getAllDebtTransactions();
      expect(persons.map((e) => e.id), ['p2']);
      expect(debts.map((e) => e.id), ['d3']); // no orphans
      expect((await h.getAllTransactions()).map((t) => t.id), ['keep']);
    });

    test('failed person delete rolls back everything', () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5));
      await expectLater(h.deletePersonCascade('does-not-exist'), throwsA(anything));
      expect((await h.getAllDebtTransactions()).length, 1);
      expect((await h.getAllPersons()).length, 1);
    });

    test('deleting a debt transaction removes its linked ledger entry', () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5000),
          mirror: tx('m1', amount: 5000, sourceId: 'd1'));
      await h.deleteDebtTransaction('d1');
      expect(await h.getAllDebtTransactions(), isEmpty);
      expect(await h.getAllTransactions(), isEmpty);
    });

    test('database layer blocks direct edits and deletes of debt-linked ledger rows', () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(
        dtx('d1', 'p1', DebtType.gave, 500),
        mirror: tx('linked-protected', amount: 500, sourceId: 'd1'),
      );

      await expectLater(
        h.updateTransaction(tx('linked-protected', amount: 900)),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        h.deleteTransaction('linked-protected'),
        throwsA(isA<StateError>()),
      );

      final linked = (await h.getAllTransactions()).single;
      expect(linked.amount, 500);
      expect(linked.sourceId, 'd1');
      expect((await h.getAllDebtTransactions()).single.id, 'd1');
    });

    test('debt + mirror insert is atomic', () async {
      final h = await openTestDb();
      await h.insertPerson(person('p1'));
      await h.insertTransaction(tx('dup'));
      // mirror id collides with an existing ledger row -> whole insert fails
      await expectLater(
          h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 5),
              mirror: tx('dup', sourceId: 'd1')),
          throwsA(anything));
      expect(await h.getAllDebtTransactions(), isEmpty);
    });
  });

  group('schema migration v2 -> v3', () {
    test('existing ledger and debt amounts migrate to exact integer poisha', () async {
      final dir = Directory.systemTemp.createTempSync('ff_v2_mig');
      final path = p.join(dir.path, 'v2.db');
      final old = await databaseFactory.openDatabase(path,
          options: OpenDatabaseOptions(
              version: 2,
              onCreate: (db, v) async {
                await db.execute('''
                  CREATE TABLE transactions (
                    id TEXT PRIMARY KEY, type TEXT NOT NULL,
                    category TEXT NOT NULL, amount REAL NOT NULL,
                    note TEXT, date TEXT NOT NULL, icon TEXT NOT NULL,
                    sourceId TEXT
                  )
                ''');
                await db.execute('''
                  CREATE TABLE categories (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL,
                    icon TEXT NOT NULL, type TEXT NOT NULL,
                    position INTEGER NOT NULL DEFAULT 0
                  )
                ''');
                await db.execute('''
                  CREATE TABLE debt_persons (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL,
                    phone TEXT NOT NULL DEFAULT '', imagePath TEXT
                  )
                ''');
                await db.execute('''
                  CREATE TABLE debt_transactions (
                    id TEXT PRIMARY KEY, personId TEXT NOT NULL,
                    amount REAL NOT NULL, type TEXT NOT NULL,
                    date TEXT NOT NULL, note TEXT NOT NULL DEFAULT '',
                    FOREIGN KEY (personId) REFERENCES debt_persons(id) ON DELETE CASCADE
                  )
                ''');
                await db.execute('''
                  CREATE TABLE app_meta (
                    key TEXT PRIMARY KEY, value TEXT NOT NULL
                  )
                ''');
                await db.execute('CREATE INDEX idx_tx_date ON transactions(date)');
                await db.execute('CREATE INDEX idx_tx_source ON transactions(sourceId)');
                await db.execute('CREATE INDEX idx_debt_tx_person ON debt_transactions(personId)');
              }));
      await old.insert('transactions', {
        'id': 'legacy-ledger', 'type': 'expense', 'category': 'খাবার',
        'amount': 123.45, 'note': 'v2 ledger', 'date': '2026-10-03T12:30:00.000',
        'icon': '🍜', 'sourceId': null,
      });
      await old.insert('debt_persons', {
        'id': 'person-v2', 'name': 'Rahim', 'phone': '017', 'imagePath': null,
      });
      await old.insert('debt_transactions', {
        'id': 'legacy-debt', 'personId': 'person-v2', 'amount': 987.65,
        'type': 'gave', 'date': '2026-10-04T08:15:00.000', 'note': 'v2 debt',
      });
      await old.close();

      final db = await DatabaseHelper.openAtPath(path);
      DatabaseHelper.useDatabaseForTesting(db);

      final ledger = (await db.query('transactions')).single;
      expect(ledger['amount'], 123.45);
      expect(ledger['amountPaise'], 12345);
      expect(ledger['sourceId'], isNull);
      expect(ledger['note'], 'v2 ledger');
      expect(ledger['date'], '2026-10-03T12:30:00.000');

      final debt = (await db.query('debt_transactions')).single;
      expect(debt['amount'], 987.65);
      expect(debt['amountPaise'], 98765);
      expect(debt['personId'], 'person-v2');
      expect(debt['note'], 'v2 debt');

      expect((await db.rawQuery('PRAGMA user_version')).single.values.single, 3);
      expect((await db.rawQuery('PRAGMA foreign_keys')).single.values.single, 1);
      await db.close();
      dir.deleteSync(recursive: true);
    });
  });

  group('schema migration v1 -> v3', () {
    test('existing transactions survive and new structures exist', () async {
      final dir = Directory.systemTemp.createTempSync('ff_mig');
      final path = p.join(dir.path, 'old.db');
      final old = await databaseFactory.openDatabase(path,
          options: OpenDatabaseOptions(
              version: 1,
              onCreate: (db, v) => db.execute('''
                CREATE TABLE transactions (
                  id TEXT PRIMARY KEY, type TEXT NOT NULL, category TEXT NOT NULL,
                  amount REAL NOT NULL, note TEXT, date TEXT NOT NULL, icon TEXT NOT NULL)
              ''')));
      await old.insert('transactions', {
        'id': 't1', 'type': 'expense', 'category': 'খাবার', 'amount': 123.45,
        'note': 'lunch', 'date': '2026-09-30T20:15:00.000', 'icon': '🍜'
      });
      await old.insert('transactions', {
        'id': 't2', 'type': 'income', 'category': 'বেতন', 'amount': 50000.0,
        'note': null, 'date': '2026-09-01T09:00:00.000', 'icon': '💼'
      });
      await old.close();

      final db = await DatabaseHelper.openAtPath(path);
      DatabaseHelper.useDatabaseForTesting(db);
      final rows = await db.query('transactions', orderBy: 'id');
      expect(rows.length, 2);
      expect(rows[0]['amount'], 123.45);
      expect(rows[0]['date'], '2026-09-30T20:15:00.000');
      expect(rows[0]['sourceId'], isNull);
      expect(rows[0]['amountPaise'], 12345);
      expect(rows[1]['amountPaise'], 5000000);
      expect(rows[1]['note'], isNull);
      for (final t in ['categories', 'debt_persons', 'debt_transactions', 'app_meta']) {
        final r = await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type='table' AND name=?", [t]);
        expect(r, isNotEmpty, reason: t);
      }
      expect((await db.rawQuery('PRAGMA foreign_keys')).first.values.first, 1);
      dir.deleteSync(recursive: true);
    });
  });

  group('MigrationService (SharedPreferences -> SQLite)', () {
    Map<String, Object> oldPrefs({bool orphan = false}) => {
          'debt_persons': jsonEncode([
            {'id': 'p1', 'name': 'Rahim', 'phone': '017', 'imagePath': null},
          ]),
          'debt_transactions': jsonEncode([
            {'id': 'd1', 'personId': 'p1', 'amount': 5000, 'type': 'gave',
             'date': '2026-09-01T10:00:00.000', 'note': 'loan'},
            {'id': 'd2', 'personId': 'p1', 'amount': 1000.5, 'type': 'received',
             'date': '2026-09-10T10:00:00.000', 'note': 'part'},
            if (orphan)
              {'id': 'd3', 'personId': 'deleted', 'amount': 9, 'type': 'gave',
               'date': '2026-09-11T10:00:00.000', 'note': 'orphan'},
          ]),
          'app_categories': jsonEncode([
            {'id': 'c1', 'name': 'Custom', 'icon': '⭐', 'type': 'expense'},
          ]),
        };

    test('copies data, verifies, marks done, keeps old prefs, is idempotent', () async {
      SharedPreferences.setMockInitialValues(oldPrefs());
      final h = await openTestDb();
      final r = await MigrationService(h).runIfNeeded();
      expect(r.success, true);
      expect(r.persons, 1);
      expect(r.debtTransactions, 2);
      expect((await h.getAllPersons()).single.name, 'Rahim');
      final debts = await h.getAllDebtTransactions();
      expect(debts.map((d) => d.amount), [5000, 1000.5]);
      expect((await h.getCategoryRows()).single['name'], 'Custom');
      expect(await h.getMeta(MigrationService.metaDone), 'done');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('debt_persons'), isNotNull); // old data kept

      // second run changes nothing
      final r2 = await MigrationService(h).runIfNeeded();
      expect(r2.success, true);
      expect((await h.getAllDebtTransactions()).length, 2);
    });

    test('orphan debt transactions are not silently lost', () async {
      SharedPreferences.setMockInitialValues(oldPrefs(orphan: true));
      final h = await openTestDb();
      final r = await MigrationService(h).runIfNeeded();
      expect(r.success, true);
      expect(r.orphansSkipped, 1);
      expect(await h.getMeta('orphan_debt_tx_skipped'), '1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('debt_transactions'), contains('orphan'));
    });

    test('fresh install seeds default categories', () async {
      SharedPreferences.setMockInitialValues({});
      final h = await openTestDb();
      final r = await MigrationService(h).runIfNeeded();
      expect(r.success, true);
      expect((await h.getCategoryRows()).length, 14);
    });

    test('corrupt old data fails safely: nothing marked done, nothing written', () async {
      SharedPreferences.setMockInitialValues({'debt_persons': '{not json'});
      final h = await openTestDb();
      final r = await MigrationService(h).runIfNeeded();
      expect(r.success, false);
      expect(r.userMessage, isNotNull);
      expect(await h.getMeta(MigrationService.metaDone), isNull);
      expect(await h.getAllPersons(), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('debt_persons'), '{not json'); // untouched
    });
  });
}
