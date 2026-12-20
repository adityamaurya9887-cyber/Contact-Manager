import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/datasources/local/contact_local_data_source.dart';
import '../../data/datasources/remote/contact_remote_data_source.dart';
import '../../data/models/contact_model.dart';
import '../network/dio_client.dart';

class SyncEngine {
  SyncEngine({
    ContactLocalDataSource? localDataSource,
    ContactRemoteDataSource? remoteDataSource,
    DateTime Function()? now,
  }) : _localDataSource = localDataSource ?? ContactLocalDataSource(),
       _remoteDataSource = remoteDataSource ?? ContactRemoteDataSource(),
       _now = now ?? DateTime.now;

  static const int initialBackoffSeconds = 30;
  static const int maximumBackoffSeconds = 60 * 60;

  final ContactLocalDataSource _localDataSource;
  final ContactRemoteDataSource _remoteDataSource;
  final DateTime Function() _now;

  bool _isRunning = false;
  bool _rerunRequested = false;
  Future<void>? _processing;

  bool get isRunning => _isRunning;

  Future<void> processQueue() {
    final currentProcessing = _processing;
    if (currentProcessing != null) {
      _rerunRequested = true;
      return currentProcessing;
    }

    late final Future<void> processing;
    processing = _processQueue().whenComplete(() {
      if (identical(_processing, processing)) {
        _processing = null;
      }
    });
    _processing = processing;
    return processing;
  }

