import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:financeflow/domain/models/debt_model.dart';
import 'package:financeflow/presentation/providers/debt_provider.dart';
import 'package:financeflow/presentation/screens/debt/debt_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpDebtScreen(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final persons = List.generate(
      4,
      (index) => DebtPerson(
        id: 'person-$index',
        name: 'Long person name ${index + 1} for narrow screen',
        phone: '+880 1700 000 00$index',
      ),
    );
    final transactions = List.generate(
      4,
      (index) => DebtTransaction(
        id: 'debt-$index',
        personId: 'person-$index',
        amount: 9876543.21,
        type: index.isEven ? DebtType.gave : DebtType.received,
        date: DateTime(2026, 12, 24),
        note: 'Responsive layout test',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          debtPersonsProvider.overrideWith(
            (ref) => DebtPersonNotifier(
              ref,
              loadPersons: () async => persons,
            ),
          ),
          debtTransactionsProvider.overrideWith(
            (ref) => DebtTransactionNotifier(
              ref,
              loadTransactions: () async => transactions,
            ),
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: const DebtManagementScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('debt overview fits a narrow 320px screen', (tester) async {
    await pumpDebtScreen(
      tester,
      size: const Size(320, 640),
      textScale: 1,
    );

    expect(find.text('দেনা-পাওনা'), findsOneWidget);
    expect(find.textContaining('Long person name'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('debt overview avoids overflow with large text', (tester) async {
    await pumpDebtScreen(
      tester,
      size: const Size(320, 640),
      textScale: 2,
    );

    expect(find.text('দেনা-পাওনা'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
