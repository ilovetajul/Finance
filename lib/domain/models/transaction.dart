import '../../core/money.dart';

enum TransactionType { income, expense }

class Transaction {
  final String id;
  final TransactionType type;
  final String category;
  final double amount;
  final String note;
  final DateTime date;
  final String icon;

  /// Id of the record this entry was generated from (e.g. a debt transaction
  /// created with "মূল ব্যালেন্সেও"). Null for ordinary entries.
  final String? sourceId;

  Transaction({
    required this.id,
    required this.type,
    required this.category,
    required this.amount,
    required this.note,
    required this.date,
    required this.icon,
    this.sourceId,
  });

  int get amountPaise => Money.toMinorUnits(amount);

  /// True for entries generated from a debt transaction (see [sourceId]). They
  /// are managed from the debt section and must not be edited or deleted
  /// independently, otherwise the debt ledger and the main ledger would disagree.
  bool get isDebtLinked => sourceId != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'category': category,
    'amount': amount,
    'amountPaise': amountPaise,
    'note': note,
    'date': date.toIso8601String(),
    'icon': icon,
    'sourceId': sourceId,
  };

  factory Transaction.fromJson(Map<String, dynamic> json) => Transaction(
    id: json['id'] as String,
    type: TransactionType.values.byName(json['type'] as String),
    category: json['category'] as String,
    amount: json['amountPaise'] is num
        ? Money.fromMinorUnits((json['amountPaise'] as num).toInt())
        : (json['amount'] as num).toDouble(),
    note: (json['note'] as String?) ?? '',
    date: DateTime.parse(json['date'] as String),
    icon: json['icon'] as String,
    sourceId: json['sourceId'] as String?,
  );

  Transaction copyWith({
    String? id,
    TransactionType? type,
    String? category,
    double? amount,
    String? note,
    DateTime? date,
    String? icon,
    String? sourceId,
  }) =>
      Transaction(
        id: id ?? this.id,
        type: type ?? this.type,
        category: category ?? this.category,
        amount: amount ?? this.amount,
        note: note ?? this.note,
        date: date ?? this.date,
        icon: icon ?? this.icon,
        sourceId: sourceId ?? this.sourceId,
      );
}
