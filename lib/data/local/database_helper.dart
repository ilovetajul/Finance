// lib/data/local/database_helper.dart
//
// SQLite access for FinanceFlow.
//
// ── Schema history ──────────────────────────────────────────────────────────
// v1 (original): table `transactions` only. Debt data, categories, profile and
//                the PIN lived in SharedPreferences.
// v2 (this update), applied incrementally by [_migrateTo2]:
//   • transactions.sourceId  (nullable TEXT)  – links a ledger entry to the
//     debt transaction that created it. Existing rows get NULL.
//   • new table categories        (moved from SharedPreferences)
//   • new table debt_persons      (moved from SharedPreferences)
//   • new table debt_transactions (moved; FK personId → debt_persons ON DELETE CASCADE)
//   • new table app_meta          (key/value flags, e.g. migration status)
//   • indexes on transactions(date), debt_transactions(personId)
//   Nothing is dropped or rewritten in v2: existing `transactions` rows are
//   untouched. The data copy from SharedPreferences is done by
//   [MigrationService] (verified, retryable) and NOT inside onUpgrade, so the
//   old data is never deleted by a schema upgrade.
//
// ── Date/time strategy ──────────────────────────────────────────────────────
// All DateTime values are stored as LOCAL wall-clock ISO-8601 strings with no
// zone suffix (e.g. 2026-09-30T20:15:00.000), exactly what the original app
// wrote. Backups copy these strings verbatim, so a restore can never shift a
// date (2026-09-30 stays 2026-09-30). Only the backup `createdAt` metadata is
// UTC (with a 'Z'), because it is a point in time, not a user-entered date.
//
// ── Foreign keys ────────────────────────────────────────────────────────────
// PRAGMA foreign_keys = ON is set in onConfigure on every connection.

import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../../domain/models/transaction.dart' as model;
import '../../domain/models/debt_model.dart';
import '../../core/money.dart';

/// What the user is about to lose when deleting a debt person.
class PersonDeletionSummary {
  final int debtTransactionCount;
  final double balance; // >0: they owe me, <0: I owe them
  final int linkedLedgerCount; // main-ledger entries created from this person's debts
  const PersonDeletionSummary({
    required this.debtTransactionCount,
    required this.balance,
    required this.linkedLedgerCount,
  });
}

/// Category name reserved for the debt ledger. It mirrors `kDebtLedgerCategory`
/// in debt_provider.dart (duplicated so the data layer does not import
/// presentation code). A category may not be renamed to this name.
const String kReservedCategoryName = 'দেনা-পাওনা';

/// Why a category rename/delete was refused. A refusal never changes any row.
enum CategoryBlockReason {
  /// No category row with the given id.
  categoryNotFound,

  /// The stored row's name or type differs from what the caller expected.
  staleCategory,

  /// The new name is empty after trimming.
  blankName,

  /// The trimmed new name is identical to the current name (nothing to do).
  nameUnchanged,

  /// The new name is [kReservedCategoryName] (trimmed, case-insensitive).
  reservedName,

  /// At least one transaction of the same type uses the old name.
  oldNameHasTransactions,

  /// At least one transaction of the same type already uses the new name.
  targetNameHasTransactions,

  /// Another category of the same type already has the new name.
  duplicateCategoryName,

  /// The state changed after the preview that produced `expectedSnapshot`.
  staleSnapshot,
}

/// Read-only description of whether a category rename/delete is currently
/// safe. Produced by [DatabaseHelper.previewCategoryChange]; it never writes.
class CategoryChangePreview {
  final String categoryId;

  /// Stored name/type of the category, or null when it was not found.
  final String? categoryName;
  final String? categoryType;

  /// Ids of same-type transactions that use the old / target name.
  final List<String> oldNameTransactionIds;
  final List<String> targetNameTransactionIds;

  /// How many of those transactions have a non-null sourceId. A NULL sourceId
  /// does NOT prove a transaction is ordinary (legacy ledger entries have none).
  final int oldNameDebtLinkedCount;
  final int targetNameDebtLinkedCount;

  /// Ids of OTHER same-type categories that already have the target name.
  final List<String> duplicateCategoryIds;

  /// Every rule that currently blocks the operation (empty = safe right now).
  final List<CategoryBlockReason> reasons;

