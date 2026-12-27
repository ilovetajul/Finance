import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:financeflow/domain/models/transaction.dart';
import 'package:financeflow/presentation/screens/add_transaction/add_transaction_screen.dart';
import 'package:financeflow/presentation/screens/category/category_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final categories = List.generate(
    9,
    (index) => AppCategory(
      id: 'category-$index',
      name: 'দীর্ঘ ক্যাটাগরি নাম ${index + 1}',
      icon: '🧾',
      type: TransactionType.expense,
    ),
  );

  Future<void> pumpAddTransaction(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          categoriesProvider.overrideWith(
            (ref) => CategoryNotifier(
              onLoadStatusChanged: (status) {
                ref.read(categoryLoadStatusProvider.notifier).state = status;
              },
              loadRows: () async =>
                  categories.map((category) => category.toJson()).toList(),
            ),
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: const AddTransactionScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('category choices fit a narrow 320px screen', (tester) async {
    await pumpAddTransaction(
      tester,
      size: const Size(320, 720),
      textScale: 1,
    );

    expect(find.text('Add Transaction'), findsOneWidget);
    expect(find.text('Category বেছে নাও'), findsOneWidget);
    expect(find.text('দীর্ঘ ক্যাটাগরি নাম 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('category choices do not overflow at 200 percent text scale',
      (tester) async {
    await pumpAddTransaction(
      tester,
      size: const Size(320, 720),
      textScale: 2,
    );

    expect(find.text('Add Transaction'), findsOneWidget);
    expect(find.text('Category বেছে নাও'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
