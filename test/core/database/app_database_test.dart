import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:contact_manager/core/database/app_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'upgrades version 2 databases with persistent delete tombstones',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'contacts-db-migration-',
      );
      final databasePath = path.join(directory.path, 'contacts.db');
      Database? legacyDatabase;
      Database? migratedDatabase;

      try {
        legacyDatabase = await databaseFactoryFfi.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(
            version: 2,
            onCreate: (database, version) async {
              await database.execute('CREATE TABLE legacy_v2 (id INTEGER)');
            },
          ),
        );
        await legacyDatabase.close();
        legacyDatabase = null;

        migratedDatabase = await AppDatabase.forPath(databasePath).database;

        final tables = await migratedDatabase.query(
          'sqlite_master',
          columns: ['name'],
          where: "type = 'table' AND name = 'deleted_contacts'",
        );
        final version = await migratedDatabase.rawQuery('PRAGMA user_version');
        expect(tables, hasLength(1));
        expect(version.single['user_version'], 3);
      } finally {
        await legacyDatabase?.close();
        await migratedDatabase?.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
