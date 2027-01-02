import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:financeflow/domain/models/debt_model.dart';
import 'package:financeflow/presentation/providers/debt_provider.dart';
import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('debt providers report loaded after successful reads', () async {
    final container = ProviderContainer(
      overrides: [
        debtPersonsProvider.overrideWith(
          (ref) => DebtPersonNotifier(
            ref,
            loadPersons: () async => [person('p1')],
          ),
        ),
        debtTransactionsProvider.overrideWith(
          (ref) => DebtTransactionNotifier(
            ref,
            loadTransactions: () async => [
              dtx('d1', 'p1', DebtType.gave, 1250),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(debtPersonsProvider.notifier).reload();
    await container.read(debtTransactionsProvider.notifier).reload();

    expect(
      container.read(debtPersonsLoadStatusProvider),
      DebtLoadStatus.loaded,
    );
    expect(
      container.read(debtTransactionsLoadStatusProvider),
      DebtLoadStatus.loaded,
    );
    expect(container.read(debtPersonsProvider).single.id, 'p1');
    expect(container.read(debtTransactionsProvider).single.id, 'd1');
  });

  test('debt providers expose errors and recover on retry', () async {
    var failPersons = true;
    var failTransactions = true;
    final container = ProviderContainer(
      overrides: [
        debtPersonsProvider.overrideWith(
          (ref) => DebtPersonNotifier(
            ref,
            loadPersons: () async {
              if (failPersons) {
                throw StateError('simulated people read failure');
              }
              return [person('p1')];
            },
          ),
        ),
        debtTransactionsProvider.overrideWith(
          (ref) => DebtTransactionNotifier(
            ref,
            loadTransactions: () async {
              if (failTransactions) {
                throw StateError('simulated debt transaction read failure');
              }
              return [dtx('d1', 'p1', DebtType.gave, 1250)];
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(debtPersonsProvider.notifier).reload();
    await container.read(debtTransactionsProvider.notifier).reload();

    expect(
      container.read(debtPersonsLoadStatusProvider),
      DebtLoadStatus.error,
    );
    expect(
      container.read(debtTransactionsLoadStatusProvider),
      DebtLoadStatus.error,
    );

    failPersons = false;
    failTransactions = false;
    await container.read(debtPersonsProvider.notifier).reload();
    await container.read(debtTransactionsProvider.notifier).reload();

    expect(
      container.read(debtPersonsLoadStatusProvider),
      DebtLoadStatus.loaded,
    );
    expect(
      container.read(debtTransactionsLoadStatusProvider),
      DebtLoadStatus.loaded,
    );
    expect(container.read(debtPersonsProvider).single.id, 'p1');
    expect(container.read(debtTransactionsProvider).single.id, 'd1');
  });
}
