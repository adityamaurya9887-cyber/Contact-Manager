import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:contact_manager/core/database/app_database.dart';
import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/core/sync/sync_engine.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';
import 'package:contact_manager/data/repositories/contact_repository_impl.dart';

class MockContactRemoteDataSource extends Mock
    implements ContactRemoteDataSource {}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'tombstone survives successful DELETE and app restart refresh',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'contacts-delete-tombstone-',
      );
      final databasePath = path.join(directory.path, 'contacts.db');
      Database? database;
      Database? reopenedDatabase;

      try {
        database = await AppDatabase.forPath(databasePath).database;
        final local = ContactLocalDataSource(
          appDatabase: AppDatabase.withDatabase(database),
        );
        final remote = MockContactRemoteDataSource();
        final repository = ContactRepositoryImpl(
          localDataSource: local,
          remoteDataSource: remote,
        );
        await local.insertContact(
          _contact(id: 'deleted-local', serverId: 73).toMap(),
        );
        final contact = await repository.getContactByLocalId('deleted-local');
        expect(await repository.deleteContact(contact!), isTrue);
        when(() => remote.deleteContact(73)).thenAnswer((_) async => true);

        await SyncEngine(
          localDataSource: local,
          remoteDataSource: remote,
        ).processQueue();

        expect(await local.getContactById('deleted-local'), isNull);
        expect(await local.getSyncQueueEntry('deleted-local'), isNull);
        expect(await local.getDeletedServerIds(), contains(73));
        await database.close();
        database = null;

        reopenedDatabase = await AppDatabase.forPath(databasePath).database;
        final reopenedLocal = ContactLocalDataSource(
          appDatabase: AppDatabase.withDatabase(reopenedDatabase),
        );
        final reopenedRemote = MockContactRemoteDataSource();
        when(() => reopenedRemote.getContacts(limit: 10, skip: 0)).thenAnswer(
          (_) async => [
            _contact(id: 'server-deleted', serverId: 73),
            _contact(id: 'server-visible', serverId: 74, firstName: 'Grace'),
          ],
        );
        final reopenedRepository = ContactRepositoryImpl(
          localDataSource: reopenedLocal,
          remoteDataSource: reopenedRemote,
        );

        final refreshed = await reopenedRepository.refreshContacts();
        final storedRows = await reopenedDatabase.query('contacts');

        expect(refreshed.map((item) => item.serverId), [74]);
        expect(storedRows.map((row) => row['server_id']), [74]);
        expect(await reopenedLocal.getDeletedServerIds(), contains(73));
      } finally {
        await database?.close();
        await reopenedDatabase?.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('failed offline DELETE keeps tombstone and queue for retry', () async {
    final directory = await Directory.systemTemp.createTemp(
      'contacts-delete-retry-',
    );
    final databasePath = path.join(directory.path, 'contacts.db');
    Database? database;

    try {
      database = await AppDatabase.forPath(databasePath).database;
      final local = ContactLocalDataSource(
        appDatabase: AppDatabase.withDatabase(database),
      );
      final remote = MockContactRemoteDataSource();
      final repository = ContactRepositoryImpl(
        localDataSource: local,
        remoteDataSource: remote,
      );
      await local.insertContact(
        _contact(id: 'offline-delete', serverId: 81).toMap(),
      );
      final contact = await repository.getContactByLocalId('offline-delete');
      expect(await repository.deleteContact(contact!), isTrue);
      when(
        () => remote.deleteContact(81),
      ).thenThrow(const RemoteDataSourceException('Offline'));

      final engine = SyncEngine(
        localDataSource: local,
        remoteDataSource: remote,
      );
      await engine.processQueue();
      await engine.processQueue();

      final queue = await local.getSyncQueueEntry('offline-delete');
      expect(queue?['operation'], 'DELETE');
      expect(queue?['attempts'], 1);
      expect(queue?['next_retry_at'], isA<int>());
      expect(await local.getDeletedServerIds(), contains(81));
      expect(await repository.getContacts(), isEmpty);
      verify(() => remote.deleteContact(81)).called(1);
    } finally {
      await database?.close();
      await directory.delete(recursive: true);
    }
  });
}

ContactModel _contact({
  required String id,
  required int serverId,
  String firstName = 'Ada',
}) {
  return ContactModel(
    id: id,
    serverId: serverId,
    firstName: firstName,
    lastName: 'Lovelace',
    syncStatus: 'synced',
    updatedAt: 1,
  );
}
