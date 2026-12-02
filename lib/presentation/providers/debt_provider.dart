// lib/presentation/providers/debt_provider.dart
//
// Debt data now lives in SQLite (tables debt_persons / debt_transactions).
// State lists are reloaded from the database after every change, so balances
// are always derived from the stored transaction history, never from cached
// totals.
//
// Terminology (used consistently across the app):
//   DebtType.gave     = আমি দিয়েছি  → money I GAVE   → they owe me (পাওনা)
//   DebtType.received = আমি পেয়েছি  → money I RECEIVED → I owe them (দেনা)
//   net = gave − received   (>0: receivable, <0: payable)

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/app_log.dart';
import '../../core/money.dart';
import '../../data/local/image_storage.dart';
import '../../data/local/database_helper.dart';
import '../../domain/models/debt_model.dart';
import '../../domain/models/transaction.dart';
import 'transaction_provider.dart';

/// Category name used for ledger entries generated from debt transactions.
const String kDebtLedgerCategory = 'দেনা-পাওনা';
 
enum DebtLoadStatus { loading, loaded, error }

final debtPersonsLoadStatusProvider = StateProvider<DebtLoadStatus>(
  (ref) => DebtLoadStatus.loading,
);

final debtTransactionsLoadStatusProvider = StateProvider<DebtLoadStatus>(
  (ref) => DebtLoadStatus.loading,
);


// ── Persons provider ─────────────────────────────────────────
class DebtPersonNotifier extends StateNotifier<List<DebtPerson>> {
  DebtPersonNotifier(
    this._ref, {
    Future<List<DebtPerson>> Function()? loadPersons,
  })  : _loadPersons = loadPersons ?? DatabaseHelper.instance.getAllPersons,
        super([]) {
    reload();
  }

  final Ref _ref;
  final Future<List<DebtPerson>> Function() _loadPersons;
  final _db = DatabaseHelper.instance;
  int _loadGeneration = 0;

  Future<void> reload() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    _ref.read(debtPersonsLoadStatusProvider.notifier).state =
        DebtLoadStatus.loading;
    try {
      final persons = await _loadPersons();
      if (!mounted || generation != _loadGeneration) return;
      state = persons;
      _ref.read(debtPersonsLoadStatusProvider.notifier).state =
          DebtLoadStatus.loaded;
    } catch (e, st) {
      if (!mounted || generation != _loadGeneration) return;
      _ref.read(debtPersonsLoadStatusProvider.notifier).state =
          DebtLoadStatus.error;
      appLog('DebtPersonNotifier.reload', e, st);
    }
  }

  Future<void> addPerson(DebtPerson person) async {
    final imagePath = person.imagePath == null
        ? null
        : await ImageStorage.persist(person.imagePath!, folder: 'debt_people');
    await _db.insertPerson(DebtPerson(
      id: person.id,
      name: person.name,
      phone: person.phone,
      imagePath: imagePath,
    ));
    await reload();
  }

  Future<void> updatePerson(DebtPerson person) async {
    final imagePath = person.imagePath == null
        ? null
        : await ImageStorage.persist(person.imagePath!, folder: 'debt_people');
    await _db.updatePerson(DebtPerson(
      id: person.id,
      name: person.name,
      phone: person.phone,
      imagePath: imagePath,
    ));
    await reload();
  }

  /// What deleting [personId] would remove (shown in the confirmation dialog).
  Future<PersonDeletionSummary> deletionSummary(String personId) =>
      _db.getPersonDeletionSummary(personId);

  /// Deletes the person, ALL their debt transactions and the ledger entries
  /// generated from them, atomically; then refreshes every dependent provider.
  Future<void> deletePerson(String id) async {
    await _db.deletePersonCascade(id);
    await reload();
    await _ref.read(debtTransactionsProvider.notifier).reload();
    _ref.invalidate(transactionsProvider);
  }
}

final debtPersonsProvider =
    StateNotifierProvider<DebtPersonNotifier, List<DebtPerson>>(
        (ref) => DebtPersonNotifier(ref));

