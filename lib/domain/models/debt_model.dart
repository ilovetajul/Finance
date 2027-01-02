// lib/domain/models/debt_model.dart

import '../../core/money.dart';

enum DebtType { gave, received }

class DebtPerson {
  final String id;
  final String name;
  final String phone;
  final String? imagePath;
  final bool isArchived;

  DebtPerson({
    required this.id,
    required this.name,
    required this.phone,
    this.imagePath,
    this.isArchived = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'phone': phone, 'imagePath': imagePath,
    'isArchived': isArchived ? 1 : 0,
  };

  factory DebtPerson.fromJson(Map<String, dynamic> j) => DebtPerson(
    id: j['id'] as String,
    name: j['name'] as String,
    phone: (j['phone'] as String?) ?? '',
    imagePath: j['imagePath'] as String?,
    isArchived: j['isArchived'] == true || (j['isArchived'] as num?)?.toInt() == 1,
  );
}

class DebtTransaction {
  final String id;
  final String personId;
  final double amount;
  final DebtType type; // gave = আমি দিয়েছি, received = আমি পেয়েছি
  final DateTime date;
  final String note;

  DebtTransaction({
    required this.id,
    required this.personId,
    required this.amount,
    required this.type,
    required this.date,
    required this.note,
  });

  int get amountPaise => Money.toMinorUnits(amount);

  Map<String, dynamic> toJson() => {
    'id': id,
    'personId': personId,
    'amount': amount,
    'amountPaise': amountPaise,
    'type': type.name,
    'date': date.toIso8601String(),
    'note': note,
  };

  factory DebtTransaction.fromJson(Map<String, dynamic> j) => DebtTransaction(
    id: j['id'] as String,
    personId: j['personId'] as String,
    amount: j['amountPaise'] is num
        ? Money.fromMinorUnits((j['amountPaise'] as num).toInt())
        : (j['amount'] as num).toDouble(),
    type: DebtType.values.byName(j['type'] as String),
    date: DateTime.parse(j['date'] as String),
    note: (j['note'] as String?) ?? '',
  );
}
