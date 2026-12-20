import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:contact_manager/core/database/app_database.dart';
import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/core/sync/connectivity_sync_service.dart';
import 'package:contact_manager/core/sync/sync_engine.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';
import 'package:contact_manager/data/repositories/contact_repository_impl.dart';
import 'package:contact_manager/domain/repositories/contact_repository.dart';
import 'package:contact_manager/presentation/contacts/viewmodels/contacts_list_view_model.dart';
import 'package:contact_manager/presentation/contacts/viewmodels/delete_contact_view_model.dart';
import 'package:contact_manager/presentation/contacts/viewmodels/edit_contact_view_model.dart';
import 'package:contact_manager/presentation/providers/app_providers.dart';

class MockConnectivity extends Mock implements Connectivity {}

class MockDio extends Mock implements Dio {}

class MockContactRemoteDataSource extends Mock
    implements ContactRemoteDataSource {}

void main() {
  late Database database;
  late MockConnectivity connectivity;
  late MockContactRemoteDataSource remoteDataSource;
  late ContactLocalDataSource localDataSource;
  late ContactRepository repository;
  late ConnectivitySyncService syncService;
  late SyncEngine syncEngine;

  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(
      ContactModel(
        id: 'fallback',
        firstName: 'Fallback',
        syncStatus: 'pending',
        updatedAt: 0,
      ),
    );
  });

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute('PRAGMA foreign_keys = ON');
    await database.execute('''
      CREATE TABLE contacts (
        id TEXT PRIMARY KEY NOT NULL,
        server_id INTEGER,
        first_name TEXT NOT NULL,
        last_name TEXT,
        email TEXT,
        phone TEXT,
        image TEXT,
        sync_status TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE sync_queue (
        id TEXT PRIMARY KEY NOT NULL,
        contact_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        next_retry_at INTEGER,
        created_at INTEGER NOT NULL,
        last_error TEXT,
        FOREIGN KEY (contact_id) REFERENCES contacts (id)
          ON DELETE RESTRICT
      )
    ''');
    await database.execute('''
      CREATE TABLE search_history (
        query TEXT NOT NULL COLLATE NOCASE PRIMARY KEY,
        searched_at INTEGER NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE deleted_contacts (
        server_id INTEGER PRIMARY KEY NOT NULL,
        deleted_at INTEGER NOT NULL
      )
    ''');

    connectivity = MockConnectivity();
    remoteDataSource = MockContactRemoteDataSource();
    localDataSource = ContactLocalDataSource(
      appDatabase: AppDatabase.withDatabase(database),
    );
    repository = ContactRepositoryImpl(
      localDataSource: localDataSource,
      remoteDataSource: remoteDataSource,
    );
    syncEngine = SyncEngine(
      localDataSource: localDataSource,
      remoteDataSource: remoteDataSource,
    );
    syncService = ConnectivitySyncService(
      connectivity: connectivity,
      syncEngine: syncEngine,
    );
  });

  tearDown(() async {
    await syncService.dispose();
    await database.close();
  });

  test(
    'online deletion queues locally then syncs and removes the contact',
    () async {
      await localDataSource.insertContact({
        'id': 'online-delete',
        'server_id': 52,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': null,
        'sync_status': 'synced',
        'updated_at': 1,
      });
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(
        () => remoteDataSource.deleteContact(52),
      ).thenAnswer((_) async => true);

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        deleteContactViewModelProvider('online-delete'),
        (previous, next) {},
      );
      addTearDown(subscription.close);
      final viewModel = container.read(
        deleteContactViewModelProvider('online-delete').notifier,
      );

      expect(await viewModel.deleteContact(), isTrue);
      expect(await repository.getContacts(), isEmpty);
      expect(
        (await localDataSource.getContactById('online-delete'))?['sync_status'],
        ContactLocalDataSource.deletingStatus,
      );

      await syncService.syncIfConnected();

      expect(await localDataSource.getContactById('online-delete'), isNull);
      expect(await localDataSource.getSyncQueueEntry('online-delete'), isNull);
      verify(() => remoteDataSource.deleteContact(52)).called(1);
    },
  );

  test(
    'offline deletion stays hidden and queued until connectivity returns',
    () async {
      await localDataSource.insertContact({
        'id': 'offline-delete',
        'server_id': 62,
        'first_name': 'Grace',
        'last_name': 'Hopper',
        'email': 'grace@example.com',
        'phone': '555-0200',
        'image': null,
        'sync_status': 'synced',
        'updated_at': 1,
      });
      var isOnline = false;
      when(() => connectivity.checkConnectivity()).thenAnswer(
        (_) async => [
          isOnline ? ConnectivityResult.wifi : ConnectivityResult.none,
        ],
      );
      when(
        () => remoteDataSource.deleteContact(62),
      ).thenAnswer((_) async => true);

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        deleteContactViewModelProvider('offline-delete'),
        (previous, next) {},
      );
      addTearDown(subscription.close);
      final viewModel = container.read(
        deleteContactViewModelProvider('offline-delete').notifier,
      );

      expect(await viewModel.deleteContact(), isTrue);
      final queued = await localDataSource.getSyncQueueEntry('offline-delete');
      expect(await repository.getContacts(), isEmpty);
      expect(queued?['operation'], 'DELETE');
      verifyNever(() => remoteDataSource.deleteContact(any()));

      isOnline = true;
      await syncService.syncIfConnected();

      expect(await localDataSource.getContactById('offline-delete'), isNull);
      expect(await localDataSource.getSyncQueueEntry('offline-delete'), isNull);
      verify(() => remoteDataSource.deleteContact(62)).called(1);
    },
  );

  test(
    'refresh syncs an offline contact and updates the local state',
    () async {
      when(
        () => remoteDataSource.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));
      final pendingContact = await repository.createContact(
        ContactModel(
          id: 'offline-contact',
          firstName: 'Ada',
          lastName: 'Lovelace',
          email: 'ada@example.com',
          syncStatus: 'pending',
          updatedAt: 1,
        ),
      );
      expect(pendingContact.syncStatus, 'pending');

      var syncCreateRequests = 0;
      when(() => remoteDataSource.createContact(any())).thenAnswer((
        invocation,
      ) async {
        syncCreateRequests++;
        final contact = invocation.positionalArguments.single as ContactModel;
        return contact.copyWith(serverId: 52, syncStatus: 'synced');
      });
      when(
        () => remoteDataSource.getContacts(limit: 30, skip: 0),
      ).thenAnswer((_) async => []);
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final stateSubscription = container.listen(
        contactsListViewModelProvider,
        (previous, next) {},
      );
      addTearDown(stateSubscription.close);
      final viewModel = container.read(contactsListViewModelProvider.notifier);

      await viewModel.loadInitial();
      expect(
        container
            .read(contactsListViewModelProvider)
            .contacts
            .single
            .syncStatus,
        'pending',
      );

      await viewModel.refresh();

      final contacts = container.read(contactsListViewModelProvider).contacts;
      final storedContact = await localDataSource.getContactById(
        'offline-contact',
      );
      expect(contacts.single.syncStatus, 'synced');
      expect(storedContact?['sync_status'], 'synced');
      expect(storedContact?['server_id'], 52);
      expect(
        await localDataSource.getSyncQueueEntry('offline-contact'),
        isNull,
      );
      expect(syncCreateRequests, 1);
      verify(() => remoteDataSource.createContact(any())).called(1);
      verify(() => connectivity.checkConnectivity()).called(1);
    },
  );

  test(
    'refresh while offline leaves the contact pending in the queue',
    () async {
      when(
        () => remoteDataSource.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));
      when(
        () => remoteDataSource.getContacts(limit: 30, skip: 0),
      ).thenThrow(const RemoteDataSourceException('Offline'));
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.none]);

      final pendingContact = await repository.createContact(
        ContactModel(
          id: 'offline-contact',
          firstName: 'Ada',
          lastName: 'Lovelace',
          syncStatus: 'pending',
          updatedAt: 1,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final stateSubscription = container.listen(
        contactsListViewModelProvider,
        (previous, next) {},
      );
      addTearDown(stateSubscription.close);
      final viewModel = container.read(contactsListViewModelProvider.notifier);

      await viewModel.loadInitial();
      await viewModel.refresh();

      final contact = container
          .read(contactsListViewModelProvider)
          .contacts
          .single;
      final queueEntry = await localDataSource.getSyncQueueEntry(
        pendingContact.id,
      );
      expect(contact.syncStatus, 'pending');
      expect(queueEntry?['operation'], 'CREATE');
      expect(queueEntry?['attempts'], 0);
      verifyNever(() => remoteDataSource.createContact(any()));
      verify(() => connectivity.checkConnectivity()).called(1);
    },
  );

  test(
    'editing a synced contact processes its UPDATE queue entry online',
    () async {
      await localDataSource.insertContact({
        'id': 'server-contact-local-id',
        'server_id': 52,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': null,
        'sync_status': 'synced',
        'updated_at': 1,
      });
      when(() => remoteDataSource.updateContact(52, any())).thenAnswer((
        invocation,
      ) async {
        return invocation.positionalArguments[1] as ContactModel;
      });
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final stateSubscription = container.listen(
        editContactViewModelProvider('server-contact-local-id'),
        (previous, next) {},
      );
      addTearDown(stateSubscription.close);
      final viewModel = container.read(
        editContactViewModelProvider('server-contact-local-id').notifier,
      );

      final updatedContact = await viewModel.saveContact(
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@example.com',
        phone: '555-0200',
      );
      final storedContact = await localDataSource.getContactById(
        'server-contact-local-id',
      );

      expect(updatedContact?.firstName, 'Grace');
      expect(updatedContact?.syncStatus, 'synced');
      expect(storedContact?['server_id'], 52);
      expect(storedContact?['sync_status'], 'synced');
      expect(
        await localDataSource.getSyncQueueEntry('server-contact-local-id'),
        isNull,
      );
      verify(() => remoteDataSource.updateContact(52, any())).called(1);
    },
  );

  test('offline edit stays pending and synchronizes after reconnect', () async {
    await localDataSource.insertContact({
      'id': 'offline-edit-contact',
      'server_id': 62,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'email': 'ada@example.com',
      'phone': '555-0100',
      'image': null,
      'sync_status': 'synced',
      'updated_at': 1,
    });
    var isOnline = false;
    when(() => connectivity.checkConnectivity()).thenAnswer(
      (_) async => [
        isOnline ? ConnectivityResult.wifi : ConnectivityResult.none,
      ],
    );
    when(() => remoteDataSource.updateContact(62, any())).thenAnswer((
      invocation,
    ) async {
      return invocation.positionalArguments[1] as ContactModel;
    });

    final container = ProviderContainer(
      overrides: [
        contactRepositoryProvider.overrideWithValue(repository),
        connectivitySyncServiceProvider.overrideWithValue(syncService),
        syncEngineProvider.overrideWithValue(syncEngine),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      editContactViewModelProvider('offline-edit-contact'),
      (previous, next) {},
    );
    addTearDown(subscription.close);
    final viewModel = container.read(
      editContactViewModelProvider('offline-edit-contact').notifier,
    );

    final offlineEdit = await viewModel.saveContact(
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
      phone: '555-0200',
    );
    expect(offlineEdit?.syncStatus, 'pending');
    final pendingQueue = await localDataSource.getSyncQueueEntry(
      'offline-edit-contact',
    );
    expect(pendingQueue?['operation'], 'UPDATE');

    isOnline = true;
    await syncService.syncIfConnected();

    final syncedContact = await repository.getContactByLocalId(
      'offline-edit-contact',
    );
    expect(syncedContact?.syncStatus, 'synced');
    expect(syncedContact?.firstName, 'Grace');
    expect(
      await localDataSource.getSyncQueueEntry('offline-edit-contact'),
      isNull,
    );
    verify(() => remoteDataSource.updateContact(62, any())).called(1);
  });

  test(
    'editing a local contact without a server ID queues CREATE and syncs online',
    () async {
      await localDataSource.insertContact({
        'id': 'local-without-queue',
        'server_id': null,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': null,
        'sync_status': 'pending',
        'updated_at': 1,
      });
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);

      Map<String, Object?>? queuedAtRequest;
      when(() => remoteDataSource.createContact(any())).thenAnswer((
        invocation,
      ) async {
        final rows = await database.query(
          'sync_queue',
          where: 'contact_id = ?',
          whereArgs: ['local-without-queue'],
        );
        queuedAtRequest = rows.single;
        final contact = invocation.positionalArguments.single as ContactModel;
        return contact.copyWith(serverId: 90);
      });

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        editContactViewModelProvider('local-without-queue'),
        (previous, next) {},
      );
      addTearDown(subscription.close);
      final viewModel = container.read(
        editContactViewModelProvider('local-without-queue').notifier,
      );

      final saved = await viewModel.saveContact(
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@example.com',
        phone: '555-0200',
      );
      final stored = await localDataSource.getContactById(
        'local-without-queue',
      );

      expect(queuedAtRequest?['operation'], 'CREATE');
      expect(queuedAtRequest?['attempts'], 0);
      expect(queuedAtRequest?['next_retry_at'], isNull);
      expect(saved?.syncStatus, 'synced');
      expect(saved?.serverId, 90);
      expect(stored?['sync_status'], 'synced');
      expect(stored?['server_id'], 90);
      expect(
        await localDataSource.getSyncQueueEntry('local-without-queue'),
        isNull,
      );
      verify(() => remoteDataSource.createContact(any())).called(1);
      verifyNever(() => remoteDataSource.updateContact(any(), any()));
    },
  );

  test(
    'editing pending CREATE keeps one queue entry and sends latest data once',
    () async {
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(() => remoteDataSource.createContact(any())).thenAnswer((
        invocation,
      ) async {
        final contact = invocation.positionalArguments.single as ContactModel;
        return contact.copyWith(serverId: 71);
      });

      final created = await repository.createContact(
        ContactModel(
          id: '',
          firstName: 'Ada',
          lastName: 'Lovelace',
          email: 'ada@example.com',
          syncStatus: 'pending',
          updatedAt: 1,
        ),
      );
      final queuedBeforeEdit = await localDataSource.getSyncQueueEntry(
        created.id,
      );
      expect(queuedBeforeEdit?['operation'], 'CREATE');
      expect(queuedBeforeEdit?['attempts'], 0);
      expect(queuedBeforeEdit?['next_retry_at'], isNull);
      await localDataSource.updateQueueRetry(
        queueId: queuedBeforeEdit!['id']! as String,
        attempts: 2,
        nextRetryAt: DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        lastError: 'Previous transient failure',
      );
      Map<String, Object?>? queueAtCreateRequest;
      when(() => remoteDataSource.createContact(any())).thenAnswer((
        invocation,
      ) async {
        final rows = await database.query(
          'sync_queue',
          where: 'contact_id = ?',
          whereArgs: [created.id],
        );
        queueAtCreateRequest = rows.single;
        final contact = invocation.positionalArguments.single as ContactModel;
        return contact.copyWith(serverId: 71);
      });

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(syncService),
          syncEngineProvider.overrideWithValue(syncEngine),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        editContactViewModelProvider(created.id),
        (previous, next) {},
      );
      addTearDown(subscription.close);
      final viewModel = container.read(
        editContactViewModelProvider(created.id).notifier,
      );

      final saved = await viewModel.saveContact(
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@example.com',
        phone: '',
      );
      final queue = await database.query('sync_queue');

      expect(saved?.syncStatus, 'synced');
      expect(saved?.serverId, 71);
      expect(queueAtCreateRequest?['operation'], 'CREATE');
      expect(queueAtCreateRequest?['attempts'], 0);
      expect(queueAtCreateRequest?['next_retry_at'], isNull);
      expect(queue, isEmpty);
      verify(
        () => remoteDataSource.createContact(
          any(
            that: isA<ContactModel>().having(
              (contact) => contact.firstName,
              'firstName',
              'Grace',
            ),
          ),
        ),
      ).called(1);
      verifyNever(() => remoteDataSource.updateContact(any(), any()));
    },
  );

  test('stale update response cannot overwrite a newer local edit', () async {
    await localDataSource.insertContact({
      'id': 'stale-response-contact',
      'server_id': 88,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'email': 'ada@example.com',
      'phone': '555-0100',
      'image': null,
      'sync_status': 'synced',
      'updated_at': 1,
    });
    final requestStarted = Completer<void>();
    final response = Completer<ContactModel>();
    when(() => remoteDataSource.updateContact(88, any())).thenAnswer((_) {
      if (!requestStarted.isCompleted) {
        requestStarted.complete();
      }
      return response.future;
    });

    final initial = await repository.getContactByLocalId(
      'stale-response-contact',
    );
    await repository.updateContact(initial!.copyWith(firstName: 'First edit'));
    final processing = syncEngine.processQueue();
    await requestStarted.future;

    final current = await repository.getContactByLocalId(
      'stale-response-contact',
    );
    await repository.updateContact(
      current!.copyWith(firstName: 'Newer edit', email: 'newer@example.com'),
    );
    response.complete(initial.copyWith(firstName: 'Stale server response'));
    await processing;

    final stored = await repository.getContactByLocalId(
      'stale-response-contact',
    );
    final queueEntry = await localDataSource.getSyncQueueEntry(
      'stale-response-contact',
    );
    final payload = jsonDecode(queueEntry!['payload']! as String);
    expect(stored?.firstName, 'Newer edit');
    expect(stored?.email, 'newer@example.com');
    expect(stored?.syncStatus, 'pending');
    expect(queueEntry['operation'], 'UPDATE');
    expect(payload['firstName'], 'Newer edit');
    expect(payload['email'], 'newer@example.com');
  });

  test(
    'editing a newly created DummyJSON contact completes UPDATE sync to synced',
    () async {
      final dio = MockDio();
      final realRemote = ContactRemoteDataSource(
        dioClient: DioClient(dio: dio),
      );
      final realEngine = SyncEngine(
        localDataSource: localDataSource,
        remoteDataSource: realRemote,
      );
      final realSyncService = ConnectivitySyncService(
        connectivity: connectivity,
        syncEngine: realEngine,
      );
      addTearDown(realSyncService.dispose);
      when(
        () => connectivity.checkConnectivity(),
      ).thenAnswer((_) async => [ConnectivityResult.wifi]);
      when(() => dio.post('/users/add', data: any(named: 'data'))).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(
            baseUrl: 'https://dummyjson.com',
            path: '/users/add',
          ),
          statusCode: 201,
          data: {
            'id': 209,
            'firstName': 'Ada',
            'lastName': 'Lovelace',
            'email': 'ada@example.com',
            'phone': '90825 62499',
          },
        ),
      );
      final updateRequestOptions = RequestOptions(
        baseUrl: 'https://dummyjson.com',
        path: '/users/209',
      );
      when(() => dio.put('/users/209', data: any(named: 'data'))).thenThrow(
        DioException(
          requestOptions: updateRequestOptions,
          response: Response<dynamic>(
            requestOptions: updateRequestOptions,
            statusCode: 404,
            data: {'message': "User with id '209' not found"},
          ),
          type: DioExceptionType.badResponse,
        ),
      );

      final created = await repository.createContact(
        ContactModel(
          id: 'new-dummyjson-contact',
          firstName: 'Ada',
          lastName: 'Lovelace',
          email: 'ada@example.com',
          phone: '90825 62499',
          syncStatus: 'pending',
          updatedAt: 1,
        ),
      );
      await realSyncService.syncIfConnected();

      final syncedAfterCreate = await repository.getContactByLocalId(
        created.id,
      );
      expect(syncedAfterCreate?.serverId, 209);
      expect(syncedAfterCreate?.syncStatus, 'synced');
      expect(await localDataSource.getSyncQueueEntry(created.id), isNull);

      final container = ProviderContainer(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repository),
          connectivitySyncServiceProvider.overrideWithValue(realSyncService),
          syncEngineProvider.overrideWithValue(realEngine),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        editContactViewModelProvider(created.id),
        (previous, next) {},
      );
      addTearDown(subscription.close);

      final savedAfterEdit = await container
          .read(editContactViewModelProvider(created.id).notifier)
          .saveContact(
            firstName: 'Ada Updated',
            lastName: 'Lovelace',
            email: 'ada@example.com',
            phone: '90825 62499',
          );

      final storedAfterEdit = await localDataSource.getContactById(created.id);
      expect(savedAfterEdit?.firstName, 'Ada Updated');
      expect(savedAfterEdit?.serverId, 209);
      expect(savedAfterEdit?.syncStatus, 'synced');
      expect(storedAfterEdit?['sync_status'], 'synced');
      expect(await localDataSource.getSyncQueueEntry(created.id), isNull);
      verify(() => dio.post('/users/add', data: any(named: 'data'))).called(1);
      verify(() => dio.put('/users/209', data: any(named: 'data'))).called(1);
    },
  );
}
