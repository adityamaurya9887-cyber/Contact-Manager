import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/data/datasources/local/contact_local_data_source.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';
import 'package:contact_manager/data/repositories/contact_repository_impl.dart';

class MockContactLocalDataSource extends Mock
    implements ContactLocalDataSource {}

class MockContactRemoteDataSource extends Mock
    implements ContactRemoteDataSource {}

void main() {
  late MockContactLocalDataSource local;
  late MockContactRemoteDataSource remote;
  late ContactRepositoryImpl repository;

  setUpAll(() {
    registerFallbackValue(
      ContactModel(
        id: 'fallback',
        serverId: null,
        firstName: 'Fallback',
        syncStatus: 'synced',
        updatedAt: 0,
      ),
    );
  });

  setUp(() {
    local = MockContactLocalDataSource();
    remote = MockContactRemoteDataSource();
    repository = ContactRepositoryImpl(
      localDataSource: local,
      remoteDataSource: remote,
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
      syncStatus: 'synced',
      updatedAt: 123,
    );
  }

  test(
    'offline create saves contact and CREATE queue in local SQLite',
    () async {
      when(
        () => local.insertContactWithCreateQueue(
          contact: any(named: 'contact'),
          queue: any(named: 'queue'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => remote.createContact(any()),
      ).thenThrow(const RemoteDataSourceException('Offline'));

      final result = await repository.createContact(contact());

      expect(result.syncStatus, 'pending');
      verify(
        () => local.insertContactWithCreateQueue(
          contact: any(named: 'contact'),
          queue: any(named: 'queue'),
        ),
      ).called(1);
    },
  );

  test('offline create edit updates CREATE payload, not UPDATE', () async {
    when(
      () => local.getSyncQueueEntry('local-1'),
    ).thenAnswer((_) async => {'operation': 'CREATE', 'payload': '{}'});
    when(
      () => local.updateContactAndQueue(
        localId: any(named: 'localId'),
        changes: any(named: 'changes'),
        queue: any(named: 'queue'),
      ),
    ).thenAnswer((_) async {});

    final result = await repository.updateContact(
      contact(firstName: 'Edited', serverId: null),
    );

    expect(result.syncStatus, 'pending');
    verify(
      () => local.updateContactAndQueue(
        localId: 'local-1',
        changes: any(named: 'changes'),
        queue: any(named: 'queue'),
      ),
    ).called(1);
    verifyNever(() => remote.updateContact(any(), any()));
  });

  test(
    'delete queues local deletion without making a remote request',
    () async {
      when(
        () => local.queueContactDeletion(
          localId: any(named: 'localId'),
          queue: any(named: 'queue'),
        ),
      ).thenAnswer((_) async => true);

      final deleted = await repository.deleteContact(contact(serverId: 7));

      expect(deleted, isTrue);
      final captured =
          verify(
                () => local.queueContactDeletion(
                  localId: 'local-1',
                  queue: captureAny(named: 'queue'),
                ),
              ).captured.single
              as Map<String, Object?>;
      expect(captured['operation'], 'DELETE');
      verifyNever(() => remote.deleteContact(any()));
    },
  );

  test('refresh leaves pending local contact unchanged', () async {
    final pending = contact(
      serverId: 7,
      firstName: 'Local edit',
    ).copyWith(syncStatus: 'pending');
    final remoteContact = contact(serverId: 7, firstName: 'Server value');

    when(
      () => remote.getContacts(limit: 10, skip: 0),
    ).thenAnswer((_) async => [remoteContact]);
    when(() => local.getDeletedServerIds()).thenAnswer((_) async => {});
    when(
      () => local.getAllContacts(
        limit: 2147483647,
        offset: 0,
        includeDeleting: true,
      ),
    ).thenAnswer((_) async => [pending.toMap()]);
    when(
      () => local.getAllContacts(limit: 10, offset: 0),
    ).thenAnswer((_) async => [pending.toMap()]);
    when(() => local.updateContact(any(), any())).thenAnswer((_) async => 1);

    final result = await repository.refreshContacts();

    expect(result.first.firstName, 'Local edit');
    verifyNever(() => local.updateContact(any(), any()));
  });
}