  Future<void> _processQueue() async {
    _isRunning = true;
    debugPrint('[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] processQueue started');
    try {
      do {
        _rerunRequested = false;
        final entries = await _localDataSource.getPendingQueueEntries(
          now: _now().millisecondsSinceEpoch,
        );
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Queue entries found '
          'count=${entries.length} entries=${entries.map((entry) => {'contact_id': entry['contact_id'], 'operation': entry['operation'], 'attempts': entry['attempts'], 'next_retry_at': entry['next_retry_at']}).toList()}',
        );

        for (final entry in entries) {
          final queueId = entry['id'];
          if (queueId is! String) {
            debugPrint(
              '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Entry skipped: '
              'queue ID is invalid entry=$entry',
            );
            continue;
          }

          try {
            debugPrint(
              '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Selecting operation '
              'contactId=${entry['contact_id']} operation=${entry['operation']} '
              'queueId=$queueId attempts=${entry['attempts']} '
              'nextRetryAt=${entry['next_retry_at']}',
            );
            await _processEntry(entry);
          } catch (error, stackTrace) {
            final currentAttempts = _readAttempts(entry['attempts']);
            final nextAttempts = currentAttempts + 1;
            final nextRetryAt = _now()
                .add(backoffDuration(nextAttempts))
                .millisecondsSinceEpoch;
            final updatedRows = await _localDataSource.updateQueueRetry(
              queueId: queueId,
              attempts: nextAttempts,
              nextRetryAt: nextRetryAt,
              lastError: _readError(error),
            );
            debugPrint(
              '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Operation failed '
              'contactId=${entry['contact_id']} operation=${entry['operation']} '
              'queueId=$queueId attempts=$nextAttempts '
              'nextRetryAt=$nextRetryAt retryRowUpdated=$updatedRows '
              'error=$error\n$stackTrace',
            );
          }
        }
      } while (_rerunRequested);
    } finally {
      _isRunning = false;
      debugPrint('[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] processQueue finished');
    }
  }

  static Duration backoffDuration(int attempts) {
    if (attempts <= 1) {
      return const Duration(seconds: initialBackoffSeconds);
    }

    var backoffSeconds = initialBackoffSeconds;
    for (var attempt = 2; attempt <= attempts; attempt++) {
      backoffSeconds *= 2;
      if (backoffSeconds >= maximumBackoffSeconds) {
        backoffSeconds = maximumBackoffSeconds;
        break;
      }
    }
    return Duration(seconds: backoffSeconds);
  }

  int _readAttempts(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return 0;
  }

  Future<void> _processEntry(Map<String, Object?> entry) async {
    final operation = entry['operation'];
    final contactId = entry['contact_id'];
    final queueId = entry['id'];

    if (operation is! String || contactId is! String || queueId is! String) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Entry skipped: malformed '
        'operation/contactId/queueId entry=$entry',
      );
      throw const FormatException('Invalid sync queue entry.');
    }

    final payload = _decodePayload(entry['payload']);
    final localRow = await _localDataSource.getContactById(contactId);
    if (localRow == null) {
      if (operation == 'DELETE') {
        await _localDataSource.removeQueueEntry(queueId);
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] DELETE queue removed: '
          'local contact missing contactId=$contactId queueId=$queueId',
        );
        return;
      }
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Entry failed: local contact '
        'missing contactId=$contactId operation=$operation',
      );
      throw const FormatException('The queued local contact is missing.');
    }

    final localContact = ContactModel.fromMap(localRow);
    final contact = _applyPayload(localContact, payload);
    final expectedUpdatedAt = localContact.updatedAt;

    switch (operation) {
      case 'CREATE':
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Processing CREATE '
          'contactId=$contactId queueId=$queueId serverId=${contact.serverId}',
        );
        await _processCreate(
          contact,
          queueId: queueId,
          expectedUpdatedAt: expectedUpdatedAt,
        );
      case 'UPDATE':
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Processing UPDATE '
          'contactId=$contactId queueId=$queueId serverId=${contact.serverId}',
        );
        await _processUpdate(
          contact,
          queueId: queueId,
          expectedUpdatedAt: expectedUpdatedAt,
        );
      case 'DELETE':
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Processing DELETE '
          'contactId=$contactId queueId=$queueId serverId=${contact.serverId}',
        );
        await _processDelete(contact);
      default:
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] Entry skipped: unsupported '
          'operation=$operation contactId=$contactId queueId=$queueId',
        );
        throw FormatException('Unsupported sync operation: $operation');
    }
  }

  Future<void> _processCreate(
    ContactModel contact, {
    required String queueId,
    required int expectedUpdatedAt,
  }) async {
    final created = await _remoteDataSource.createContact(contact);
    if (created.serverId == null) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] CREATE response missing '
        'server ID localId=${contact.id} queueId=$queueId',
      );
      throw const FormatException(
        'CREATE succeeded but the server returned no server ID.',
      );
    }
    final completed = await _localDataSource.completeCreateQueueEntry(
      localId: contact.id,
      queueId: queueId,
      expectedUpdatedAt: expectedUpdatedAt,
      serverId: created.serverId!,
      syncedAt: _now().millisecondsSinceEpoch,
    );
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] CREATE completion '
      'localId=${contact.id} serverId=${created.serverId} '
      'markedSynced=$completed',
    );
  }

  Future<void> _processUpdate(
    ContactModel contact, {
    required String queueId,
    required int expectedUpdatedAt,
  }) async {
    final serverId = contact.serverId;
    if (serverId == null) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] UPDATE skipped: missing '
        'server ID localId=${contact.id} queueId=$queueId',
      );
      throw const FormatException('An UPDATE queue entry has no server ID.');
    }

    await _remoteDataSource.updateContact(serverId, contact);
    final completed = await _localDataSource.completeUpdateQueueEntry(
      localId: contact.id,
      queueId: queueId,
      expectedUpdatedAt: expectedUpdatedAt,
      syncedAt: _now().millisecondsSinceEpoch,
    );
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] UPDATE completion '
      'localId=${contact.id} serverId=$serverId queueId=$queueId '
      'markedSynced=$completed',
    );
  }

  Future<void> _processDelete(ContactModel contact) async {
    final serverId = contact.serverId;
    if (serverId == null) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] DELETE skipped: missing '
        'server ID localId=${contact.id}',
      );
      throw const FormatException('A DELETE queue entry has no server ID.');
    }

    await _remoteDataSource.deleteContact(serverId);
    await _localDataSource.deleteContactAndQueue(contact.id);
    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][SyncEngine] DELETE completion succeeded '
      'localId=${contact.id} serverId=$serverId queueRemoved=true',
    );
  }

  Map<String, dynamic> _decodePayload(Object? payload) {
    if (payload is! String) {
      throw const FormatException('Invalid sync queue payload.');
    }

    final decoded = jsonDecode(payload);
    if (decoded is! Map) {
      throw const FormatException('Invalid sync queue payload.');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  ContactModel _applyPayload(
    ContactModel localContact,
    Map<String, dynamic> payload,
  ) {
    final serverId = _nullableInt(payload['serverId']);
    var contact = localContact.copyWith(
      serverId: serverId ?? localContact.serverId,
    );

    if (payload.containsKey('firstName')) {
      contact = contact.copyWith(
        firstName:
            _nullableString(payload['firstName']) ?? localContact.firstName,
      );
    }
    if (payload.containsKey('lastName')) {
      contact = contact.copyWith(lastName: payload['lastName']);
    }
    if (payload.containsKey('email')) {
      contact = contact.copyWith(email: payload['email']);
    }
    if (payload.containsKey('phone')) {
      contact = contact.copyWith(phone: payload['phone']);
    }
    if (payload.containsKey('image')) {
      contact = contact.copyWith(image: payload['image']);
    }
    return contact;
  }

  int? _nullableInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  String? _nullableString(Object? value) {
    return value is String ? value : null;
  }

  String _readError(Object error) {
    if (error is RemoteDataSourceException) {
      return error.message;
    }
    if (error is FormatException) {
      return error.message;
    }
    return error.toString();
  }
}
