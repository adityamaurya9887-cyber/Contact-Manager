import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:contact_manager/core/sync/connectivity_sync_service.dart';
import 'package:contact_manager/core/sync/sync_engine.dart';

class MockConnectivity extends Mock implements Connectivity {}

class MockSyncEngine extends Mock implements SyncEngine {}

void main() {
  late StreamController<List<ConnectivityResult>> changes;
  late MockConnectivity connectivity;
  late MockSyncEngine syncEngine;

  setUp(() {
    changes = StreamController<List<ConnectivityResult>>.broadcast();
    connectivity = MockConnectivity();
    syncEngine = MockSyncEngine();

    when(
      () => connectivity.onConnectivityChanged,
    ).thenAnswer((_) => changes.stream);
  });

  tearDown(() async {
    await changes.close();
  });

  test('checks connectivity and triggers sync when service starts', () async {
    when(
      () => connectivity.checkConnectivity(),
    ).thenAnswer((_) async => [ConnectivityResult.wifi]);
    when(() => syncEngine.isRunning).thenReturn(false);
    when(() => syncEngine.processQueue()).thenAnswer((_) async {});

    final service = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
    await service.start();
    await Future<void>.delayed(Duration.zero);

    verify(() => connectivity.checkConnectivity()).called(1);
    verify(() => syncEngine.processQueue()).called(1);
    await service.dispose();
  });

  test('does not trigger sync for no connectivity', () async {
    when(
      () => connectivity.checkConnectivity(),
    ).thenAnswer((_) async => [ConnectivityResult.none]);
    when(() => syncEngine.isRunning).thenReturn(false);

    final service = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
    await service.start();
    changes.add([ConnectivityResult.none]);
    await Future<void>.delayed(Duration.zero);

    verifyNever(() => syncEngine.processQueue());
    await service.dispose();
  });

  test('triggers sync when connectivity becomes available', () async {
    when(
      () => connectivity.checkConnectivity(),
    ).thenAnswer((_) async => [ConnectivityResult.none]);
    when(() => syncEngine.isRunning).thenReturn(false);
    when(() => syncEngine.processQueue()).thenAnswer((_) async {});

    final service = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
    await service.start();
    changes.add([ConnectivityResult.mobile]);
    await Future<void>.delayed(Duration.zero);

    verify(() => syncEngine.processQueue()).called(1);
    await service.dispose();
  });

  test('prevents overlapping sync triggers', () async {
    final completer = Completer<void>();
    when(
      () => connectivity.checkConnectivity(),
    ).thenAnswer((_) async => [ConnectivityResult.wifi]);
    when(() => syncEngine.isRunning).thenReturn(false);
    when(() => syncEngine.processQueue()).thenAnswer((_) => completer.future);

    final service = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
    await service.start();
    await Future<void>.delayed(Duration.zero);
    changes.add([ConnectivityResult.wifi]);
    changes.add([ConnectivityResult.mobile]);
    await Future<void>.delayed(Duration.zero);

    verify(() => syncEngine.processQueue()).called(1);
    completer.complete();
    await Future<void>.delayed(Duration.zero);
    await service.dispose();
  });

  test('handles sync and connectivity stream errors safely', () async {
    when(
      () => connectivity.checkConnectivity(),
    ).thenAnswer((_) async => [ConnectivityResult.wifi]);
    when(() => syncEngine.isRunning).thenReturn(false);
    when(() => syncEngine.processQueue()).thenThrow(StateError('Sync failed'));

    final service = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
    await service.start();
    changes.addError(StateError('Connectivity stream failed'));
    await Future<void>.delayed(Duration.zero);

    await service.dispose();
  });
}
