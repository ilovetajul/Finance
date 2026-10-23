import 'package:flutter_test/flutter_test.dart';
import 'package:financeflow/data/local/database_helper.dart';
import 'package:financeflow/domain/models/debt_model.dart';
import 'package:financeflow/domain/models/transaction.dart';
import 'test_helpers.dart';

// Phase 1 of the category-integrity work: DatabaseHelper.previewCategoryChange,
// renameCategorySafely and deleteCategorySafely. These methods must never
// change a `transactions` row, and every refusal must leave all rows untouched.

const income = TransactionType.income;
const expense = TransactionType.expense;
const reserved = 'দেনা-পাওনা';

/// Local transaction builder (test_helpers' `tx` hard-codes the category).
Transaction mk(String id, TransactionType type, String category,
        {String? sourceId}) =>
    Transaction(
      id: id,
      type: type,
      category: category,
      amount: 10,
      note: 'note $id',
      date: DateTime.parse('2026-09-30T10:00:00.000'),
      icon: '🍜',
      sourceId: sourceId,
    );

Future<void> addCat(DatabaseHelper h, String id, String name, String type,
        {String icon = '📁'}) =>
    h.insertCategoryRow({'id': id, 'name': name, 'icon': icon, 'type': type});

/// Every row of [table], ordered by a stable key, for before/after comparison.
Future<List<Map<String, Object?>>> dump(DatabaseHelper h, String table) async {
  final db = await h.database;
  return db.query(table, orderBy: 'id ASC');
}

const _tables = [
  'categories',
  'transactions',
  'debt_persons',
  'debt_transactions',
];

Future<Map<String, List<Map<String, Object?>>>> dumpAll(
    DatabaseHelper h) async {
  return {for (final t in _tables) t: await dump(h, t)};
}

Set<CategoryBlockReason> reasonsOf(CategoryChangeResult r) => r.reasons.toSet();

Future<CategoryChangeResult> rename(
  DatabaseHelper h, {
  String id = 'c1',
  String name = 'Old',
  String type = 'expense',
  required String to,
  String? snapshot,
}) =>
    h.renameCategorySafely(
        categoryId: id,
        expectedName: name,
        expectedType: type,
        newName: to,
        expectedSnapshot: snapshot);

