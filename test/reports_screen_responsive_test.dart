import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:financeflow/domain/models/transaction.dart';
import 'package:financeflow/presentation/providers/transaction_provider.dart';
import 'package:financeflow/presentation/screens/reports/reports_screen.dart';

class _FakeTransactionNotifier extends TransactionNotifier {
  _FakeTransactionNotifier(this.transactions);

  final List<Transaction> transactions;

  @override
  Future<List<Transaction>> build() async => transactions;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpReports(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final transactions = <Transaction>[
      Transaction(
        id: 'income-1',
        type: TransactionType.income,
        category: 'বেতন',
        amount: 85000,
        note: 'Monthly salary',
        date: DateTime(now.year, now.month, 5),
        icon: '💰',
      ),
      ...List.generate(
        6,
        (index) => Transaction(
          id: 'expense-$index',
          type: TransactionType.expense,
          category: 'দীর্ঘ ক্যাটাগরি নাম পরীক্ষা ${index + 1}',
          amount: 1200 + index * 350,
          note: 'Responsive layout sample',
          date: DateTime(now.year, now.month, 8 + index),
          icon: '🧾',
        ),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transactionsProvider.overrideWith(
            () => _FakeTransactionNotifier(transactions),
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: const ReportsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reports fit a 320px screen at normal text scale',
      (tester) async {
    await pumpReports(
      tester,
      size: const Size(320, 720),
      textScale: 1,
    );

    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('Spending Breakdown'), findsOneWidget);
    expect(find.text('Total Income'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reports avoid overflow at 200 percent text scale',
      (tester) async {
    await pumpReports(
      tester,
      size: const Size(320, 720),
      textScale: 2,
    );

    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('Spending Breakdown'), findsOneWidget);
    expect(find.text('Total Expense'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