  /// Opaque fingerprint of the relevant state. Pass it back as
  /// `expectedSnapshot` so the write is refused if that state changed.
  final String snapshot;

  const CategoryChangePreview({
    required this.categoryId,
    required this.categoryName,
    required this.categoryType,
    required this.oldNameTransactionIds,
    required this.targetNameTransactionIds,
    required this.oldNameDebtLinkedCount,
    required this.targetNameDebtLinkedCount,
    required this.duplicateCategoryIds,
    required this.reasons,
    required this.snapshot,
  });

  bool get isSafe => reasons.isEmpty;
}

/// Outcome of [DatabaseHelper.renameCategorySafely] /
/// [DatabaseHelper.deleteCategorySafely]. Unexpected database errors are NOT
/// reported here: they are thrown (and the transaction is rolled back).
class CategoryChangeResult {
  /// Empty when the change was applied; otherwise why it was refused.
  final List<CategoryBlockReason> reasons;
  const CategoryChangeResult(this.reasons);
  bool get ok => reasons.isEmpty;
}

/// Everything the category safety rules look at, read through one executor.
class _CategoryState {
  final Map<String, Object?>? row;
  final List<String> oldTxIds;
  final int oldLinked;
  final List<String> targetTxIds;
  final int targetLinked;
  final List<String> targetCategoryIds;
  final String snapshot;
  const _CategoryState({
    required this.row,
    required this.oldTxIds,
    required this.oldLinked,
    required this.targetTxIds,
    required this.targetLinked,
    required this.targetCategoryIds,
    required this.snapshot,
  });
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();
  static Database? _db;
  static const int schemaVersion = 4;
  static const String fileName = 'financeflow.db';

  DatabaseHelper._internal();

  Future<Database> get database async {
    _db ??= await _initDatabase();
    return _db!;
  }

  /// Tests only: use an already opened database as the singleton.
  static void useDatabaseForTesting(Database db) => _db = db;