Future<CategoryChangeResult> delete(
  DatabaseHelper h, {
  String id = 'c1',
  String name = 'Old',
  String type = 'expense',
  String? snapshot,
}) =>
    h.deleteCategorySafely(
        categoryId: id,
        expectedName: name,
        expectedType: type,
        expectedSnapshot: snapshot);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initFfi);
  tearDown(() async => DatabaseHelper.resetForTesting());

  test('normalizeCategoryName trims and ignores case', () {
    expect(DatabaseHelper.normalizeCategoryName('  AbC \n'), 'abc');
    expect(DatabaseHelper.normalizeCategoryName(' খাবার '), 'খাবার');
  });

  group('rename', () {
    test('1. an empty category is renamed (name only; icon/position kept)',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense', icon: '🍕');
      final before = (await dump(h, 'categories')).single;

      final r = await rename(h, to: '  New  ');

      expect(r.ok, true);
      final after = (await dump(h, 'categories')).single;
      expect(after['name'], 'New'); // trimmed
      expect(after['icon'], before['icon']);
      expect(after['position'], before['position']);
      expect(after['type'], before['type']);
    });

    test('1b. a case-only rename of an empty category is allowed', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'food', 'expense');
      final r = await rename(h, name: 'food', to: 'Food');
      expect(r.ok, true);
      expect((await dump(h, 'categories')).single['name'], 'Food');
    });

    test('1c. renaming to the identical name is refused (nothing to do)',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final r = await rename(h, to: ' Old ');
      expect(reasonsOf(r), {CategoryBlockReason.nameUnchanged});
    });

    test('2. blocked when the old name has transactions', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));
      final before = await dumpAll(h);

      final r = await rename(h, to: 'New');

      expect(r.ok, false);
      expect(reasonsOf(r), contains(CategoryBlockReason.oldNameHasTransactions));
      expect(await dumpAll(h), before);
    });

    test('2b. old-name transactions block whatever their sourceId is',
        () async {
      for (final sourceId in [null, 'd1']) {
        final h = await openTestDb();
        await addCat(h, 'c1', 'Old', 'expense');
        await h.insertTransaction(mk('t1', expense, 'Old', sourceId: sourceId));
        final before = await dumpAll(h);

        final r = await rename(h, to: 'New');

        expect(reasonsOf(r),
            contains(CategoryBlockReason.oldNameHasTransactions),
            reason: 'sourceId=$sourceId');
        expect(await dumpAll(h), before);
        await DatabaseHelper.resetForTesting();
      }
    });

    test('2c. a legacy-style "দেনা-পাওনা" row with NULL sourceId is never rewritten',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('legacy', expense, reserved)); // sourceId NULL
      await h.insertTransaction(mk('t1', expense, 'Old'));
      final txBefore = await dump(h, 'transactions');

      await rename(h, to: 'New'); // refused (old name used)

      expect(await dump(h, 'transactions'), txBefore);
    });

    test('3. blocked when the target name has transactions', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('orphan', expense, 'New')); // no category row
      final before = await dumpAll(h);

      final r = await rename(h, to: 'new'); // case-insensitive match

      expect(reasonsOf(r),
          contains(CategoryBlockReason.targetNameHasTransactions));
      expect(await dumpAll(h), before);
    });

    test('4. blocked for a duplicate normalized name of the same type',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'New', 'expense');
      final before = await dumpAll(h);

      final r = await rename(h, to: '  NEW ');

      expect(reasonsOf(r), contains(CategoryBlockReason.duplicateCategoryName));
      expect(await dumpAll(h), before);
    });

    test('5. blank names are rejected', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final before = await dumpAll(h);
      for (final blank in ['', ' ', ' \t\n ']) {
        final r = await rename(h, to: blank);
        expect(reasonsOf(r), contains(CategoryBlockReason.blankName),
            reason: 'name=${blank.codeUnits}');
      }
      expect(await dumpAll(h), before);
    });

    test('6. the reserved name দেনা-পাওনা is rejected', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final before = await dumpAll(h);

      final r = await rename(h, to: reserved);

      expect(reasonsOf(r), contains(CategoryBlockReason.reservedName));
      expect(await dumpAll(h), before);
    });

    test('7. reserved name matching ignores surrounding whitespace', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'Inc', 'income');
      final before = await dumpAll(h);

      for (final variant in [' $reserved', '$reserved ', '\t$reserved\n']) {
        final r = await rename(h, to: variant);
        expect(reasonsOf(r), contains(CategoryBlockReason.reservedName),
            reason: 'variant=${variant.codeUnits}');
        final r2 = await rename(h, id: 'c2', name: 'Inc', type: 'income', to: variant);
        expect(reasonsOf(r2), contains(CategoryBlockReason.reservedName));
      }
      expect(await dumpAll(h), before);
      // Bengali has no letter case; the case-insensitive path is the shared
      // normalizer, covered by the normalizeCategoryName test above.
    });

    test('8. Income and Expense are isolated', () async {
      final h = await openTestDb();
      // Income "Old" has income transactions; Expense "Old" has none.
      await addCat(h, 'ci', 'Old', 'income');
      await addCat(h, 'ce', 'Old', 'expense');
      await h.insertTransaction(mk('ti', income, 'Old'));
      final incomeTx = await dump(h, 'transactions');

      // The expense category is renameable: the income transaction is not its.
      final r = await rename(h, id: 'ce', to: 'ExpenseNew');
      expect(r.ok, true);
      expect(await dump(h, 'transactions'), incomeTx);

      // The income category is still blocked by its own transaction.
      final r2 = await rename(h, id: 'ci', type: 'income', to: 'IncomeNew');
      expect(reasonsOf(r2), contains(CategoryBlockReason.oldNameHasTransactions));
    });

    test('8b. a same-named category/transaction of the other type never conflicts',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'ci', 'Shared', 'income'); // other type, same target name
      await h.insertTransaction(mk('ti', income, 'Shared')); // other type
      final r = await rename(h, to: 'Shared');
      expect(r.ok, true);
      final cats = await dump(h, 'categories');
      expect(cats.firstWhere((c) => c['id'] == 'c1')['name'], 'Shared');
      expect(cats.firstWhere((c) => c['id'] == 'ci')['name'], 'Shared');
    });

    test('9. a stale id / name / type aborts the operation', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final before = await dumpAll(h);

      final wrongName = await rename(h, name: 'Older', to: 'New');
      expect(reasonsOf(wrongName), contains(CategoryBlockReason.staleCategory));

      final wrongType = await rename(h, type: 'income', to: 'New');
      expect(reasonsOf(wrongType), contains(CategoryBlockReason.staleCategory));

      final missing = await rename(h, id: 'nope', to: 'New');
      expect(reasonsOf(missing), contains(CategoryBlockReason.categoryNotFound));

      expect(await dumpAll(h), before);
    });

    test('10. a stale preview is rejected when ids change but counts stay equal',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));

      final p1 = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      expect(p1.oldNameTransactionIds, ['t1']);

      // Replace t1 by t2: the count is still 1, the id is different.
      await h.deleteTransaction('t1');
      await h.insertTransaction(mk('t2', expense, 'Old'));
      final p2 = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      expect(p2.oldNameTransactionIds.length, p1.oldNameTransactionIds.length);
      expect(p2.snapshot, isNot(p1.snapshot));

      final before = await dumpAll(h);
      final r = await rename(h, to: 'New', snapshot: p1.snapshot);
      expect(reasonsOf(r), contains(CategoryBlockReason.staleSnapshot));
      expect(await dumpAll(h), before);
    });

    test('10b. an unchanged state gives an identical snapshot', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      Future<CategoryChangePreview> p() => h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      expect((await p()).snapshot, (await p()).snapshot);
    });

    test('10c. state that changes after a SAFE preview is refused', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final p = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      expect(p.isSafe, true);

      await addCat(h, 'c2', 'New', 'expense'); // appears after the preview
      final before = await dumpAll(h);
      final r = await rename(h, to: 'New', snapshot: p.snapshot);

      expect(reasonsOf(r), contains(CategoryBlockReason.staleSnapshot));
      expect(reasonsOf(r), contains(CategoryBlockReason.duplicateCategoryName));
      expect(await dumpAll(h), before);
    });

    test('10d. a matching snapshot lets a safe rename through', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final p = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      final r = await rename(h, to: 'New', snapshot: p.snapshot);
      expect(r.ok, true);
    });

    test('11. a database failure rolls back; nothing is partially changed',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('other', expense, 'Elsewhere'));
      final db = await h.database;
      await db.execute('''
        CREATE TRIGGER fail_category_update BEFORE UPDATE ON categories
        BEGIN SELECT RAISE(ABORT, 'forced failure'); END
      ''');
      final before = await dumpAll(h);

      await expectLater(rename(h, to: 'New'), throwsA(anything));

      expect(await dumpAll(h), before);
    });

    test('11b. refused renames never modify any row', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'Taken', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 50),
          mirror: mk('m1', expense, reserved, sourceId: 'd1'));
      final before = await dumpAll(h);

      await rename(h, to: 'Taken');
      await rename(h, to: '');
      await rename(h, to: reserved);
      await rename(h, to: 'Fresh'); // old name has a transaction

      expect(await dumpAll(h), before);
    });
  });

  group('delete', () {
    test('12. an empty category can be deleted', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'Keep', 'expense');

      final r = await delete(h);

      expect(r.ok, true);
      final cats = await dump(h, 'categories');
      expect(cats.map((c) => c['id']), ['c2']);
    });

    test('13. a category with matching transactions cannot be deleted',
        () async {
      for (final sourceId in [null, 'd1']) {
        final h = await openTestDb();
        await addCat(h, 'c1', 'Old', 'expense');
        await h.insertTransaction(mk('t1', expense, ' old ', sourceId: sourceId));
        final before = await dumpAll(h);

        final r = await delete(h);

        expect(reasonsOf(r), contains(CategoryBlockReason.oldNameHasTransactions),
            reason: 'sourceId=$sourceId');
        expect(await dumpAll(h), before);
        await DatabaseHelper.resetForTesting();
      }
    });

    test('13b. delete respects the type: other-type transactions do not block',
        () async {
      final h = await openTestDb();
      await addCat(h, 'ce', 'Old', 'expense');
      await h.insertTransaction(mk('ti', income, 'Old'));
      final txBefore = await dump(h, 'transactions');

      final r = await delete(h, id: 'ce');

      expect(r.ok, true);
      expect(await dump(h, 'transactions'), txBefore);
    });

    test('13c. duplicate categories: deletable only without transactions',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'Old', 'expense'); // old duplicate

      // No transactions: one duplicate can go, the other stays.
      expect((await delete(h, id: 'c2')).ok, true);
      expect((await dump(h, 'categories')).map((c) => c['id']), ['c1']);

      // With a transaction under the shared name, neither copy may be deleted.
      await addCat(h, 'c3', 'Old', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));
      final before = await dumpAll(h);
      expect(reasonsOf(await delete(h, id: 'c1')),
          contains(CategoryBlockReason.oldNameHasTransactions));
      expect(reasonsOf(await delete(h, id: 'c3')),
          contains(CategoryBlockReason.oldNameHasTransactions));
      expect(await dumpAll(h), before);
    });

    test('14. stale or conflicting state cannot be deleted', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final before = await dumpAll(h);

      expect(reasonsOf(await delete(h, name: 'Older')),
          contains(CategoryBlockReason.staleCategory));
      expect(reasonsOf(await delete(h, type: 'income')),
          contains(CategoryBlockReason.staleCategory));
      expect(reasonsOf(await delete(h, id: 'nope')),
          contains(CategoryBlockReason.categoryNotFound));
      expect(await dumpAll(h), before);
    });

    test('14b. a transaction added after a SAFE preview blocks the delete',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final p = await h.previewCategoryChange(
          categoryId: 'c1', expectedName: 'Old', expectedType: 'expense');
      expect(p.isSafe, true);

      await h.insertTransaction(mk('t1', expense, 'Old'));
      final before = await dumpAll(h);
      final r = await delete(h, snapshot: p.snapshot);

      expect(reasonsOf(r), contains(CategoryBlockReason.staleSnapshot));
      expect(reasonsOf(r), contains(CategoryBlockReason.oldNameHasTransactions));
      expect(await dumpAll(h), before);
    });

    test('15. deleting a category changes no transaction or debt row', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Other'));
      await h.insertTransaction(mk('t2', income, 'Old')); // other type
      await h.insertTransaction(mk('legacy', expense, reserved)); // NULL sourceId
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 50),
          mirror: mk('m1', expense, reserved, sourceId: 'd1'));
      final txBefore = await dump(h, 'transactions');
      final debtBefore = [
        await dump(h, 'debt_persons'),
        await dump(h, 'debt_transactions'),
      ];

      final r = await delete(h);

      expect(r.ok, true);
      expect(await dump(h, 'transactions'), txBefore);
      expect([
        await dump(h, 'debt_persons'),
        await dump(h, 'debt_transactions'),
      ], debtBefore);
    });

    test('16. a database failure during delete rolls back cleanly', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('other', expense, 'Elsewhere'));
      final db = await h.database;
      await db.execute('''
        CREATE TRIGGER fail_category_delete BEFORE DELETE ON categories
        BEGIN SELECT RAISE(ABORT, 'forced failure'); END
      ''');
      final before = await dumpAll(h);

      await expectLater(delete(h), throwsA(anything));

      expect(await dumpAll(h), before);
    });
  });

  group('preview', () {
    test('17. previews are read-only', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', 'Taken', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));
      await h.insertTransaction(mk('t2', expense, 'Fresh'));
      await h.insertPerson(person('p1'));
      await h.insertDebtTransaction(dtx('d1', 'p1', DebtType.gave, 50),
          mirror: mk('m1', expense, reserved, sourceId: 'd1'));
      final before = await dumpAll(h);
      Future<List<Map<String, Object?>>> meta() async =>
          (await h.database).query('app_meta', orderBy: 'key ASC');
      final metaBefore = await meta();

      for (final to in ['Fresh', 'Taken', '', reserved, 'Unused']) {
        await h.previewCategoryChange(
            categoryId: 'c1',
            expectedName: 'Old',
            expectedType: 'expense',
            newName: to);
      }
      await h.previewCategoryChange(
          categoryId: 'c1', expectedName: 'Old', expectedType: 'expense');
      await h.previewCategoryChange(
          categoryId: 'nope', expectedName: 'x', expectedType: 'expense');

      expect(await dumpAll(h), before);
      expect(await meta(), metaBefore);
    });

    test('18. the preview reports old-name and target-name conflicts', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await addCat(h, 'c2', ' new', 'expense'); // duplicate of the target name
      await addCat(h, 'c3', 'New', 'income'); // other type: not a duplicate
      await h.insertTransaction(mk('b', expense, 'Old'));
      await h.insertTransaction(mk('a', expense, 'old', sourceId: 'd1'));
      await h.insertTransaction(mk('z', income, 'Old')); // other type
      await h.insertTransaction(mk('n1', expense, 'NEW'));
      await h.insertTransaction(mk('n2', expense, 'New', sourceId: 'd2'));
      await h.insertTransaction(mk('n3', income, 'New')); // other type

      final p = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: ' New ');

      expect(p.categoryId, 'c1');
      expect(p.categoryName, 'Old');
      expect(p.categoryType, 'expense');
      expect(p.oldNameTransactionIds, ['a', 'b']);
      expect(p.oldNameDebtLinkedCount, 1);
      expect(p.targetNameTransactionIds, ['n1', 'n2']);
      expect(p.targetNameDebtLinkedCount, 1);
      expect(p.duplicateCategoryIds, ['c2']);
      expect(p.isSafe, false);
      expect(p.reasons.toSet(), {
        CategoryBlockReason.oldNameHasTransactions,
        CategoryBlockReason.targetNameHasTransactions,
        CategoryBlockReason.duplicateCategoryName,
      });
    });

    test('18b. a clean state is reported safe, for rename and for delete',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final renamePreview = await h.previewCategoryChange(
          categoryId: 'c1',
          expectedName: 'Old',
          expectedType: 'expense',
          newName: 'New');
      final deletePreview = await h.previewCategoryChange(
          categoryId: 'c1', expectedName: 'Old', expectedType: 'expense');
      expect(renamePreview.isSafe, true);
      expect(deletePreview.isSafe, true);
      // A delete snapshot must not be accepted for a rename, or vice versa.
      expect(renamePreview.snapshot, isNot(deletePreview.snapshot));
    });

    test('19. delete previews report transactions under the old name',
        () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      await h.insertTransaction(mk('t1', expense, 'Old'));
      final p = await h.previewCategoryChange(
          categoryId: 'c1', expectedName: 'Old', expectedType: 'expense');
      expect(p.oldNameTransactionIds, ['t1']);
      expect(p.reasons, [CategoryBlockReason.oldNameHasTransactions]);
    });

    test('19b. a missing or stale category is reported, not thrown', () async {
      final h = await openTestDb();
      await addCat(h, 'c1', 'Old', 'expense');
      final missing = await h.previewCategoryChange(
          categoryId: 'nope', expectedName: 'Old', expectedType: 'expense');
      expect(missing.categoryName, isNull);
      expect(missing.reasons, [CategoryBlockReason.categoryNotFound]);
      final stale = await h.previewCategoryChange(
          categoryId: 'c1', expectedName: 'Older', expectedType: 'expense');
      expect(stale.reasons, contains(CategoryBlockReason.staleCategory));
    });
  });
}
