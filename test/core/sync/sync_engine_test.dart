import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:contact_manager/core/sync/sync_engine.dart';
import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';

class MockContactLocalDataSource extends Mock
    implements ContactLocalDataSource {}

class MockContactRemoteDataSource extends Mock
    implements ContactRemoteDataSource {}

void main() {
  late MockContactLocalDataSource local;
  late MockContactRemoteDataSource remote;
  late SyncEngine engine;

  setUpAll(() {
    registerFallbackValue(
      ContactModel(
        id: 'fallback',
        serverId: null,
        firstName: 'Fallback',
        syncStatus: 'pending',
        updatedAt: 0,
      ),
    );
  });

  setUp(() {
    local = MockContactLocalDataSource();
    remote = MockContactRemoteDataSource();
    engine = SyncEngine(
      localDataSource: local,
      remoteDataSource: remote,
      now: () => DateTime.fromMillisecondsSinceEpoch(1000),
    );
  });

  ContactModel contact({
    String id = 'local-1',
    int? serverId,
    String firstName = 'Ada',
  }) {
    return ContactModel(
      id: id,
      serverId: serverId,
      firstName: firstName,
      lastName: 'Lovelace',
      email: 'ada@example.com',
      phone: '123',
      image: null,
      syncStatus: 'pending',
      updatedAt: 1000,
    );
  }

  Map<String, Object?> queueEntry({
    required String operation,
    required String payload,
  }) {
    return {
      'id': 'queue-1',
      'contact_id': 'local-1',
      'operation': operation,
      'payload': payload,
      'attempts': 0,
      'created_at': 100,
      'next_retry_at': null,
      'last_error': null,
    };
  }

  test('uses exponential backoff and caps at one hour', () {
    expect(SyncEngine.backoffDuration(1), const Duration(seconds: 30));
    expect(SyncEngine.backoffDuration(2), const Duration(seconds: 60));
    expect(SyncEngine.backoffDuration(3), const Duration(seconds: 120));
    expect(SyncEngine.backoffDuration(8), const Duration(minutes: 60));
  });

  test(
    'processes CREATE, saves server ID, marks synced and removes queue',
    () async {
      when(
        () => local.getPendingQueueEntries(now: any(named: 'now')),
      ).thenAnswer(
        (_) async => [
          queueEntry(
            operation: 'CREATE',
            payload:
                '{"firstName":"Ada","lastName":"Lovelace","serverId":null}',
          ),
        ],
      );
      when(
        () => local.getContactById('local-1'),
      ).thenAnswer((_) async => contact().toMap());
      when(
        () => remote.createContact(any()),
      ).thenAnswer((_) async => contact(serverId: 101));
      when(
        () => local.completeCreateQueueEntry(
          localId: any(named: 'localId'),
          queueId: any(named: 'queueId'),
          expectedUpdatedAt: any(named: 'expectedUpdatedAt'),
          serverId: any(named: 'serverId'),
          syncedAt: any(named: 'syncedAt'),
        ),
      ).thenAnswer((_) async => true);

      await engine.processQueue();

      verify(() => remote.createContact(any())).called(1);
      verify(
        () => local.completeCreateQueueEntry(
          localId: 'local-1',
          queueId: 'queue-1',
          expectedUpdatedAt: 1000,
          serverId: 101,
          syncedAt: 1000,
        ),
      ).called(1);
    },
  );

  test('processes UPDATE using the server ID and marks synced', () async {
    when(() => local.getPendingQueueEntries(now: any(named: 'now'))).thenAnswer(
      (_) async => [
        queueEntry(
          operation: 'UPDATE',
          payload: '{"firstName":"Ada","lastName":"Byron","serverId":7}',
        ),
      ],
    );
    when(
      () => local.getContactById('local-1'),
    ).thenAnswer((_) async => contact(serverId: 7).toMap());
    when(
      () => remote.updateContact(7, any()),
    ).thenAnswer((_) async => contact(serverId: 7, firstName: 'Ada'));
    when(
      () => local.completeUpdateQueueEntry(
        localId: any(named: 'localId'),
        queueId: any(named: 'queueId'),
        expectedUpdatedAt: any(named: 'expectedUpdatedAt'),
        syncedAt: any(named: 'syncedAt'),
      ),
    ).thenAnswer((_) async => true);

    await engine.processQueue();

    verify(() => remote.updateContact(7, any())).called(1);
    verify(
      () => local.completeUpdateQueueEntry(
        localId: 'local-1',
        queueId: 'queue-1',
        expectedUpdatedAt: 1000,
        syncedAt: 1000,
      ),
    ).called(1);
  });

  test(
    'processes DELETE remotely and removes local contact and queue',
    () async {
      when(
        () => local.getPendingQueueEntries(now: any(named: 'now')),
      ).thenAnswer(
        (_) async => [
          queueEntry(operation: 'DELETE', payload: '{"serverId":7}'),
        ],
      );
      when(
        () => local.getContactById('local-1'),
      ).thenAnswer((_) async => contact(serverId: 7).toMap());
      when(() => remote.deleteContact(7)).thenAnswer((_) async => true);
      when(
        () => local.deleteContactAndQueue('local-1'),
      ).thenAnswer((_) async {});

      await engine.processQueue();

      verify(() => remote.deleteContact(7)).called(1);
      verify(() => local.deleteContactAndQueue('local-1')).called(1);
    },
  );

  test(
    'failure updates retry metadata and never removes queue entry',
    () async {
      when(
        () => local.getPendingQueueEntries(now: any(named: 'now')),
      ).thenAnswer(
        (_) async => [
          queueEntry(
            operation: 'CREATE',
            payload: '{"firstName":"Ada","serverId":null}',
          ),
        ],
      );
      when(
        () => local.getContactById('local-1'),
      ).thenAnswer((_) async => contact().toMap());
      when(
        () => remote.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));
      when(
        () => local.updateQueueRetry(
          queueId: any(named: 'queueId'),
          attempts: any(named: 'attempts'),
          nextRetryAt: any(named: 'nextRetryAt'),
          lastError: any(named: 'lastError'),
        ),
      ).thenAnswer((_) async => 1);

      await engine.processQueue();

      verify(
        () => local.updateQueueRetry(
          queueId: 'queue-1',
          attempts: 1,
          nextRetryAt: any(named: 'nextRetryAt'),
          lastError: 'Offline',
        ),
      ).called(1);
      verifyNever(() => local.removeQueueEntry(any()));
    },
  );

  test('failed UPDATE stays queued with exponential retry metadata', () async {
    when(() => local.getPendingQueueEntries(now: any(named: 'now'))).thenAnswer(
      (_) async => [
        queueEntry(
          operation: 'UPDATE',
          payload: '{"firstName":"Ada","lastName":"Byron","serverId":7}',
        ),
      ],
    );
    when(
      () => local.getContactById('local-1'),
    ).thenAnswer((_) async => contact(serverId: 7).toMap());
    when(() => remote.updateContact(7, any())).thenThrow(
      const RemoteDataSourceException('Server error', statusCode: 500),
    );
    when(
      () => local.updateQueueRetry(
        queueId: any(named: 'queueId'),
        attempts: any(named: 'attempts'),
        nextRetryAt: any(named: 'nextRetryAt'),
        lastError: any(named: 'lastError'),
      ),
    ).thenAnswer((_) async => 1);

    await engine.processQueue();

    verify(
      () => local.updateQueueRetry(
        queueId: 'queue-1',
        attempts: 1,
        nextRetryAt: 31000,
        lastError: 'Server error',
      ),
    ).called(1);
    verifyNever(
      () => local.completeUpdateQueueEntry(
        localId: any(named: 'localId'),
        queueId: any(named: 'queueId'),
        expectedUpdatedAt: any(named: 'expectedUpdatedAt'),
        syncedAt: any(named: 'syncedAt'),
      ),
    );
    verify(() => remote.updateContact(7, any())).called(1);
  });

  test('failed DELETE stays queued with exponential retry metadata', () async {
    when(() => local.getPendingQueueEntries(now: any(named: 'now'))).thenAnswer(
      (_) async => [queueEntry(operation: 'DELETE', payload: '{"serverId":7}')],
    );
    when(
      () => local.getContactById('local-1'),
    ).thenAnswer((_) async => contact(serverId: 7).toMap());
    when(
      () => remote.deleteContact(7),
    ).thenThrow(const RemoteDataSourceException('Server unavailable'));
    when(
      () => local.updateQueueRetry(
        queueId: any(named: 'queueId'),
        attempts: any(named: 'attempts'),
        nextRetryAt: any(named: 'nextRetryAt'),
        lastError: any(named: 'lastError'),
      ),
    ).thenAnswer((_) async => 1);

    await engine.processQueue();

    verify(
      () => local.updateQueueRetry(
        queueId: 'queue-1',
        attempts: 1,
        nextRetryAt: 31000,
        lastError: 'Server unavailable',
      ),
    ).called(1);
    verifyNever(() => local.deleteContactAndQueue(any()));
    verify(() => remote.deleteContact(7)).called(1);
  });

  test('overlapping processQueue calls run only once', () async {
    final completer = Completer<List<Map<String, Object?>>>();
    when(
      () => local.getPendingQueueEntries(now: any(named: 'now')),
    ).thenAnswer((_) => completer.future);

    final first = engine.processQueue();
    final second = engine.processQueue();
    completer.complete([]);

    await Future.wait([first, second]);

    verify(
      () => local.getPendingQueueEntries(now: any(named: 'now')),
    ).called(2);
  });
}
