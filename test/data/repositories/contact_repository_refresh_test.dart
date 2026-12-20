import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:contact_manager/core/database/app_database.dart';
import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';
import 'package:contact_manager/data/repositories/contact_repository_impl.dart';

class MockContactRemoteDataSource extends Mock
    implements ContactRemoteDataSource {}

class RacingContactLocalDataSource extends ContactLocalDataSource {
  RacingContactLocalDataSource({required super.appDatabase});

  bool raceNextUpdate = false;

  @override
  Future<int> updateContactIfUnchanged({
    required String localId,
    required int expectedUpdatedAt,
    required Map<String, Object?> changes,
  }) async {
    if (raceNextUpdate) {
      raceNextUpdate = false;
      await updateContact(localId, {
        'first_name': 'New local value',
        'email': 'new-local@example.com',
        'sync_status': 'pending',
        'updated_at': expectedUpdatedAt + 1,
      });
    }

    return super.updateContactIfUnchanged(
      localId: localId,
      expectedUpdatedAt: expectedUpdatedAt,
      changes: changes,
    );
  }
}

void main() {
  late Database database;
  late ContactLocalDataSource localDataSource;
  late MockContactRemoteDataSource remoteDataSource;
  late ContactRepositoryImpl repository;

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

    localDataSource = ContactLocalDataSource(
      appDatabase: AppDatabase.withDatabase(database),
    );
    remoteDataSource = MockContactRemoteDataSource();
    repository = ContactRepositoryImpl(
      localDataSource: localDataSource,
      remoteDataSource: remoteDataSource,
    );
  });

  tearDown(() async {
    await database.close();
  });

  Map<String, Object?> contactRow({
    String id = 'delete-contact',
    int? serverId = 51,
    String syncStatus = 'synced',
  }) {
    return {
      'id': id,
      'server_id': serverId,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'email': 'ada@example.com',
      'phone': '555-0100',
      'image': null,
      'sync_status': syncStatus,
      'updated_at': 10,
    };
  }

  Future<void> insertQueueEntry({
    required String contactId,
    required String operation,
    int? serverId,
  }) async {
    await database.insert('sync_queue', {
      'id': 'queue-$operation-$contactId',
      'contact_id': contactId,
      'operation': operation,
      'payload': jsonEncode({'serverId': serverId, 'firstName': 'Ada'}),
      'attempts': 0,
      'next_retry_at': null,
      'created_at': 10,
      'last_error': null,
    });
  }

  test(
    'synced contact deletion is local-first and immediately hidden',
    () async {
      await localDataSource.insertContact(contactRow());
      final contact = await repository.getContactByLocalId('delete-contact');

      final deleted = await repository.deleteContact(contact!);

      final stored = await localDataSource.getContactById('delete-contact');
      final queued = await localDataSource.getSyncQueueEntry('delete-contact');
      expect(deleted, isTrue);
      expect(await repository.getContacts(), isEmpty);
      expect(await repository.getContactByLocalId('delete-contact'), isNull);
      expect(stored?['sync_status'], ContactLocalDataSource.deletingStatus);
      expect(queued?['operation'], 'DELETE');
      expect(queued?['attempts'], 0);
      expect(queued?['next_retry_at'], isNull);
      expect(queued?['payload'], contains('"serverId":51'));
      verifyNever(() => remoteDataSource.deleteContact(any()));
    },
  );

  test(
    'deleting a pending CREATE without server ID removes both rows',
    () async {
      await localDataSource.insertContactWithCreateQueue(
        contact: contactRow(serverId: null, syncStatus: 'pending'),
        queue: {
          'id': 'queue-create-never-uploaded',
          'operation': 'CREATE',
          'payload': jsonEncode({'serverId': null, 'firstName': 'Ada'}),
          'created_at': 10,
        },
      );
      final contact = await repository.getContactByLocalId('delete-contact');

      expect(await repository.deleteContact(contact!), isTrue);
      expect(await localDataSource.getContactById('delete-contact'), isNull);
      expect(await database.query('sync_queue'), isEmpty);
      verifyNever(() => remoteDataSource.deleteContact(any()));
    },
  );

  test('pending CREATE with a server ID becomes a queued DELETE', () async {
    await localDataSource.insertContact(contactRow(syncStatus: 'pending'));
    await insertQueueEntry(
      contactId: 'delete-contact',
      operation: 'CREATE',
      serverId: 51,
    );
    final contact = await repository.getContactByLocalId('delete-contact');

    expect(await repository.deleteContact(contact!), isTrue);

    final queues = await database.query('sync_queue');
    final stored = await localDataSource.getContactById('delete-contact');
    expect(queues, hasLength(1));
    expect(queues.single['operation'], 'DELETE');
    expect(queues.single['payload'], contains('"serverId":51'));
    expect(stored?['sync_status'], ContactLocalDataSource.deletingStatus);
    verifyNever(() => remoteDataSource.deleteContact(any()));
  });

  test('pending UPDATE is replaced by a single DELETE operation', () async {
    await localDataSource.insertContact(contactRow(syncStatus: 'pending'));
    await insertQueueEntry(
      contactId: 'delete-contact',
      operation: 'UPDATE',
      serverId: 51,
    );
    final contact = await repository.getContactByLocalId('delete-contact');

    expect(await repository.deleteContact(contact!), isTrue);

    final queues = await database.query('sync_queue');
    expect(queues, hasLength(1));
    expect(queues.single['operation'], 'DELETE');
    expect(queues.single['payload'], contains('"serverId":51'));
    verifyNever(() => remoteDataSource.deleteContact(any()));
  });

  test('refresh does not restore a locally deleted server contact', () async {
    await localDataSource.insertContact(
      contactRow(syncStatus: ContactLocalDataSource.deletingStatus),
    );
    await insertQueueEntry(
      contactId: 'delete-contact',
      operation: 'DELETE',
      serverId: 51,
    );
    when(() => remoteDataSource.getContacts(limit: 10, skip: 0)).thenAnswer(
      (_) async => [
        ContactModel(
          id: 'remote-id',
          serverId: 51,
          firstName: 'Ada',
          syncStatus: 'synced',
          updatedAt: 100,
        ),
      ],
    );

    final refreshed = await repository.refreshContacts();

    expect(refreshed, isEmpty);
    expect(await database.query('contacts'), hasLength(1));
  });

  test(
    'API pagination skips tombstoned contacts but stores normal page results',
    () async {
      await localDataSource.insertContact(contactRow());
      final deleted = await repository.getContactByLocalId('delete-contact');
      await repository.deleteContact(deleted!);
      await localDataSource.insertContact(
        contactRow(id: 'page-one-a', serverId: 70, syncStatus: 'synced')
          ..['first_name'] = 'Avery',
      );
      await localDataSource.insertContact(
        contactRow(id: 'page-one-b', serverId: 71, syncStatus: 'synced')
          ..['first_name'] = 'Bailey',
      );
      when(() => remoteDataSource.getContacts(limit: 2, skip: 2)).thenAnswer(
        (_) async => [
          ContactModel(
            id: 'api-deleted',
            serverId: 51,
            firstName: 'Ada',
            syncStatus: 'synced',
            updatedAt: 100,
          ),
          ContactModel(
            id: 'api-visible',
            serverId: 74,
            firstName: 'Casey',
            syncStatus: 'synced',
            updatedAt: 100,
          ),
        ],
      );

      final page = await repository.refreshContacts(limit: 2, skip: 2);

      expect(page.map((contact) => contact.serverId), [74]);
      final deletedContactRows = await database.query(
        'contacts',
        where: 'server_id = ?',
        whereArgs: [51],
      );
      expect(deletedContactRows, hasLength(1));
      expect(
        deletedContactRows.single['sync_status'],
        ContactLocalDataSource.deletingStatus,
      );
      expect(
        await database.query(
          'contacts',
          where: 'server_id = ?',
          whereArgs: [74],
        ),
        hasLength(1),
      );
      verify(() => remoteDataSource.getContacts(limit: 2, skip: 2)).called(1);
    },
  );

  test(
    'refresh persists remote contacts before returning local results',
    () async {
      final remoteContact = ContactModel(
        id: 'local-remote-1',
        serverId: 42,
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phone: '555-0100',
        image: null,
        syncStatus: 'synced',
        updatedAt: 100,
      );
      when(
        () => remoteDataSource.getContacts(limit: 10, skip: 0),
      ).thenAnswer((_) async => [remoteContact]);

      final refreshedContacts = await repository.refreshContacts();
      final storedContact = await localDataSource.getContactById(
        'local-remote-1',
      );

      expect(refreshedContacts, hasLength(1));
      expect(refreshedContacts.single.id, 'local-remote-1');
      expect(refreshedContacts.single.serverId, 42);
      expect(storedContact?['first_name'], 'Ada');
      expect(storedContact?['server_id'], 42);
    },
  );

  test(
    'refresh returns newly fetched contacts in alphabetical order',
    () async {
      when(() => remoteDataSource.getContacts(limit: 10, skip: 0)).thenAnswer((
        _,
      ) async {
        return [
          ContactModel(
            id: 'local-zoe',
            serverId: 2,
            firstName: 'zoe',
            lastName: 'Able',
            syncStatus: 'synced',
            updatedAt: 1,
          ),
          ContactModel(
            id: 'local-ada',
            serverId: 1,
            firstName: 'Ada',
            lastName: 'Byron',
            syncStatus: 'synced',
            updatedAt: 1,
          ),
        ];
      });

      final contacts = await repository.refreshContacts();

      expect(contacts.map((contact) => contact.firstName), ['Ada', 'zoe']);
    },
  );

  test('offline refresh returns cached SQLite contacts', () async {
    await localDataSource.insertContact({
      'id': 'cached-local-id',
      'server_id': 9,
      'first_name': 'Cached',
      'last_name': 'Contact',
      'email': 'cached@example.com',
      'phone': null,
      'image': null,
      'sync_status': 'synced',
      'updated_at': 10,
    });
    when(
      () => remoteDataSource.getContacts(limit: 10, skip: 0),
    ).thenThrow(const RemoteDataSourceException('Offline'));

    final result = await repository.refreshContacts();

    expect(result, hasLength(1));
    expect(result.single.id, 'cached-local-id');
    expect(result.single.firstName, 'Cached');
  });

  test('searches local SQLite by first, last, full name, and email', () async {
    await localDataSource.insertContact({
      'id': 'ada-local-id',
      'server_id': 42,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'email': 'ada@example.com',
      'phone': null,
      'image': null,
      'sync_status': 'synced',
      'updated_at': 10,
    });

    final firstNameMatches = await repository.searchContacts('Ada');
    final lastNameMatches = await repository.searchContacts('Lovelace');
    final fullNameMatches = await repository.searchContacts('Ada Lovelace');
    final emailMatches = await repository.searchContacts('ada@example.com');
    final emptyMatches = await repository.searchContacts('not found');

    expect(firstNameMatches.single.id, 'ada-local-id');
    expect(lastNameMatches.single.id, 'ada-local-id');
    expect(fullNameMatches.single.id, 'ada-local-id');
    expect(emailMatches.single.id, 'ada-local-id');
    expect(emptyMatches, isEmpty);
    verifyNever(
      () => remoteDataSource.searchContacts('Ada', limit: 50, skip: 0),
    );
    verifyNever(
      () => remoteDataSource.searchContacts(
        'ada@example.com',
        limit: 50,
        skip: 0,
      ),
    );
  });

  test('loads contact details by local ID while offline', () async {
    await localDataSource.insertContact({
      'id': 'offline-local-contact',
      'server_id': 42,
      'first_name': 'Offline',
      'last_name': 'Contact',
      'email': 'offline@example.com',
      'phone': '555-0101',
      'image': null,
      'sync_status': 'pending',
      'updated_at': 10,
    });

    final contact = await repository.getContactByLocalId(
      'offline-local-contact',
    );

    expect(contact?.id, 'offline-local-contact');
    expect(contact?.serverId, 42);
    expect(contact?.firstName, 'Offline');
    expect(contact?.email, 'offline@example.com');
    verifyNever(() => remoteDataSource.getContactById(any()));
  });

  test(
    'offline repository creation persists pending contact and CREATE queue',
    () async {
      final newContact = ContactModel(
        id: '',
        serverId: null,
        firstName: 'Offline',
        lastName: 'Create',
        email: 'offline@example.com',
        phone: null,
        image: null,
        syncStatus: 'pending',
        updatedAt: 10,
      );
      when(
        () => remoteDataSource.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));

      final savedContact = await repository.createContact(newContact);
      final storedContact = await localDataSource.getContactById(
        savedContact.id,
      );
      final queueEntry = await localDataSource.getSyncQueueEntry(
        savedContact.id,
      );

      expect(savedContact.syncStatus, 'pending');
      expect(storedContact?['first_name'], 'Offline');
      expect(storedContact?['server_id'], isNull);
      expect(queueEntry?['operation'], 'CREATE');
      expect(queueEntry?['payload'], contains('offline@example.com'));
      verifyNever(() => remoteDataSource.createContact(any()));
    },
  );

  test(
    'editing a pending CREATE replaces its payload without UPDATE',
    () async {
      when(
        () => remoteDataSource.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));

      final createdContact = await repository.createContact(
        ContactModel(
          id: '',
          firstName: 'Ada',
          lastName: 'Lovelace',
          email: 'ada@example.com',
          syncStatus: 'pending',
          updatedAt: 1,
        ),
      );
      final editedContact = await repository.updateContact(
        createdContact.copyWith(
          firstName: 'Grace',
          lastName: 'Hopper',
          email: 'grace@example.com',
        ),
      );

      final queue = await database.query('sync_queue');
      final queueEntry = await localDataSource.getSyncQueueEntry(
        createdContact.id,
      );
      final payload = jsonDecode(queueEntry!['payload']! as String);

      expect(editedContact.syncStatus, 'pending');
      expect(queue, hasLength(1));
      expect(queueEntry['operation'], 'CREATE');
      expect(payload['firstName'], 'Grace');
      expect(payload['lastName'], 'Hopper');
      expect(payload['email'], 'grace@example.com');
      verifyNever(() => remoteDataSource.updateContact(any(), any()));
    },
  );

  test(
    'editing a server contact creates one UPDATE with its server ID',
    () async {
      await localDataSource.insertContact({
        'id': 'server-contact-local-id',
        'server_id': 42,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': null,
        'sync_status': 'synced',
        'updated_at': 1,
      });
      final existingContact = ContactModel.fromMap(
        (await localDataSource.getContactById('server-contact-local-id'))!,
      );

      final firstEdit = await repository.updateContact(
        existingContact.copyWith(firstName: 'Grace'),
      );
      await repository.updateContact(firstEdit.copyWith(phone: '555-0200'));

      final queue = await database.query('sync_queue');
      final queueEntry = await localDataSource.getSyncQueueEntry(
        existingContact.id,
      );
      final payload = jsonDecode(queueEntry!['payload']! as String);

      expect(firstEdit.syncStatus, 'pending');
      expect(queue, hasLength(1));
      expect(queueEntry['operation'], 'UPDATE');
      expect(payload['serverId'], 42);
      expect(payload['firstName'], 'Grace');
      verifyNever(() => remoteDataSource.updateContact(any(), any()));
    },
  );

  test(
    'clearing nullable fields persists NULL without erasing other fields',
    () async {
      await localDataSource.insertContact({
        'id': 'nullable-contact',
        'server_id': 42,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': 'https://example.com/ada.png',
        'sync_status': 'synced',
        'updated_at': 1,
      });
      final existing = ContactModel.fromMap(
        (await localDataSource.getContactById('nullable-contact'))!,
      );

      final cleared = await repository.updateContact(
        existing.copyWith(email: null, phone: null),
      );
      final afterClear = await localDataSource.getContactById(
        'nullable-contact',
      );
      final clearQueue = await localDataSource.getSyncQueueEntry(
        'nullable-contact',
      );
      final clearPayload = jsonDecode(clearQueue!['payload']! as String);

      expect(cleared.email, isNull);
      expect(cleared.phone, isNull);
      expect(afterClear?['email'], isNull);
      expect(afterClear?['phone'], isNull);
      expect(afterClear?['first_name'], 'Ada');
      expect(afterClear?['last_name'], 'Lovelace');
      expect(afterClear?['image'], 'https://example.com/ada.png');
      expect(clearPayload['email'], isNull);
      expect(clearPayload['phone'], isNull);

      final emailOnlyUpdate = await repository.updateContact(
        cleared.copyWith(email: 'new@example.com'),
      );
      final afterEmailUpdate = await localDataSource.getContactById(
        'nullable-contact',
      );
      expect(emailOnlyUpdate.email, 'new@example.com');
      expect(afterEmailUpdate?['email'], 'new@example.com');
      expect(afterEmailUpdate?['phone'], isNull);
      expect(afterEmailUpdate?['first_name'], 'Ada');
      expect(afterEmailUpdate?['last_name'], 'Lovelace');
      expect(afterEmailUpdate?['image'], 'https://example.com/ada.png');

      final reopenedSource = ContactLocalDataSource(
        appDatabase: AppDatabase.withDatabase(database),
      );
      final reopenedContact = await ContactRepositoryImpl(
        localDataSource: reopenedSource,
        remoteDataSource: remoteDataSource,
      ).getContactByLocalId('nullable-contact');
      expect(reopenedContact?.email, 'new@example.com');
      expect(reopenedContact?.phone, isNull);
    },
  );

  test('refresh does not overwrite a newer local edit', () async {
    final racingLocalDataSource = RacingContactLocalDataSource(
      appDatabase: AppDatabase.withDatabase(database),
    );
    await racingLocalDataSource.insertContact({
      'id': 'refresh-race',
      'server_id': 50,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
      'email': 'ada@example.com',
      'phone': '555-0100',
      'image': null,
      'sync_status': 'synced',
      'updated_at': 100,
    });
    final racingRepository = ContactRepositoryImpl(
      localDataSource: racingLocalDataSource,
      remoteDataSource: remoteDataSource,
    );
    when(() => remoteDataSource.getContacts(limit: 10, skip: 0)).thenAnswer(
      (_) async => [
        ContactModel(
          id: 'remote-id',
          serverId: 50,
          firstName: 'Stale server value',
          lastName: 'Lovelace',
          email: 'stale@example.com',
          phone: '555-0100',
          syncStatus: 'synced',
          updatedAt: 101,
        ),
      ],
    );
    racingLocalDataSource.raceNextUpdate = true;

    await racingRepository.refreshContacts();

    final current = await racingLocalDataSource.getContactById('refresh-race');
    expect(current?['first_name'], 'New local value');
    expect(current?['email'], 'new-local@example.com');
    expect(current?['sync_status'], 'pending');
  });

  test(
    'refresh ignores unversioned server data for an existing contact',
    () async {
      await localDataSource.insertContact({
        'id': 'locally-updated',
        'server_id': 51,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'new-local@example.com',
        'phone': null,
        'image': null,
        'sync_status': 'synced',
        'updated_at': 200,
      });
      when(() => remoteDataSource.getContacts(limit: 10, skip: 0)).thenAnswer(
        (_) async => [
          ContactModel(
            id: 'remote-contact',
            serverId: 51,
            firstName: 'Ada',
            lastName: 'Lovelace',
            email: 'stale@example.com',
            phone: '555-0100',
            syncStatus: 'synced',
            updatedAt: 0,
          ),
        ],
      );

      await repository.refreshContacts();

      final current = await localDataSource.getContactById('locally-updated');
      expect(current?['email'], 'new-local@example.com');
      expect(current?['phone'], isNull);
    },
  );
}
