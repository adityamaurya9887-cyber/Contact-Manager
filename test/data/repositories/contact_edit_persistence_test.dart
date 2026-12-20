import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart' as path;

import 'package:contact_manager/core/database/app_database.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/repositories/contact_repository_impl.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('cleared fields persist after reopening the SQLite database', () async {
    final directory = await Directory.systemTemp.createTemp(
      'contacts-edit-persistence-',
    );
    final databasePath = path.join(directory.path, 'contacts.db');
    Database? database;
    Database? reopenedDatabase;

    try {
      database = await databaseFactoryFfi.openDatabase(databasePath);
      await _createSchema(database);
      final localDataSource = ContactLocalDataSource(
        appDatabase: AppDatabase.withDatabase(database),
      );
      final repository = ContactRepositoryImpl(
        localDataSource: localDataSource,
      );
      await localDataSource.insertContact({
        'id': 'persisted-contact',
        'server_id': 42,
        'first_name': 'Ada',
        'last_name': 'Lovelace',
        'email': 'ada@example.com',
        'phone': '555-0100',
        'image': null,
        'sync_status': 'synced',
        'updated_at': 1,
      });

      final contact = await repository.getContactByLocalId('persisted-contact');
      await repository.updateContact(
        contact!.copyWith(email: null, phone: null),
      );
      await database.close();
      database = null;

      reopenedDatabase = await databaseFactoryFfi.openDatabase(databasePath);
      final reopenedRepository = ContactRepositoryImpl(
        localDataSource: ContactLocalDataSource(
          appDatabase: AppDatabase.withDatabase(reopenedDatabase),
        ),
      );
      final reopenedContact = await reopenedRepository.getContactByLocalId(
        'persisted-contact',
      );

      expect(reopenedContact?.email, isNull);
      expect(reopenedContact?.phone, isNull);
      expect(reopenedContact?.firstName, 'Ada');
      expect(reopenedContact?.serverId, 42);
    } finally {
      await database?.close();
      await reopenedDatabase?.close();
      await directory.delete(recursive: true);
    }
  });
}

Future<void> _createSchema(Database database) async {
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
    CREATE TABLE deleted_contacts (
      server_id INTEGER PRIMARY KEY NOT NULL,
      deleted_at INTEGER NOT NULL
    )
  ''');
}
