import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:contact_manager/core/network/dio_client.dart';
import 'package:contact_manager/data/datasources/remote/contact_remote_data_source.dart';
import 'package:contact_manager/data/models/contact_model.dart';

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio dio;
  late DioClient dioClient;
  late ContactRemoteDataSource dataSource;

  setUp(() {
    dio = MockDio();
    dioClient = DioClient(dio: dio);
    dataSource = ContactRemoteDataSource(dioClient: dioClient);
  });

  ContactModel contact({
    String id = 'local-contact-id',
    int? serverId = 7,
    String firstName = 'Ada',
  }) {
    return ContactModel(
      id: id,
      serverId: serverId,
      firstName: firstName,
      lastName: 'Lovelace',
      email: 'ada@example.com',
      phone: '123456',
      image: 'https://example.com/ada.png',
      syncStatus: 'synced',
      updatedAt: 123,
    );
  }

  Response<dynamic> successfulResponse(dynamic data) {
    return Response<dynamic>(
      data: data,
      statusCode: 200,
      requestOptions: RequestOptions(path: '/users'),
    );
  }

  group('ContactRemoteDataSource', () {
    test('fetches contacts successfully with pagination', () async {
      when(
        () => dio.get('/users', queryParameters: any(named: 'queryParameters')),
      ).thenAnswer(
        (_) async => successfulResponse({
          'users': [
            {
              'id': 1,
              'firstName': 'Emily',
              'lastName': 'Johnson',
              'email': 'emily@example.com',
              'phone': '111',
              'image': 'https://example.com/emily.png',
            },
          ],
          'total': 1,
          'skip': 10,
          'limit': 5,
        }),
      );

      final result = await dataSource.getContacts(limit: 5, skip: 10);

      expect(result, hasLength(1));
      expect(result.first.id, isNotEmpty);
      expect(result.first.serverId, 1);
      expect(result.first.firstName, 'Emily');
      verify(
        () => dio.get('/users', queryParameters: {'limit': 5, 'skip': 10}),
      ).called(1);
    });

    test('searches contacts successfully', () async {
      when(
        () => dio.get(
          '/users/search',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => successfulResponse({
          'users': [
            {'id': 2, 'firstName': 'Michael', 'email': 'michael@example.com'},
          ],
          'total': 1,
          'skip': 0,
          'limit': 10,
        }),
      );

      final result = await dataSource.searchContacts(
        '  michael  ',
        limit: 10,
        skip: 0,
      );

      expect(result, hasLength(1));
      expect(result.first.serverId, 2);
      expect(result.first.firstName, 'Michael');
      verify(
        () => dio.get(
          '/users/search',
          queryParameters: {'q': 'michael', 'limit': 10, 'skip': 0},
        ),
      ).called(1);
    });

    test('fetches a contact by server ID', () async {
      when(() => dio.get('/users/7')).thenAnswer(
        (_) async => successfulResponse({
          'id': 7,
          'firstName': 'Ada',
          'lastName': 'Lovelace',
          'email': 'ada@example.com',
        }),
      );

      final result = await dataSource.getContactById(7);

      expect(result.serverId, 7);
      expect(result.firstName, 'Ada');
      expect(result.lastName, 'Lovelace');
      verify(() => dio.get('/users/7')).called(1);
    });

    test('creates a contact successfully', () async {
      final localContact = contact();

      when(() => dio.post('/users/add', data: any(named: 'data'))).thenAnswer(
        (_) async => successfulResponse({
          'id': 101,
          'firstName': 'Ada',
          'lastName': 'Lovelace',
          'email': 'ada@example.com',
          'phone': '123456',
          'image': 'https://example.com/ada.png',
        }),
      );

      final result = await dataSource.createContact(localContact);

      expect(result.id, 'local-contact-id');
      expect(result.serverId, 101);
      expect(result.firstName, 'Ada');
      verify(
        () => dio.post(
          '/users/add',
          data: {
            'firstName': 'Ada',
            'lastName': 'Lovelace',
            'email': 'ada@example.com',
            'phone': '123456',
            'image': 'https://example.com/ada.png',
          },
        ),
      ).called(1);
    });

    test('updates a contact successfully', () async {
      final localContact = contact();

      when(() => dio.put('/users/7', data: any(named: 'data'))).thenAnswer(
        (_) async => successfulResponse({
          'id': 7,
          'firstName': 'Ada',
          'lastName': 'Byron',
          'email': 'ada@example.com',
        }),
      );

      final result = await dataSource.updateContact(7, localContact);

      expect(result.id, 'local-contact-id');
      expect(result.serverId, 7);
      expect(result.lastName, 'Byron');
      verify(() => dio.put('/users/7', data: any(named: 'data'))).called(1);
    });

    test('sends explicit null values when clearing optional fields', () async {
      final clearedContact = contact().copyWith(
        email: null,
        phone: null,
        image: null,
      );
      when(() => dio.put('/users/7', data: any(named: 'data'))).thenAnswer(
        (_) async => successfulResponse({
          'id': 7,
          'firstName': 'Ada',
          'lastName': 'Lovelace',
          'email': null,
          'phone': null,
        }),
      );

      await dataSource.updateContact(7, clearedContact);

      verify(
        () => dio.put(
          '/users/7',
          data: {
            'firstName': 'Ada',
            'lastName': 'Lovelace',
            'email': null,
            'phone': null,
            'image': null,
          },
        ),
      ).called(1);
    });

    test('deletes a contact successfully', () async {
      when(() => dio.delete('/users/7')).thenAnswer(
        (_) async => successfulResponse({
          'id': 7,
          'isDeleted': true,
          'deletedOn': '2026-12-18',
        }),
      );

      final result = await dataSource.deleteContact(7);

      expect(result, isTrue);
      verify(() => dio.delete('/users/7')).called(1);
    });

    test('uses Unknown for a missing firstName', () async {
      when(() => dio.get('/users/8')).thenAnswer(
        (_) async =>
            successfulResponse({'id': 8, 'email': 'unknown@example.com'}),
      );

      final result = await dataSource.getContactById(8);

      expect(result.firstName, 'Unknown');
      expect(result.serverId, 8);
      expect(result.id, isNotEmpty);
    });

    test('maps malformed API responses to RemoteDataSourceException', () async {
      when(() => dio.get('/users/9')).thenAnswer(
        (_) async => successfulResponse(['not', 'a', 'contact', 'map']),
      );

      expect(
        () => dataSource.getContactById(9),
        throwsA(
          isA<RemoteDataSourceException>().having(
            (error) => error.message,
            'message',
            contains('Invalid contact response'),
          ),
        ),
      );
    });

    test('handles timeout network errors', () async {
      when(() => dio.get('/users/10')).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/users/10'),
          type: DioExceptionType.receiveTimeout,
        ),
      );

      expect(
        () => dataSource.getContactById(10),
        throwsA(
          isA<RemoteDataSourceException>().having(
            (error) => error.message,
            'message',
            contains('took too long'),
          ),
        ),
      );
    });

    test('handles connection network errors', () async {
      when(() => dio.get('/users/11')).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/users/11'),
          type: DioExceptionType.connectionError,
        ),
      );

      expect(
        () => dataSource.getContactById(11),
        throwsA(
          isA<RemoteDataSourceException>().having(
            (error) => error.message,
            'message',
            contains('Unable to connect'),
          ),
        ),
      );
    });

    test('rejects invalid pagination values', () async {
      expect(() => dataSource.getContacts(limit: 0), throwsArgumentError);
      expect(() => dataSource.getContacts(skip: -1), throwsArgumentError);
      expect(
        () => dataSource.searchContacts('Ada', limit: -1),
        throwsArgumentError,
      );
    });

    test('rejects invalid server IDs', () async {
      expect(() => dataSource.getContactById(0), throwsArgumentError);
      expect(
        () => dataSource.updateContact(-1, contact()),
        throwsArgumentError,
      );
      expect(() => dataSource.deleteContact(0), throwsArgumentError);
    });

    test(
      'updateContact treats DummyJSON non-persistent user 404 as synced',
      () async {
        final requestOptions = RequestOptions(
          baseUrl: 'https://dummyjson.com',
          path: '/users/209',
        );
        when(() => dio.put('/users/209', data: any(named: 'data'))).thenThrow(
          DioException(
            requestOptions: requestOptions,
            response: Response<dynamic>(
              requestOptions: requestOptions,
              statusCode: 404,
              data: {'message': "User with id '209' not found"},
            ),
            type: DioExceptionType.badResponse,
          ),
        );

        final updated = await dataSource.updateContact(
          209,
          contact(serverId: 209, firstName: 'Grace'),
        );

        expect(updated.id, 'local-contact-id');
        expect(updated.serverId, 209);
        expect(updated.firstName, 'Grace');
        expect(updated.syncStatus, 'synced');
      },
    );

    test(
      'updateContact still throws for non-DummyJSON 404 responses',
      () async {
        final requestOptions = RequestOptions(
          baseUrl: 'https://api.example.com',
          path: '/users/209',
        );
        when(() => dio.put('/users/209', data: any(named: 'data'))).thenThrow(
          DioException(
            requestOptions: requestOptions,
            response: Response<dynamic>(
              requestOptions: requestOptions,
              statusCode: 404,
              data: {'message': "User with id '209' not found"},
            ),
            type: DioExceptionType.badResponse,
          ),
        );

        await expectLater(
          () => dataSource.updateContact(209, contact(serverId: 209)),
          throwsA(
            isA<RemoteDataSourceException>().having(
              (error) => error.statusCode,
              'statusCode',
              404,
            ),
          ),
        );
      },
    );

    test(
      'updateContact still throws for DummyJSON 404 with unrelated message',
      () async {
        final requestOptions = RequestOptions(
          baseUrl: 'https://dummyjson.com',
          path: '/users/209',
        );
        when(() => dio.put('/users/209', data: any(named: 'data'))).thenThrow(
          DioException(
            requestOptions: requestOptions,
            response: Response<dynamic>(
              requestOptions: requestOptions,
              statusCode: 404,
              data: {'message': 'Route not found'},
            ),
            type: DioExceptionType.badResponse,
          ),
        );

        await expectLater(
          () => dataSource.updateContact(209, contact(serverId: 209)),
          throwsA(
            isA<RemoteDataSourceException>().having(
              (error) => error.statusCode,
              'statusCode',
              404,
            ),
          ),
        );
      },
    );

    test('updateContact still throws for HTTP 500 errors', () async {
      final requestOptions = RequestOptions(
        baseUrl: 'https://dummyjson.com',
        path: '/users/7',
      );
      when(() => dio.put('/users/7', data: any(named: 'data'))).thenThrow(
        DioException(
          requestOptions: requestOptions,
          response: Response<dynamic>(
            requestOptions: requestOptions,
            statusCode: 500,
            data: {'message': 'Internal server error'},
          ),
          type: DioExceptionType.badResponse,
        ),
      );

      await expectLater(
        () => dataSource.updateContact(7, contact(serverId: 7)),
        throwsA(
          isA<RemoteDataSourceException>().having(
            (error) => error.statusCode,
            'statusCode',
            500,
          ),
        ),
      );
    });
  });

  group('DioClient', () {
    test('configures the DummyJSON base URL and JSON handling', () {
      final client = DioClient();

      expect(client.dio.options.baseUrl, 'https://dummyjson.com');
      expect(client.dio.options.connectTimeout, const Duration(seconds: 15));
      expect(client.dio.options.receiveTimeout, const Duration(seconds: 15));
      expect(client.dio.options.sendTimeout, const Duration(seconds: 15));
      expect(client.dio.options.responseType, ResponseType.json);
      expect(client.dio.options.headers['Accept'], 'application/json');
      expect(client.dio.options.headers['Content-Type'], 'application/json');
    });
  });
}
