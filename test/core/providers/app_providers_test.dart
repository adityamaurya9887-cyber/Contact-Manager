import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:contact_manager/presentation/providers/app_providers.dart';

void main() {
  test('provides shared instances within a ProviderContainer', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(contactLocalDataSourceProvider),
      same(container.read(contactLocalDataSourceProvider)),
    );
    expect(
      container.read(contactRemoteDataSourceProvider),
      same(container.read(contactRemoteDataSourceProvider)),
    );
    expect(
      container.read(contactRepositoryProvider),
      same(container.read(contactRepositoryProvider)),
    );
    expect(
      container.read(syncEngineProvider),
      same(container.read(syncEngineProvider)),
    );
    expect(
      container.read(connectivitySyncServiceProvider),
      same(container.read(connectivitySyncServiceProvider)),
    );
  });
}