// ── Debt transactions provider ───────────────────────────────
class DebtTransactionNotifier extends StateNotifier<List<DebtTransaction>> {
  DebtTransactionNotifier(
    this._ref, {
    Future<List<DebtTransaction>> Function()? loadTransactions,
  })  : _loadTransactions =
            loadTransactions ?? DatabaseHelper.instance.getAllDebtTransactions,
        super([]) {
    reload();
  }

  final Ref _ref;
  final Future<List<DebtTransaction>> Function() _loadTransactions;
  final _db = DatabaseHelper.instance;
  int _loadGeneration = 0;

  Future<void> reload() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    _ref.read(debtTransactionsLoadStatusProvider.notifier).state =
        DebtLoadStatus.loading;
    try {
      final transactions = await _loadTransactions();
      if (!mounted || generation != _loadGeneration) return;
      state = transactions;
      _ref.read(debtTransactionsLoadStatusProvider.notifier).state =
          DebtLoadStatus.loaded;
    } catch (e, st) {
      if (!mounted || generation != _loadGeneration) return;
      _ref.read(debtTransactionsLoadStatusProvider.notifier).state =
          DebtLoadStatus.error;
      appLog('DebtTransactionNotifier.reload', e, st);
    }
  }

  /// Adds a debt transaction. With [affectMain] a linked income/expense entry
  /// is created in the main ledger in the SAME database transaction.
  Future<void> add(DebtTransaction tx, {bool affectMain = false}) async {
    Transaction? mirror;
    if (affectMain) {
      final gave = tx.type == DebtType.gave;
      mirror = Transaction(
        id: const Uuid().v4(),
        type: gave ? TransactionType.expense : TransactionType.income,
        category: kDebtLedgerCategory,
        amount: tx.amount,
        note: tx.note,
        date: tx.date,
        icon: gave ? '💸' : '💰',
        sourceId: tx.id,
      );
    }
    await _db.insertDebtTransaction(tx, mirror: mirror);
    await reload();
    if (affectMain) _ref.invalidate(transactionsProvider);
  }

  /// Deletes the debt transaction and the ledger entry generated from it.
  Future<void> delete(String id) async {
    await _db.deleteDebtTransaction(id);
    await reload();
    _ref.invalidate(transactionsProvider);
  }

  List<DebtTransaction> forPerson(String personId) =>
      state.where((t) => t.personId == personId).toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  // Positive = person owes me, Negative = I owe person
  double netForPerson(String personId) => Money.sum(forPerson(personId).map(
      (t) => t.type == DebtType.gave ? t.amount : -t.amount));
}

final debtTransactionsProvider =
    StateNotifierProvider<DebtTransactionNotifier, List<DebtTransaction>>(
        (ref) => DebtTransactionNotifier(ref));

// ── Helper: net balance per person ───────────────────────────
final personNetProvider = Provider.family<double, String>((ref, personId) {
  final txs = ref.watch(debtTransactionsProvider);
  return Money.sum(txs
      .where((t) => t.personId == personId)
      .map((t) => t.type == DebtType.gave ? t.amount : -t.amount));
});

/// Per-person net balances (personId → gave − received).
final personNetsProvider = Provider<Map<String, double>>((ref) {
  final txs = ref.watch(debtTransactionsProvider);
  final minorUnits = <String, int>{};
  for (final t in txs) {
    final signed = t.type == DebtType.gave ? t.amountPaise : -t.amountPaise;
    minorUnits[t.personId] = (minorUnits[t.personId] ?? 0) + signed;
  }
  return minorUnits.map((id, value) =>
      MapEntry(id, Money.fromMinorUnits(value)));
});

/// Total receivable (পাওনা): sum of positive per-person balances.
final totalReceivableProvider = Provider<double>((ref) => ref
    .watch(personNetsProvider)
    .values
    .where((v) => v > 0)
    .moneySum());

/// Total payable (দেনা): sum of negative per-person balances, as a positive number.
final totalPayableProvider = Provider<double>((ref) => ref
    .watch(personNetsProvider)
    .values
    .where((v) => v < 0)
    .moneySum());

// ── Net debt across all persons (kept name; positive = net owed to me) ──
final totalOwedToMeProvider = Provider<double>((ref) {
  final txs = ref.watch(debtTransactionsProvider);
  return Money.sum(txs.map(
      (t) => t.type == DebtType.gave ? t.amount : -t.amount));
});
