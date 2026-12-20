import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/network/dio_client.dart';
import '../../core/platform/native_dialer.dart';
import '../../core/sync/connectivity_sync_service.dart';
import '../../core/sync/sync_engine.dart';
import '../../data/datasources/local/contact_local_data_source.dart';
import '../../data/datasources/remote/contact_remote_data_source.dart';
import '../../data/repositories/contact_repository_impl.dart';
import '../../domain/repositories/contact_repository.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase.instance;
});

final dioClientProvider = Provider<DioClient>((ref) {
  return DioClient();
});

final contactLocalDataSourceProvider = Provider<ContactLocalDataSource>((ref) {
  return ContactLocalDataSource(appDatabase: ref.watch(appDatabaseProvider));
});

final contactRemoteDataSourceProvider = Provider<ContactRemoteDataSource>((
  ref,
) {
  return ContactRemoteDataSource(dioClient: ref.watch(dioClientProvider));
});

final contactRepositoryProvider = Provider<ContactRepository>((ref) {
  return ContactRepositoryImpl(
    localDataSource: ref.watch(contactLocalDataSourceProvider),
    remoteDataSource: ref.watch(contactRemoteDataSourceProvider),
  );
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    localDataSource: ref.watch(contactLocalDataSourceProvider),
    remoteDataSource: ref.watch(contactRemoteDataSourceProvider),
  );
});

final nativeDialerProvider = Provider<NativeDialer>((ref) {
  return const NativeDialer();
});

final connectivitySyncServiceProvider = Provider<ConnectivitySyncService>((
  ref,
) {
  final service = ConnectivitySyncService(
    syncEngine: ref.watch(syncEngineProvider),
  );
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});
