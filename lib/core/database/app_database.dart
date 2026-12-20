import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._internal({String? databasePath}) : _databasePath = databasePath;

  AppDatabase.withDatabase(Database database)
    : _database = Future<Database>.value(database),
      _databasePath = null;

  static final AppDatabase instance = AppDatabase._internal();

  AppDatabase.forPath(String databasePath)
    : this._internal(databasePath: databasePath);

  static const String _databaseName = 'contacts_manager.db';
  static const int _databaseVersion = 3;

  final String? _databasePath;
  Future<Database>? _database;

  Future<Database> get database async {
    final existingDatabase = _database;
    if (existingDatabase != null) {
      return existingDatabase;
    }

    final openingDatabase = _openDatabase();
    _database = openingDatabase;

    try {
      return await openingDatabase;
    } on Object {
      _database = null;
      rethrow;
    }
  }

  Future<Database> _openDatabase() async {
    final databasePath =
        _databasePath ?? path.join(await getDatabasesPath(), _databaseName);

    return openDatabase(
      databasePath,
      version: _databaseVersion,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (database, version) async {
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

        await _createSearchHistoryTable(database);
        await _createDeletedContactsTable(database);
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createSearchHistoryTable(database);
        }
        if (oldVersion < 3) {
          await _createDeletedContactsTable(database);
        }
      },
    );
  }

  Future<void> _createSearchHistoryTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS search_history (
        query TEXT NOT NULL COLLATE NOCASE PRIMARY KEY,
        searched_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _createDeletedContactsTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS deleted_contacts (
        server_id INTEGER PRIMARY KEY NOT NULL,
        deleted_at INTEGER NOT NULL
      )
    ''');
  }
}