  /// Tests only: close and forget the singleton.
  static Future<void> resetForTesting() async {
    await _db?.close();
    _db = null;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), fileName);
    return openAtPath(path);
  }

  /// Opens (and creates/upgrades) the database at [path].
  static Future<Database> openAtPath(String path) {
    return openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  // ── create / upgrade ──────────────────────────────────────────────────────
  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        note TEXT,
        date TEXT NOT NULL,
        icon TEXT NOT NULL,
        sourceId TEXT
      )
    ''');
    await _createV2Tables(db);
    await _migrateTo3(db);
    await _migrateTo4(db);
    // Fresh install: nothing to migrate from SharedPreferences for debt, but
    // MigrationService still decides that (it checks for old data first).
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Incremental: run every step between the old and the new version.
    for (var v = oldVersion + 1; v <= newVersion; v++) {
      switch (v) {
        case 2:
          await _migrateTo2(db);
          break;
        case 3:
          await _migrateTo3(db);
          break;
        case 4:
          await _migrateTo4(db);
          break;
        default:
          throw StateError('Missing migration to version $v');
      }
    }
  }

  /// v1 → v2. Additive only; never drops or rewrites existing data.
  static Future<void> _migrateTo2(Database db) async {
    await db.execute('ALTER TABLE transactions ADD COLUMN sourceId TEXT');
    await _createV2Tables(db);
  }

  /// v2 → v3. Store monetary values as integer poisha while retaining the
  /// decimal column for compatibility with older backup files and readers.
  static Future<void> _migrateTo3(Database db) async {
    await db.execute('ALTER TABLE transactions ADD COLUMN amountPaise INTEGER');
    await db.execute('''
      UPDATE transactions
      SET amountPaise = CAST(ROUND(amount * 100) AS INTEGER)
      WHERE amountPaise IS NULL
    ''');
    await db.execute('ALTER TABLE debt_transactions ADD COLUMN amountPaise INTEGER');
    await db.execute('''
      UPDATE debt_transactions
      SET amountPaise = CAST(ROUND(amount * 100) AS INTEGER)
      WHERE amountPaise IS NULL
    ''');
  }

  /// v3 → v4. Archive is a reversible, non-destructive state; no ledger rows
  /// or debt transactions are removed.
  static Future<void> _migrateTo4(Database db) async {
    await db.execute('ALTER TABLE debt_persons ADD COLUMN isArchived INTEGER NOT NULL DEFAULT 0');
  }

  static Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        type TEXT NOT NULL,
        position INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debt_persons (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        imagePath TEXT,
        isArchived INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debt_transactions (
        id TEXT PRIMARY KEY,
        personId TEXT NOT NULL,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        date TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (personId) REFERENCES debt_persons(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(date)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_tx_source ON transactions(sourceId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_debt_tx_person ON debt_transactions(personId)');
  }

  // ── meta flags ────────────────────────────────────────────────────────────
  Future<String?> getMeta(String key) async {
    final db = await database;
    final rows = await db.query('app_meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) async {
    final db = await database;
    await db.insert('app_meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static void _validateMoneyAmount(double amount) {
    if (!amount.isFinite || amount < 0 || amount > Money.maxAmount) {
      throw ArgumentError.value(amount, 'amount', 'Outside supported money range');
    }
  }

  // ── transactions (existing API kept) ──────────────────────────────────────
  Future<List<model.Transaction>> getAllTransactions() async {
    final db = await database;
    final maps = await db.query('transactions', orderBy: 'date DESC');
    return maps.map(model.Transaction.fromJson).toList();
  }

  /// Inserts a new ledger row. Duplicate IDs are rejected rather than
  /// replacing an existing row (which could silently overwrite financial data
  /// or a debt-linked ledger entry).
  Future<void> insertTransaction(model.Transaction tx) async {
    _validateMoneyAmount(tx.amount);
    final db = await database;
    await db.insert('transactions', tx.toJson(),
        conflictAlgorithm: ConflictAlgorithm.abort);
  }

  /// Updates only ordinary ledger rows. Debt-linked rows are owned by the
  /// debt transaction and must be changed through the debt workflow.
  Future<void> updateTransaction(model.Transaction tx) async {
    _validateMoneyAmount(tx.amount);
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('transactions',
          columns: ['sourceId'], where: 'id = ?', whereArgs: [tx.id], limit: 1);
      if (rows.isNotEmpty && rows.first['sourceId'] != null) {
        throw StateError('Debt-linked ledger rows must be updated through debt transactions');
      }
      if (rows.isNotEmpty) {
        final row = tx.toJson()..['sourceId'] = null;
        await txn.update('transactions', row,
            where: 'id = ? AND sourceId IS NULL', whereArgs: [tx.id]);
      }
    });
  }

  /// Deletes only ordinary ledger rows. Linked rows are deleted atomically
  /// with their owning debt transaction by [deleteDebtTransaction].
  Future<void> deleteTransaction(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('transactions',
          columns: ['sourceId'], where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isNotEmpty && rows.first['sourceId'] != null) {
        throw StateError('Debt-linked ledger rows must be deleted through debt transactions');
      }
      await txn.delete('transactions',
          where: 'id = ? AND sourceId IS NULL', whereArgs: [id]);
    });
  }

  /// True if the STORED row [id] was generated from a debt transaction. Used as the
  /// authoritative check so a stale in-memory copy can never bypass the protection.
  Future<bool> isDebtLinkedTransaction(String id) async {
    final db = await database;
    final rows = await db.query('transactions',
        columns: ['sourceId'], where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty && rows.first['sourceId'] != null;
  }

  /// Inserts a collection without silently replacing an existing ledger row.
  /// Callers that need replace semantics must use BackupService.restore, which
  /// validates the complete backup and applies it atomically.
  Future<void> insertAll(List<model.Transaction> txs) async {
    final db = await database;
    final batch = db.batch();
    for (final tx in txs) {
      batch.insert('transactions', tx.toJson(),
          conflictAlgorithm: ConflictAlgorithm.abort);
    }
    await batch.commit(noResult: true);
  }

  // ── categories (plain rows; AppCategory lives in presentation code) ───────
  Future<List<Map<String, Object?>>> getCategoryRows() async {
    final db = await database;
    return db.query('categories', orderBy: 'position ASC, rowid ASC');
  }

  Future<void> insertCategoryRow(Map<String, Object?> row) async {
    final db = await database;
    final next = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COALESCE(MAX(position), -1) + 1 FROM categories')) ??
        0;
    await db.insert('categories', {...row, 'position': row['position'] ?? next},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateCategoryRow(String id, String name, String icon) async {
    final db = await database;
    await db.update('categories', {'name': name, 'icon': icon},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteCategoryRow(String id) async {
    final db = await database;
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  // ── safe category rename / delete ─────────────────────────────────────────
  // Transactions point at a category only by NAME (and type); there is no id or
  // foreign key. Renaming or deleting a category row that transactions still
  // use would orphan them, and `sourceId IS NULL` cannot prove a transaction is
  // not an old debt-ledger entry. So these methods never touch `transactions`:
  // they refuse unless NO same-type transaction uses the old (or, for rename,
  // the target) name. Every rule is re-checked inside one database transaction.

  /// Trim + case-insensitive key used to compare category names.
  static String normalizeCategoryName(String name) => name.trim().toLowerCase();

  /// Read-only. Reports whether renaming (when [newName] is given) or deleting
  /// (when it is null) the category [categoryId] is safe right now. Never writes.
  /// The reads are not one atomic snapshot; the write methods re-validate.
  Future<CategoryChangePreview> previewCategoryChange({
    required String categoryId,
    required String expectedName,
    required String expectedType,
    String? newName,
  }) async {
    final db = await database;
    final s = await _readCategoryState(db,
        categoryId: categoryId,
        expectedName: expectedName,
        expectedType: expectedType,
        newName: newName);
    final reasons = _evaluateCategoryChange(s,
        expectedName: expectedName,
        expectedType: expectedType,
        newName: newName);
    return CategoryChangePreview(
      categoryId: categoryId,
      categoryName: s.row?['name'] as String?,
      categoryType: s.row?['type'] as String?,
      oldNameTransactionIds: s.oldTxIds,
      targetNameTransactionIds: s.targetTxIds,
      oldNameDebtLinkedCount: s.oldLinked,
      targetNameDebtLinkedCount: s.targetLinked,
      duplicateCategoryIds: s.targetCategoryIds,
      reasons: reasons,
      snapshot: s.snapshot,
    );
  }

  /// Renames a category ONLY if nothing of the same type uses the old or the
  /// new name. Changes the `categories` row's name and nothing else (icon,
  /// position and every transaction row stay untouched). Validation and the
  /// update run in ONE database transaction; any refusal changes no row and an
  /// unexpected error rolls everything back and is rethrown.
  ///
  /// [expectedSnapshot] (from [previewCategoryChange] with the same [newName])
  /// makes the call refuse if the relevant state changed since the preview.
  Future<CategoryChangeResult> renameCategorySafely({
    required String categoryId,
    required String expectedName,
    required String expectedType,
    required String newName,
    String? expectedSnapshot,
  }) async {
    final db = await database;
    return db.transaction<CategoryChangeResult>((txn) async {
      final s = await _readCategoryState(txn,
          categoryId: categoryId,
          expectedName: expectedName,
          expectedType: expectedType,
          newName: newName);
      final reasons = _evaluateCategoryChange(s,
          expectedName: expectedName,
          expectedType: expectedType,
          newName: newName);
      if (expectedSnapshot != null && expectedSnapshot != s.snapshot) {
        reasons.add(CategoryBlockReason.staleSnapshot);
      }
      if (reasons.isNotEmpty) return CategoryChangeResult(reasons);

      final n = await txn.update('categories', {'name': newName.trim()},
          where: 'id = ? AND name = ? AND type = ?',
          whereArgs: [categoryId, expectedName, expectedType]);
      if (n != 1) {
        throw StateError('category changed during rename'); // forces rollback
      }
      return const CategoryChangeResult([]);
    });
  }

  /// Deletes a category row ONLY if no same-type transaction uses its name
  /// (whatever its sourceId). Never deletes or changes a transaction. Same
  /// transaction/snapshot semantics as [renameCategorySafely].
  Future<CategoryChangeResult> deleteCategorySafely({
    required String categoryId,
    required String expectedName,
    required String expectedType,
    String? expectedSnapshot,
  }) async {
    final db = await database;
    return db.transaction<CategoryChangeResult>((txn) async {
      final s = await _readCategoryState(txn,
          categoryId: categoryId,
          expectedName: expectedName,
          expectedType: expectedType);
      final reasons = _evaluateCategoryChange(s,
          expectedName: expectedName, expectedType: expectedType);
      if (expectedSnapshot != null && expectedSnapshot != s.snapshot) {
        reasons.add(CategoryBlockReason.staleSnapshot);
      }
      if (reasons.isNotEmpty) return CategoryChangeResult(reasons);

      final n = await txn.delete('categories',
          where: 'id = ? AND name = ? AND type = ?',
          whereArgs: [categoryId, expectedName, expectedType]);
      if (n != 1) {
        throw StateError('category changed during delete'); // forces rollback
      }
      return const CategoryChangeResult([]);
    });
  }

  /// Reads (never writes) all state the safety rules depend on. Name matching
  /// is done in Dart (trim + case-insensitive) and always within ONE type, so an
  /// Income row never counts for an Expense category and vice versa.
  static Future<_CategoryState> _readCategoryState(
    DatabaseExecutor ex, {
    required String categoryId,
    required String expectedName,
    required String expectedType,
    String? newName,
  }) async {
    final rows = await ex.query('categories',
        where: 'id = ?', whereArgs: [categoryId], limit: 1);
    final row = rows.isEmpty ? null : rows.first;

    final oldKey = normalizeCategoryName(expectedName);
    final newKey = newName == null ? null : normalizeCategoryName(newName);
    final matchTarget = newKey != null && newKey.isNotEmpty;

    final txRows = await ex.query('transactions',
        columns: ['id', 'category', 'sourceId'],
        where: 'type = ?',
        whereArgs: [expectedType]);
    final oldTx = <String>[];
    final targetTx = <String>[];
    var oldLinked = 0;
    var targetLinked = 0;
    for (final r in txRows) {
      final key = normalizeCategoryName(r['category'] as String);
      final linked = r['sourceId'] != null;
      if (key == oldKey) {
        oldTx.add(r['id'] as String);
        if (linked) oldLinked++;
      }
      if (matchTarget && key == newKey) {
        targetTx.add(r['id'] as String);
        if (linked) targetLinked++;
      }
    }

    final catRows = await ex.query('categories',
        columns: ['id', 'name'], where: 'type = ?', whereArgs: [expectedType]);
    final targetCats = <String>[];
    if (matchTarget) {
      for (final r in catRows) {
        if (r['id'] != categoryId &&
            normalizeCategoryName(r['name'] as String) == newKey) {
          targetCats.add(r['id'] as String);
        }
      }
    }

    oldTx.sort();
    targetTx.sort();
    targetCats.sort();
    // The fingerprint holds the matching ids, not just their counts, so a
    // transaction that is replaced while the count stays equal is detected.
    final snapshot = jsonEncode([
      row == null ? null : [row['id'], row['name'], row['type']],
      expectedName,
      expectedType,
      newKey ?? '',
      oldTx,
      oldLinked,
      targetTx,
      targetLinked,
      targetCats,
    ]);
    return _CategoryState(
      row: row,
      oldTxIds: oldTx,
      oldLinked: oldLinked,
      targetTxIds: targetTx,
      targetLinked: targetLinked,
      targetCategoryIds: targetCats,
      snapshot: snapshot,
    );
  }

  /// Every rule that currently blocks the change (empty list = safe).
  static List<CategoryBlockReason> _evaluateCategoryChange(
    _CategoryState s, {
    required String expectedName,
    required String expectedType,
    String? newName,
  }) {
    final reasons = <CategoryBlockReason>[];
    final row = s.row;
    if (row == null) {
      reasons.add(CategoryBlockReason.categoryNotFound);
    } else if (row['name'] != expectedName || row['type'] != expectedType) {
      reasons.add(CategoryBlockReason.staleCategory);
    }
    if (newName != null) {
      final trimmed = newName.trim();
      if (trimmed.isEmpty) {
        reasons.add(CategoryBlockReason.blankName);
      } else {
        if (trimmed == expectedName) {
          reasons.add(CategoryBlockReason.nameUnchanged);
        }
        if (normalizeCategoryName(trimmed) ==
            normalizeCategoryName(kReservedCategoryName)) {
          reasons.add(CategoryBlockReason.reservedName);
        }
        if (s.targetTxIds.isNotEmpty) {
          reasons.add(CategoryBlockReason.targetNameHasTransactions);
        }
        if (s.targetCategoryIds.isNotEmpty) {
          reasons.add(CategoryBlockReason.duplicateCategoryName);
        }
      }
    }
    if (s.oldTxIds.isNotEmpty) {
      reasons.add(CategoryBlockReason.oldNameHasTransactions);
    }
    return reasons;
  }

  // ── debt ──────────────────────────────────────────────────────────────────
  Future<List<DebtPerson>> getAllPersons() async {
    final db = await database;
    final rows = await db.query('debt_persons',
        where: 'isArchived = 0', orderBy: 'rowid ASC');
    return rows.map(DebtPerson.fromJson).toList();
  }

  Future<List<DebtPerson>> getAllPersonsIncludingArchived() async {
    final db = await database;
    final rows = await db.query('debt_persons', orderBy: 'rowid ASC');
    return rows.map(DebtPerson.fromJson).toList();
  }

  Future<List<DebtTransaction>> getAllDebtTransactions() async {
    final db = await database;
    final rows = await db.query('debt_transactions', orderBy: 'rowid ASC');
    return rows.map(DebtTransaction.fromJson).toList();
  }

  Future<void> insertPerson(DebtPerson p) async {
    final db = await database;
    await db.insert('debt_persons', p.toJson(),
        conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<void> updatePerson(DebtPerson p) async {
    final db = await database;
    final changed = await db.update('debt_persons', p.toJson(),
        where: 'id = ? AND isArchived = 0', whereArgs: [p.id]);
    if (changed != 1) throw StateError('active person not found');
  }

  /// Archives a person without deleting any debt or linked main-ledger rows.
  /// The archived marker is monotonic here; restoring a backup never silently
  /// reactivates a person archived on another device.
  Future<void> archivePerson(String personId) async {
    final db = await database;
    final changed = await db.update('debt_persons', {'isArchived': 1},
        where: 'id = ? AND isArchived = 0', whereArgs: [personId]);
    if (changed != 1) throw StateError('active person not found');
  }

  /// Inserts a debt transaction and (optionally) its mirror ledger entry in
  /// ONE database transaction: both are saved or neither is.
  Future<void> insertDebtTransaction(DebtTransaction t,
      {model.Transaction? mirror}) async {
    _validateMoneyAmount(t.amount);
    if (mirror != null) _validateMoneyAmount(mirror.amount);
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debt_transactions', t.toJson(),
          conflictAlgorithm: ConflictAlgorithm.abort);
      if (mirror != null) {
        await txn.insert('transactions', mirror.toJson(),
            conflictAlgorithm: ConflictAlgorithm.abort);
      }
    });
  }

  /// Deletes a debt transaction and the ledger entry generated from it.
  Future<void> deleteDebtTransaction(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('transactions', where: 'sourceId = ?', whereArgs: [id]);
      await txn.delete('debt_transactions', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<PersonDeletionSummary> getPersonDeletionSummary(String personId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT COUNT(*) AS c,
             COALESCE(SUM(CASE type WHEN 'gave' THEN COALESCE(amountPaise, CAST(ROUND(amount * 100) AS INTEGER)) ELSE -COALESCE(amountPaise, CAST(ROUND(amount * 100) AS INTEGER)) END), 0) AS balPaise
      FROM debt_transactions WHERE personId = ?
    ''', [personId]);
    final linked = Sqflite.firstIntValue(await db.rawQuery('''
      SELECT COUNT(*) FROM transactions
      WHERE sourceId IN (SELECT id FROM debt_transactions WHERE personId = ?)
    ''', [personId])) ??
        0;
    final r = rows.first;
    return PersonDeletionSummary(
      debtTransactionCount: (r['c'] as num).toInt(),
      balance: Money.fromMinorUnits((r['balPaise'] as num).toInt()),
      linkedLedgerCount: linked,
    );
  }

  /// Deletes a person together with ALL of their debt transactions (and the
  /// ledger entries generated from them) atomically. If any step fails the
  /// whole operation is rolled back.
  Future<void> deletePersonCascade(String personId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.rawDelete('''
        DELETE FROM transactions
        WHERE sourceId IN (SELECT id FROM debt_transactions WHERE personId = ?)
      ''', [personId]);
      // Explicit even though the FK would cascade, so behaviour does not
      // depend on the PRAGMA being active.
      await txn.delete('debt_transactions',
          where: 'personId = ?', whereArgs: [personId]);
      final n = await txn
          .delete('debt_persons', where: 'id = ?', whereArgs: [personId]);
      if (n != 1) {
        throw StateError('person not found'); // forces rollback
      }
    });
  }
}
