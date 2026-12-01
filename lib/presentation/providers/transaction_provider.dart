import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../data/local/database_helper.dart';
import '../../core/money.dart';
import '../../domain/models/transaction.dart';

/// Shown whenever someone tries to edit/delete a ledger entry that was generated
/// from a debt transaction.
const String kDebtLinkedMessage =
    'এই লেনদেনটি দেনা-পাওনা থেকে তৈরি হয়েছে। এটি পরিবর্তন করতে দেনা-পাওনা বিভাগ ব্যবহার করুন।';

/// Thrown when a debt-linked ledger entry is edited/deleted through the normal
/// transaction path. Nothing has been changed when this is thrown.
class LinkedTransactionException implements Exception {
  String get userMessage => kDebtLinkedMessage;
  @override
  String toString() => 'LinkedTransactionException';
}

final transactionsProvider =
    AsyncNotifierProvider<TransactionNotifier, List<Transaction>>(
        TransactionNotifier.new);

class TransactionNotifier extends AsyncNotifier<List<Transaction>> {
  final _db = DatabaseHelper.instance;

  @override
  Future<List<Transaction>> build() => _db.getAllTransactions();

  Future<void> add({
    required TransactionType type,
    required String category,
    required double amount,
    required String note,
    required DateTime date,
    required String icon,
  }) async {
    final tx = Transaction(
      id: const Uuid().v4(),
      type: type,
      category: category,
      amount: amount,
      note: note,
      date: date,
      icon: icon,
    );
    await _db.insertTransaction(tx);
    ref.invalidateSelf();
  }

  // edit নাম ব্যবহার করো — update নয়
  Future<void> edit(Transaction tx) async {
    if (tx.isDebtLinked || await _db.isDebtLinkedTransaction(tx.id)) {
      throw LinkedTransactionException();
    }
    await _db.updateTransaction(tx);
    ref.invalidateSelf();
  }

  Future<void> remove(String id) async {
    // Debt-generated entries are removed only together with their debt
    // transaction (DatabaseHelper.deleteDebtTransaction / deletePersonCascade).
    if (await _db.isDebtLinkedTransaction(id)) {
      throw LinkedTransactionException();
    }
    await _db.deleteTransaction(id);
    ref.invalidateSelf();
  }

  Future<void> restoreAll(List<Transaction> txs) async {
    await _db.deleteAll();
    await _db.insertAll(txs);
    ref.invalidateSelf();
  }
}

final selectedMonthProvider = StateProvider<DateTime>(
    (ref) => DateTime(DateTime.now().year, DateTime.now().month));

final filteredTransactionsProvider =
    Provider<List<Transaction>>((ref) {
  final selectedMonth = ref.watch(selectedMonthProvider);
  return ref.watch(transactionsProvider).maybeWhen(
    data: (txs) => txs
        .where((t) =>
            t.date.year == selectedMonth.year &&
            t.date.month == selectedMonth.month)
        .toList(),
    orElse: () => [],
  );
});

final totalIncomeProvider = Provider<double>((ref) => Money.sum(ref
    .watch(filteredTransactionsProvider)
    .where((t) => t.type == TransactionType.income)
    .map((t) => t.amount)));

final totalExpenseProvider = Provider<double>((ref) => Money.sum(ref
    .watch(filteredTransactionsProvider)
    .where((t) => t.type == TransactionType.expense)
    .map((t) => t.amount)));

final balanceProvider = Provider<double>((ref) => Money.fromMinorUnits(
    Money.toMinorUnits(ref.watch(totalIncomeProvider)) -
    Money.toMinorUnits(ref.watch(totalExpenseProvider))));

final allTimeBalanceProvider = Provider<double>((ref) {
  return ref.watch(transactionsProvider).maybeWhen(
    data: (txs) {
      final income = txs
          .where((t) => t.type == TransactionType.income)
          .fold(0.0, (s, t) => s + t.amount);
      final expense = txs
          .where((t) => t.type == TransactionType.expense)
          .fold(0.0, (s, t) => s + t.amount);
      return Money.fromMinorUnits(
          Money.toMinorUnits(income) - Money.toMinorUnits(expense));
    },
    orElse: () => 0.0,
  );
});
