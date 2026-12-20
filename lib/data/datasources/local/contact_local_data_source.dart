import 'dart:convert';

import 'package:contact_manager/core/database/app_database.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class ContactLocalDataSource {
  ContactLocalDataSource({AppDatabase? appDatabase})
    : _appDatabase = appDatabase ?? AppDatabase.instance;

  static const int _defaultPageSize = 50;
  static const String deletingStatus = 'deleting';

  static const Set<String> _contactColumns = {
    'id',
    'server_id',
    'first_name',
    'last_name',
    'email',
    'phone',
    'image',
    'sync_status',
    'updated_at',
  };

  final AppDatabase _appDatabase;
  static final Uuid _uuid = Uuid();

  Future<int> insertContact(Map<String, Object?> contact) async {
    final values = _validatedContactValues(contact);
    final database = await _appDatabase.database;
    return database.insert('contacts', values);
  }

  Future<bool> insertContactIfNotDeleted(Map<String, Object?> contact) async {
    final values = _validatedContactValues(contact);
    final serverId = values['server_id'];
    final database = await _appDatabase.database;
    return database.transaction((transaction) async {
      if (serverId is int) {
        final tombstones = await transaction.query(
          'deleted_contacts',
          columns: ['server_id'],
          where: 'server_id = ?',
          whereArgs: [serverId],
          limit: 1,
        );
        if (tombstones.isNotEmpty) {
          return false;
        }
      }

      await transaction.insert('contacts', values);
      return true;
    });
  }

  Future<Set<int>> getDeletedServerIds() async {
    final database = await _appDatabase.database;
    final rows = await database.query(
      'deleted_contacts',
      columns: ['server_id'],
    );
    return rows.map((row) => row['server_id']! as int).toSet();
  }

  Future<List<Map<String, Object?>>> getAllContacts({
    int limit = _defaultPageSize,
    int offset = 0,
    bool includeDeleting = false,
  }) async {
    _validatePagination(limit: limit, offset: offset);

    final database = await _appDatabase.database;
    return database.query(
      'contacts',
      where: includeDeleting ? null : 'sync_status != ?',
      whereArgs: includeDeleting ? null : [deletingStatus],
      orderBy:
          "LOWER(first_name) COLLATE NOCASE ASC, "
          "LOWER(COALESCE(last_name, '')) COLLATE NOCASE ASC, id ASC",
      limit: limit,
      offset: offset,
    );
  }

  Future<Map<String, Object?>?> getContactById(String localId) async {
    final database = await _appDatabase.database;
    final contacts = await database.query(
      'contacts',
      where: 'id = ?',
      whereArgs: [localId],
      limit: 1,
    );

    return contacts.isEmpty ? null : contacts.first;
  }

  Future<int> updateContact(
    String localId,
    Map<String, Object?> changes,
  ) async {
    final values = _validatedContactValues(changes, allowId: false);
    if (values.isEmpty) {
      throw ArgumentError.value(
        changes,
        'changes',
        'Must contain a field to update.',
      );
    }

    final database = await _appDatabase.database;
    return database.update(
      'contacts',
      values,
      where: 'id = ?',
      whereArgs: [localId],
    );
  }

  Future<int> updateContactIfUnchanged({
    required String localId,
    required int expectedUpdatedAt,
    required Map<String, Object?> changes,
  }) async {
    final values = _validatedContactValues(changes, allowId: false);
    if (values.isEmpty) {
      throw ArgumentError.value(
        changes,
        'changes',
        'Must contain a field to update.',
      );
    }

    final database = await _appDatabase.database;
    return database.update(
      'contacts',
      values,
      where: '''
        id = ?
        AND updated_at = ?
        AND sync_status = 'synced'
        AND NOT EXISTS (
          SELECT 1 FROM sync_queue WHERE sync_queue.contact_id = contacts.id
        )
        AND NOT EXISTS (
          SELECT 1 FROM deleted_contacts
          WHERE deleted_contacts.server_id = contacts.server_id
        )
      ''',
      whereArgs: [localId, expectedUpdatedAt],
    );
  }

  Future<int> deleteContact(String localId) async {
    final database = await _appDatabase.database;
    return database.delete('contacts', where: 'id = ?', whereArgs: [localId]);
  }

  Future<Map<String, Object?>?> getSyncQueueEntry(String localId) async {
    final database = await _appDatabase.database;
    final entries = await database.query(
      'sync_queue',
      where: 'contact_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    return entries.isEmpty ? null : entries.first;
  }

  Future<List<Map<String, Object?>>> getPendingQueueEntries({int? now}) async {
    final database = await _appDatabase.database;
    final dueAt = now ?? DateTime.now().millisecondsSinceEpoch;
    final deferredEntries = await database.query(
      'sync_queue',
      columns: ['contact_id', 'operation', 'attempts', 'next_retry_at'],
      where: 'next_retry_at > ?',
      whereArgs: [dueAt],
      orderBy: 'created_at ASC',
    );
    if (deferredEntries.isNotEmpty) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SQLite] Queue entries deferred by retry '
        'time now=$dueAt entries=$deferredEntries',
      );
    }

    return database.query(
      'sync_queue',
      where: 'next_retry_at IS NULL OR next_retry_at <= ?',
      whereArgs: [dueAt],
      orderBy: 'created_at ASC',
    );
  }

  Future<int> updateQueueRetry({
    required String queueId,
    required int attempts,
    required int nextRetryAt,
    required String lastError,
  }) async {
    if (attempts < 1) {
      throw ArgumentError.value(
        attempts,
        'attempts',
        'Must be greater than zero.',
      );
    }

    final database = await _appDatabase.database;
    return database.update(
      'sync_queue',
      {
        'attempts': attempts,
        'next_retry_at': nextRetryAt,
        'last_error': lastError,
      },
      where: 'id = ?',
      whereArgs: [queueId],
    );
  }

  Future<int> removeQueueEntry(String queueId) async {
    final database = await _appDatabase.database;
    return database.delete('sync_queue', where: 'id = ?', whereArgs: [queueId]);
  }

  Future<void> addSearchHistory(String query) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      return;
    }

    final database = await _appDatabase.database;
    await database.insert('search_history', {
      'query': normalizedQuery,
      'searched_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<String>> getSearchHistory() async {
    final database = await _appDatabase.database;
    final rows = await database.query(
      'search_history',
      columns: ['query'],
      orderBy: 'searched_at DESC, query COLLATE NOCASE ASC',
    );
    return rows.map((row) => row['query']! as String).toList();
  }

  Future<void> clearSearchHistory() async {
    final database = await _appDatabase.database;
    await database.delete('search_history');
  }

  Future<void> insertContactWithCreateQueue({
    required Map<String, Object?> contact,
    required Map<String, Object?> queue,
  }) async {
    final database = await _appDatabase.database;
    await database.transaction((transaction) async {
      await transaction.insert('contacts', _validatedContactValues(contact));
      await _replaceSyncQueueEntry(
        transaction,
        contactId: contact['id']! as String,
        queue: queue,
      );
    });
  }

  Future<void> updateContactAndQueue({
    required String localId,
    required Map<String, Object?> changes,
    required Map<String, Object?>? queue,
  }) async {
    final database = await _appDatabase.database;
    final values = _validatedContactValues(changes, allowId: false);
    await database.transaction((transaction) async {
      await transaction.update(
        'contacts',
        values,
        where: 'id = ?',
        whereArgs: [localId],
      );
      if (queue == null) {
        await transaction.delete(
          'sync_queue',
          where: 'contact_id = ?',
          whereArgs: [localId],
        );
      } else {
        await _replaceSyncQueueEntry(
          transaction,
          contactId: localId,
          queue: queue,
        );
      }
      final rows = await transaction.query(
        'sync_queue',
        columns: [
          'contact_id',
          'operation',
          'attempts',
          'next_retry_at',
          'created_at',
        ],
        where: 'contact_id = ?',
        whereArgs: [localId],
        orderBy: 'created_at ASC',
      );
      final contactRows = await transaction.query(
        'contacts',
        columns: ['id', 'server_id', 'sync_status'],
        where: 'id = ?',
        whereArgs: [localId],
        limit: 1,
      );
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SQLite] Queue rows after edit '
        'localId=$localId contact=${contactRows.isEmpty ? null : contactRows.single} '
        'rows=$rows',
      );
    });
  }

  Future<bool> completeCreateQueueEntry({
    required String localId,
    required String queueId,
    required int expectedUpdatedAt,
    required int serverId,
    required int syncedAt,
  }) async {
    final database = await _appDatabase.database;
    return database.transaction((transaction) async {
      final contacts = await transaction.query(
        'contacts',
        where: 'id = ?',
        whereArgs: [localId],
        limit: 1,
      );
      if (contacts.isEmpty) {
        return false;
      }

      final queues = await transaction.query(
        'sync_queue',
        where: 'contact_id = ?',
        whereArgs: [localId],
        limit: 1,
      );
      if (queues.isEmpty) {
        return false;
      }

      final contact = contacts.single;
      final queue = queues.single;
      final queueUnchanged = queue['id'] == queueId;
      final contactUnchanged = contact['updated_at'] == expectedUpdatedAt;
      if (queueUnchanged && contactUnchanged) {
        await transaction.update(
          'contacts',
          {
            'server_id': serverId,
            'sync_status': 'synced',
            'updated_at': syncedAt,
          },
          where: 'id = ?',
          whereArgs: [localId],
        );
        await transaction.delete(
          'sync_queue',
          where: 'id = ?',
          whereArgs: [queueId],
        );
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SQLite] CREATE completion succeeded '
          'localId=$localId queueId=$queueId serverId=$serverId '
          'markedSynced=true queueRemoved=true',
        );
        return true;
      }

      final operation = queue['operation'];
      if (operation != 'CREATE' &&
          operation != 'UPDATE' &&
          operation != 'DELETE') {
        return false;
      }

      final latestContact = {...contact, 'server_id': serverId};
      await transaction.update(
        'contacts',
        {'server_id': serverId, 'sync_status': 'pending'},
        where: 'id = ?',
        whereArgs: [localId],
      );

      final payload = _queuePayload(latestContact);
      await transaction.update(
        'sync_queue',
        {
          'operation': operation == 'CREATE' ? 'UPDATE' : operation,
          'payload': jsonEncode(payload),
          'attempts': 0,
          'next_retry_at': null,
          'created_at': syncedAt,
          'last_error': null,
        },
        where: 'id = ?',
        whereArgs: [queue['id']],
      );
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SQLite] CREATE completion raced with edit '
        'localId=$localId queueId=$queueId '
        'currentOperation=$operation markedSynced=false queueRemoved=false '
        'serverIdSaved=$serverId',
      );
      return false;
    });
  }

  Future<bool> completeUpdateQueueEntry({
    required String localId,
    required String queueId,
    required int expectedUpdatedAt,
    required int syncedAt,
  }) async {
    final database = await _appDatabase.database;
    return database.transaction((transaction) async {
      final rows = await transaction.query(
        'contacts',
        where: 'id = ? AND updated_at = ?',
        whereArgs: [localId, expectedUpdatedAt],
        limit: 1,
      );
      if (rows.isEmpty) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SQLite] UPDATE completion rejected: '
          'contact changed or missing localId=$localId queueId=$queueId',
        );
        return false;
      }

      final queueRows = await transaction.query(
        'sync_queue',
        where: 'id = ? AND contact_id = ?',
        whereArgs: [queueId, localId],
        limit: 1,
      );
      if (queueRows.isEmpty) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SQLite] UPDATE completion rejected: '
          'queue entry changed or missing localId=$localId queueId=$queueId',
        );
        return false;
      }

      await transaction.update(
        'contacts',
        {'sync_status': 'synced', 'updated_at': syncedAt},
        where: 'id = ? AND updated_at = ?',
        whereArgs: [localId, expectedUpdatedAt],
      );
      await transaction.delete(
        'sync_queue',
        where: 'id = ?',
        whereArgs: [queueId],
      );
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SQLite] UPDATE completion succeeded '
        'localId=$localId queueId=$queueId markedSynced=true '
        'queueRemoved=true',
      );
      return true;
    });
  }

  Future<void> deleteContactAndQueue(String localId) async {
    final database = await _appDatabase.database;
    await database.transaction((transaction) async {
      await transaction.delete(
        'sync_queue',
        where: 'contact_id = ?',
        whereArgs: [localId],
      );
      await transaction.delete(
        'contacts',
        where: 'id = ?',
        whereArgs: [localId],
      );
    });
  }

  Future<bool> queueContactDeletion({
    required String localId,
    required Map<String, Object?> queue,
  }) async {
    final database = await _appDatabase.database;
    return database.transaction((transaction) async {
      final contacts = await transaction.query(
        'contacts',
        where: 'id = ?',
        whereArgs: [localId],
        limit: 1,
      );
      if (contacts.isEmpty) {
        return false;
      }

      final contact = contacts.single;
      final serverId = contact['server_id'];
      final existingQueues = await transaction.query(
        'sync_queue',
        where: 'contact_id = ?',
        whereArgs: [localId],
        limit: 1,
      );

      if (serverId == null) {
        await transaction.delete(
          'sync_queue',
          where: 'contact_id = ?',
          whereArgs: [localId],
        );
        await transaction.delete(
          'contacts',
          where: 'id = ?',
          whereArgs: [localId],
        );
        return true;
      }

      await transaction.insert('deleted_contacts', {
        'server_id': serverId,
        'deleted_at':
            queue['created_at'] ?? DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      final existingQueue = existingQueues.isEmpty
          ? null
          : existingQueues.single;
      if (existingQueue?['operation'] != 'DELETE') {
        final queueWithCurrentContact = {
          ...queue,
          'payload': jsonEncode(_queuePayload(contact)),
        };
        await _replaceSyncQueueEntry(
          transaction,
          contactId: localId,
          queue: queueWithCurrentContact,
        );
      }

      await transaction.update(
        'contacts',
        {
          'sync_status': deletingStatus,
          'updated_at':
              queue['created_at'] ?? DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [localId],
      );
      return true;
    });
  }

  Future<void> _replaceSyncQueueEntry(
    Transaction transaction, {
    required String contactId,
    required Map<String, Object?> queue,
  }) async {
    await transaction.delete(
      'sync_queue',
      where: 'contact_id = ?',
      whereArgs: [contactId],
    );
    await transaction.insert('sync_queue', {
      'id': queue['id'] ?? _uuid.v4(),
      'contact_id': contactId,
      'operation': queue['operation'],
      'payload': queue['payload'],
      'attempts': 0,
      'next_retry_at': null,
      'created_at': queue['created_at'],
      'last_error': null,
    });
  }

  Map<String, Object?> _queuePayload(Map<String, Object?> contact) {
    return {
      'serverId': contact['server_id'],
      'firstName': contact['first_name'],
      'lastName': contact['last_name'],
      'email': contact['email'],
      'phone': contact['phone'],
      'image': contact['image'],
    };
  }

  static const String _normalizedPhoneSql =
      "REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(COALESCE(phone, ''), ' ', ''), '-', ''), '(', ''), ')', ''), '.', '')";

  Future<List<Map<String, Object?>>> searchContacts(
    String query, {
    int limit = _defaultPageSize,
    int offset = 0,
  }) async {
    _validatePagination(limit: limit, offset: offset);

    final searchTerm = query.trim();
    if (searchTerm.isEmpty) {
      return [];
    }

    final escapedQuery = _escapeLikeValue(searchTerm);
    final searchPattern = '%$escapedQuery%';
    final normalizedPhone = _normalizePhoneForSearch(searchTerm);
    final phonePattern = '%${_escapeLikeValue(normalizedPhone)}%';
    final database = await _appDatabase.database;

    final isPhoneLike =
        normalizedPhone.isNotEmpty &&
        RegExp(r'^[+*#0-9]+$').hasMatch(normalizedPhone);
    if (isPhoneLike) {
      return database.query(
        'contacts',
        where:
            'sync_status != ? '
            'AND ('
            "LOWER(first_name) LIKE LOWER(?) ESCAPE '\\' "
            "OR LOWER(last_name) LIKE LOWER(?) ESCAPE '\\' "
            "OR LOWER(email) LIKE LOWER(?) ESCAPE '\\' "
            "OR LOWER(first_name || ' ' || COALESCE(last_name, '')) LIKE LOWER(?) ESCAPE '\\' "
            "OR (phone IS NOT NULL AND $_normalizedPhoneSql LIKE ? ESCAPE '\\')"
            ')',
        whereArgs: [
          deletingStatus,
          searchPattern,
          searchPattern,
          searchPattern,
          searchPattern,
          phonePattern,
        ],
        orderBy:
            "LOWER(first_name) COLLATE NOCASE ASC, "
            "LOWER(COALESCE(last_name, '')) COLLATE NOCASE ASC, id ASC",
        limit: limit,
        offset: offset,
      );
    }

    return database.query(
      'contacts',
      where: r'''
        sync_status != ?
        AND (
          LOWER(first_name) LIKE LOWER(?) ESCAPE '\'
          OR LOWER(last_name) LIKE LOWER(?) ESCAPE '\'
          OR LOWER(email) LIKE LOWER(?) ESCAPE '\'
          OR LOWER(first_name || ' ' || COALESCE(last_name, ''))
            LIKE LOWER(?) ESCAPE '\'
        )
      ''',
      whereArgs: [
        deletingStatus,
        searchPattern,
        searchPattern,
        searchPattern,
        searchPattern,
      ],
      orderBy:
          "LOWER(first_name) COLLATE NOCASE ASC, "
          "LOWER(COALESCE(last_name, '')) COLLATE NOCASE ASC, id ASC",
      limit: limit,
      offset: offset,
    );
  }

  Future<List<Map<String, Object?>>> searchContactsByPhone(
    String phoneQuery, {
    int limit = _defaultPageSize,
    int offset = 0,
  }) async {
    _validatePagination(limit: limit, offset: offset);

    final normalizedPhone = _normalizePhoneForSearch(phoneQuery);
    if (normalizedPhone.isEmpty) {
      return [];
    }

    final pattern = '%${_escapeLikeValue(normalizedPhone)}%';
    final database = await _appDatabase.database;
    return database.query(
      'contacts',
      where:
          'sync_status != ? AND phone IS NOT NULL AND '
          "$_normalizedPhoneSql LIKE ? ESCAPE '\\'",
      whereArgs: [deletingStatus, pattern],
      orderBy:
          "LOWER(first_name) COLLATE NOCASE ASC, "
          "LOWER(COALESCE(last_name, '')) COLLATE NOCASE ASC, id ASC",
      limit: limit,
      offset: offset,
    );
  }

  String _normalizePhoneForSearch(String value) {
    return value.trim().replaceAll(RegExp(r'[\s().-]'), '');
  }

  Map<String, Object?> _validatedContactValues(
    Map<String, Object?> values, {
    bool allowId = true,
  }) {
    final invalidColumns = values.keys
        .where(
          (column) =>
              !_contactColumns.contains(column) || (!allowId && column == 'id'),
        )
        .toList();

    if (invalidColumns.isNotEmpty) {
      throw ArgumentError.value(
        invalidColumns,
        'values',
        'Contains unsupported contact columns.',
      );
    }

    return Map<String, Object?>.from(values);
  }

  String _escapeLikeValue(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  void _validatePagination({required int limit, required int offset}) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative.');
    }
  }
}
