import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/data/local/database_helper.dart';
import '../lib/presentation/screens/category/category_screen.dart';
import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(initFfi);
  tearDown(() async => DatabaseHelper.resetForTesting());

  test('category load reports loaded after a successful database read',
      () async {
    await openTestDb();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(categoriesProvider.notifier).load();

    expect(
      container.read(categoryLoadStatusProvider),
      CategoryLoadStatus.loaded,
    );
  });

  test('category load exposes an error instead of appearing empty', () async {
    final helper = await openTestDb();
    final database = await helper.database;
    await database.execute('DROP TABLE categories');

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(categoriesProvider.notifier).load();

    expect(
      container.read(categoryLoadStatusProvider),
      CategoryLoadStatus.error,
    );
  });
}
