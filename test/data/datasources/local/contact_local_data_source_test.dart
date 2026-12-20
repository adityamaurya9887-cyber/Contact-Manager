import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:contact_manager/core/database/app_database.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';

void main() {
  late Database database;
  late ContactLocalDataSource localDataSource;

  setUpAll(() {
    sqfliteFfiInit();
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
  });

  tearDown(() async {
    await database.close();
  });

  Map<String, Object?> contact({
    String id = 'local-1',
    int? serverId,
    String firstName = 'Ada',
    String lastName = 'Lovelace',
  }) {
    return {
      'id': id,
      'server_id': serverId,
      'first_name': firstName,
      'last_name': lastName,
      'email': 'ada@example.com',
      'phone': '123',
      'image': null,
      'sync_status': 'pending',
      'updated_at': 123,
    };
  }

  Map<String, Object?> queueEntry({
    required String operation,
    required Map<String, Object?> payload,
  }) {
    return {
      'id': '${operation.toLowerCase()}-1',
      'operation': operation,
      'payload': jsonEncode(payload),
      'created_at': 123,
    };
  }

  test(
    'offline CREATE then EDIT keeps one CREATE with latest payload',
    () async {
      final latestContact = contact(firstName: 'Grace');
      latestContact.remove('id');

      await localDataSource.insertContactWithCreateQueue(
        contact: contact(firstName: 'Ada'),
        queue: queueEntry(
          operation: 'CREATE',
          payload: {'firstName': 'Ada', 'serverId': null},
        ),
      );

      await localDataSource.updateContactAndQueue(
        localId: 'local-1',
        changes: latestContact,
        queue: queueEntry(
          operation: 'CREATE',
          payload: {'firstName': 'Grace', 'serverId': null},
        ),
      );

      final contacts = await database.query('contacts');
      final queue = await database.query('sync_queue');

      expect(contacts, hasLength(1));
      expect(queue, hasLength(1));
      expect(queue.first['operation'], 'CREATE');
      expect(queue.first['payload'], contains('Grace'));
      expect(queue.first['payload'], isNot(contains('Ada')));
    },
  );

  test('offline CREATE then DELETE removes contact and queue entry', () async {
    await localDataSource.insertContactWithCreateQueue(
      contact: contact(),
      queue: queueEntry(
        operation: 'CREATE',
        payload: {'firstName': 'Ada', 'serverId': null},
      ),
    );

    await localDataSource.deleteContactAndQueue('local-1');

    expect(await database.query('contacts'), isEmpty);
    expect(await database.query('sync_queue'), isEmpty);
  });

  test(
    'server-backed deletion marks a hidden tombstone and queues one DELETE',
    () async {
      await localDataSource.insertContact(contact(serverId: 7));

      final deleted = await localDataSource.queueContactDeletion(
        localId: 'local-1',
        queue: queueEntry(operation: 'DELETE', payload: {'serverId': 7}),
      );

      final contactRows = await database.query('contacts');
      final queueRows = await database.query('sync_queue');
      expect(deleted, isTrue);
      expect(contactRows.single['sync_status'], 'deleting');
      expect(await localDataSource.getAllContacts(), isEmpty);
      expect(
        await localDataSource.getAllContacts(includeDeleting: true),
        hasLength(1),
      );
      expect(queueRows, hasLength(1));
      expect(queueRows.single['operation'], 'DELETE');
      expect(queueRows.single['attempts'], 0);
      expect(queueRows.single['next_retry_at'], isNull);
      expect(queueRows.single['payload'], contains('"serverId":7'));
      expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'deleting a never-uploaded CREATE removes it and its queue transactionally',
    () async {
      await localDataSource.insertContactWithCreateQueue(
        contact: contact(),
        queue: queueEntry(
          operation: 'CREATE',
          payload: {'firstName': 'Ada', 'serverId': null},
        ),
      );

      final deleted = await localDataSource.queueContactDeletion(
        localId: 'local-1',
        queue: queueEntry(operation: 'DELETE', payload: {'serverId': null}),
      );

      expect(deleted, isTrue);
      expect(await database.query('contacts'), isEmpty);
      expect(await database.query('sync_queue'), isEmpty);
      expect(await database.query('deleted_contacts'), isEmpty);
    },
  );

  test('repeated deletion keeps the existing DELETE retry metadata', () async {
    await localDataSource.insertContact(contact(serverId: 7));
    await localDataSource.queueContactDeletion(
      localId: 'local-1',
      queue: queueEntry(operation: 'DELETE', payload: {'serverId': 7}),
    );
    final existing = await localDataSource.getSyncQueueEntry('local-1');
    await localDataSource.updateQueueRetry(
      queueId: existing!['id']! as String,
      attempts: 2,
      nextRetryAt: 1000,
      lastError: 'Offline',
    );

    await localDataSource.queueContactDeletion(
      localId: 'local-1',
      queue: queueEntry(operation: 'DELETE', payload: {'serverId': 7}),
    );

    final queueRows = await database.query('sync_queue');
    expect(queueRows, hasLength(1));
    expect(queueRows.single['attempts'], 2);
    expect(queueRows.single['next_retry_at'], 1000);
    expect(queueRows.single['last_error'], 'Offline');
  });

  test(
    'existing server contact EDIT then DELETE keeps one DELETE with server ID',
    () async {
      await localDataSource.insertContact(
        contact(serverId: 7, firstName: 'Ada'),
      );
      final updatedContact = contact(serverId: 7, firstName: 'Ada Byron');
      updatedContact.remove('id');

      await localDataSource.updateContactAndQueue(
        localId: 'local-1',
        changes: updatedContact,
        queue: queueEntry(
          operation: 'UPDATE',
          payload: {'firstName': 'Ada Byron', 'serverId': 7},
        ),
      );

      await localDataSource.updateContactAndQueue(
        localId: 'local-1',
        changes: updatedContact,
        queue: queueEntry(
          operation: 'DELETE',
          payload: {'firstName': 'Ada Byron', 'serverId': 7},
        ),
      );

      final queue = await database.query('sync_queue');

      expect(queue, hasLength(1));
      expect(queue.first['operation'], 'DELETE');
      expect(queue.first['payload'], contains('"serverId":7'));
    },
  );

  test('transaction rolls back contact when queue insert fails', () async {
    await expectLater(
      localDataSource.insertContactWithCreateQueue(
        contact: contact(),
        queue: {
          'id': 'invalid-queue',
          'operation': null,
          'payload': null,
          'created_at': 123,
        },
      ),
      throwsA(isA<Object>()),
    );

    expect(await database.query('contacts'), isEmpty);
    expect(await database.query('sync_queue'), isEmpty);
  });

  test(
    'pending queue fetch excludes future retries and sorts oldest first',
    () async {
      await database.insert('contacts', contact());
      await database.insert('contacts', contact(id: 'local-2'));

      await database.insert('sync_queue', {
        'id': 'queue-1',
        'contact_id': 'local-1',
        'operation': 'CREATE',
        'payload': '{}',
        'attempts': 0,
        'next_retry_at': null,
        'created_at': 200,
        'last_error': null,
      });
      await database.insert('sync_queue', {
        'id': 'queue-2',
        'contact_id': 'local-2',
        'operation': 'UPDATE',
        'payload': '{}',
        'attempts': 1,
        'next_retry_at': 1000,
        'created_at': 100,
        'last_error': 'Offline',
      });

      final entries = await localDataSource.getPendingQueueEntries(now: 500);

      expect(entries, hasLength(1));
      expect(entries.first['id'], 'queue-1');
    },
  );

  test('queue retry update and successful removal persist correctly', () async {
    await database.insert('contacts', contact());
    await database.insert('sync_queue', {
      'id': 'queue-1',
      'contact_id': 'local-1',
      'operation': 'CREATE',
      'payload': '{}',
      'attempts': 0,
      'next_retry_at': null,
      'created_at': 100,
      'last_error': null,
    });

    await localDataSource.updateQueueRetry(
      queueId: 'queue-1',
      attempts: 2,
      nextRetryAt: 1000,
      lastError: 'Network timeout',
    );

    var entry = await localDataSource.getSyncQueueEntry('local-1');
    expect(entry!['attempts'], 2);
    expect(entry['next_retry_at'], 1000);
    expect(entry['last_error'], 'Network timeout');

    await localDataSource.removeQueueEntry('queue-1');
    entry = await localDataSource.getSyncQueueEntry('local-1');
    expect(entry, isNull);
  });

  test(
    'contacts are sorted by first name then last name across pages',
    () async {
      await localDataSource.insertContact(contact(id: 'z', firstName: 'zoe'));
      await localDataSource.insertContact(
        contact(id: 'ada-z', firstName: 'ada', lastName: 'Zimmer'),
      );
      await localDataSource.insertContact(
        contact(id: 'ada-a', firstName: 'Ada', lastName: 'Byron'),
      );
      await localDataSource.insertContact(contact(id: 'b', firstName: 'Bea'));

      final firstPage = await localDataSource.getAllContacts(limit: 2);
      final secondPage = await localDataSource.getAllContacts(
        limit: 2,
        offset: 2,
      );

      expect([...firstPage, ...secondPage].map((row) => row['id']), [
        'ada-a',
        'ada-z',
        'b',
        'z',
      ]);
    },
  );

  test(
    'search history persists, deduplicates case-insensitively and clears',
    () async {
      await localDataSource.addSearchHistory('  Ada  ');
      await localDataSource.addSearchHistory('ada');
      await localDataSource.addSearchHistory('Grace');
      await localDataSource.addSearchHistory(' ');

      final reopenedDataSource = ContactLocalDataSource(
        appDatabase: AppDatabase.withDatabase(database),
      );
      final history = await reopenedDataSource.getSearchHistory();
      expect(history, hasLength(2));
      expect(history, containsAll(['Grace', 'ada']));

      await reopenedDataSource.clearSearchHistory();
      expect(await localDataSource.getSearchHistory(), isEmpty);
    },
  );
}
