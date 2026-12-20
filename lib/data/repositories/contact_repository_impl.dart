import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/dio_client.dart';
import '../../domain/repositories/contact_repository.dart';
import '../datasources/local/contact_local_data_source.dart';
import '../datasources/remote/contact_remote_data_source.dart';
import '../models/contact_model.dart';

class ContactRepositoryImpl implements ContactRepository {
  ContactRepositoryImpl({
    ContactLocalDataSource? localDataSource,
    ContactRemoteDataSource? remoteDataSource,
  }) : _localDataSource = localDataSource ?? ContactLocalDataSource(),
       _remoteDataSource = remoteDataSource ?? ContactRemoteDataSource();

  static final Uuid _uuid = Uuid();
  static const int _allContactsLimit = 2147483647;

  final ContactLocalDataSource _localDataSource;
  final ContactRemoteDataSource _remoteDataSource;

  @override
  Future<List<ContactModel>> getContacts({
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _localDataSource.getAllContacts(
      limit: limit,
      offset: offset,
    );
    return rows.map(ContactModel.fromMap).toList();
  }

  @override
  Future<List<ContactModel>> searchContacts(
    String query, {
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _localDataSource.searchContacts(
      query,
      limit: limit,
      offset: offset,
    );
    return rows.map(ContactModel.fromMap).toList();
  }

  @override
  Future<List<ContactModel>> searchContactsByPhone(
    String phone, {
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _localDataSource.searchContactsByPhone(
      phone,
      limit: limit,
      offset: offset,
    );
    return rows.map(ContactModel.fromMap).toList();
  }

  @override
  Future<ContactModel?> getContactByLocalId(String localId) async {
    final row = await _localDataSource.getContactById(localId);
    if (row == null) {
      return null;
    }

    final contact = ContactModel.fromMap(row);
    return contact.syncStatus == ContactLocalDataSource.deletingStatus
        ? null
        : contact;
  }

  @override
  Future<ContactModel> createContact(ContactModel contact) async {
    final pendingContact = contact.copyWith(
      id: contact.id.isEmpty ? _uuid.v4() : contact.id,
      syncStatus: 'pending',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    await _localDataSource.insertContactWithCreateQueue(
      contact: pendingContact.toMap(),
      queue: _syncQueueEntry(
        operation: 'CREATE',
        payload: pendingContact,
        serverId: null,
      ),
    );
    return pendingContact;
  }

  @override
  Future<ContactModel> updateContact(ContactModel contact) async {
    final pendingContact = contact.copyWith(
      syncStatus: 'pending',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][Repository] Edit queue decision '
      'localId=${pendingContact.id} serverId=${pendingContact.serverId}',
    );
    final existingQueue = await _localDataSource.getSyncQueueEntry(
      pendingContact.id,
    );
    final queuedOperation = existingQueue?['operation'] as String?;
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][Repository] Existing queue '
      'localId=${pendingContact.id} operation=$queuedOperation',
    );
    Map<String, Object?>? queue;

    if (queuedOperation == 'CREATE' || pendingContact.serverId == null) {
      queue = _syncQueueEntry(
        operation: 'CREATE',
        payload: pendingContact,
        serverId: null,
      );
    } else if (pendingContact.serverId != null) {
      queue = _syncQueueEntry(
        operation: 'UPDATE',
        payload: pendingContact,
        serverId: pendingContact.serverId,
      );
    }
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][Repository] Queue operation selected '
      'localId=${pendingContact.id} operation=${queue?['operation'] ?? 'none'}',
    );

    await _localDataSource.updateContactAndQueue(
      localId: pendingContact.id,
      changes: pendingContact.toMap()..remove('id'),
      queue: queue,
    );
    return pendingContact;
  }

  @override
  Future<bool> deleteContact(ContactModel contact) async {
    final deleteQueue = _syncQueueEntry(
      operation: 'DELETE',
      payload: contact,
      serverId: contact.serverId,
    );
    return _localDataSource.queueContactDeletion(
      localId: contact.id,
      queue: deleteQueue,
    );
  }

  @override
  Future<List<ContactModel>> refreshContacts({
    int limit = 10,
    int skip = 0,
  }) async {
    try {
      final remoteContacts = await _remoteDataSource.getContacts(
        limit: limit,
        skip: skip,
      );
      final deletedServerIds = await _localDataSource.getDeletedServerIds();
      final visibleRemoteContacts = remoteContacts
          .where(
            (contact) =>
                contact.serverId == null ||
                !deletedServerIds.contains(contact.serverId),
          )
          .toList(growable: false);
      await _saveRemoteContacts(visibleRemoteContacts);
    } on RemoteDataSourceException {
      // SQLite remains available when the remote source is offline.
    }

    final localRows = await _localDataSource.getAllContacts(
      limit: limit,
      offset: skip,
    );
    return localRows.map(ContactModel.fromMap).toList();
  }

  @override
  Future<List<String>> getSearchHistory() {
    return _localDataSource.getSearchHistory();
  }

  @override
  Future<void> addSearchHistory(String query) {
    return _localDataSource.addSearchHistory(query);
  }

  @override
  Future<void> clearSearchHistory() {
    return _localDataSource.clearSearchHistory();
  }

  Future<void> _saveRemoteContacts(List<ContactModel> remoteContacts) async {
    final localRows = await _localDataSource.getAllContacts(
      limit: _allContactsLimit,
      includeDeleting: true,
    );
    final localContacts = localRows
        .map(ContactModel.fromMap)
        .toList(growable: false);

    for (final remoteContact in remoteContacts) {
      final existingContact = _findByServerId(
        localContacts,
        remoteContact.serverId,
      );

      if (existingContact != null) {
        final localId = existingContact.id;
        if (_hasPendingLocalChanges(existingContact)) {
          continue;
        }
        // Unversioned or older server data must not replace the SQLite value.
        if (remoteContact.updatedAt <= existingContact.updatedAt) {
          continue;
        }
        await _localDataSource.updateContactIfUnchanged(
          localId: localId,
          expectedUpdatedAt: existingContact.updatedAt,
          changes:
              remoteContact
                  .copyWith(
                    id: localId,
                    syncStatus: 'synced',
                    updatedAt: DateTime.now().millisecondsSinceEpoch,
                  )
                  .toMap()
                ..remove('id'),
        );
      } else {
        await _localDataSource.insertContactIfNotDeleted(
          remoteContact
              .copyWith(
                id: remoteContact.id.isEmpty ? _uuid.v4() : remoteContact.id,
                syncStatus: 'synced',
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              )
              .toMap(),
        );
      }
    }
  }

  ContactModel? _findByServerId(List<ContactModel> contacts, int? serverId) {
    if (serverId == null) {
      return null;
    }

    for (final contact in contacts) {
      if (contact.serverId == serverId) {
        return contact;
      }
    }
    return null;
  }

  Map<String, Object?> _syncQueueEntry({
    required String operation,
    required ContactModel payload,
    required int? serverId,
  }) {
    final payloadJson = jsonEncode({
      'serverId': serverId,
      'firstName': payload.firstName,
      'lastName': payload.lastName,
      'email': payload.email,
      'phone': payload.phone,
      'image': payload.image,
    });

    return {
      'id': _uuid.v4(),
      'operation': operation,
      'payload': payloadJson,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    };
  }

  bool _hasPendingLocalChanges(ContactModel contact) {
    return contact.syncStatus == 'pending' ||
        contact.syncStatus == 'failed' ||
        contact.syncStatus == ContactLocalDataSource.deletingStatus;
  }
}
