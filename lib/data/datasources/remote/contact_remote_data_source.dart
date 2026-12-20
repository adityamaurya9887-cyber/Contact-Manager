import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/dio_client.dart';
import '../../models/contact_model.dart';

class ContactRemoteDataSource {
  ContactRemoteDataSource({DioClient? dioClient, Dio? dio})
    : _dioClient = dioClient ?? DioClient(dio: dio),
      _dio = dioClient?.dio ?? dio ?? DioClient().dio;

  final DioClient _dioClient;
  final Dio _dio;

  static final Uuid _uuid = Uuid();
  static const int _defaultLimit = 10;

  Future<List<ContactModel>> getContacts({
    int limit = _defaultLimit,
    int skip = 0,
  }) async {
    _validatePagination(limit: limit, skip: skip);

    try {
      final response = await _dio.get(
        '/users',
        queryParameters: {'limit': limit, 'skip': skip},
      );
      _validateResponse(response);

      final data = _asJsonMap(response.data, 'contacts');
      final users = data['users'];
      if (users is! List) {
        throw const FormatException('The users field is missing or invalid.');
      }

      return users
          .whereType<Map>()
          .map(
            (user) => _mapContact(
              user.map((key, value) => MapEntry(key.toString(), value)),
            ),
          )
          .toList();
    } catch (error) {
      throw _dioClient.handleException(error);
    }
  }

  Future<List<ContactModel>> searchContacts(
    String query, {
    int limit = _defaultLimit,
    int skip = 0,
  }) async {
    final searchTerm = query.trim();
    if (searchTerm.isEmpty) {
      throw ArgumentError.value(query, 'query', 'Must not be empty.');
    }
    _validatePagination(limit: limit, skip: skip);

    try {
      final response = await _dio.get(
        '/users/search',
        queryParameters: {'q': searchTerm, 'limit': limit, 'skip': skip},
      );
      _validateResponse(response);

      final data = _asJsonMap(response.data, 'search results');
      final users = data['users'];
      if (users is! List) {
        throw const FormatException('The users field is missing or invalid.');
      }

      return users
          .whereType<Map>()
          .map(
            (user) => _mapContact(
              user.map((key, value) => MapEntry(key.toString(), value)),
            ),
          )
          .toList();
    } catch (error) {
      throw _dioClient.handleException(error);
    }
  }

  Future<ContactModel> getContactById(int serverId) async {
    _validateServerId(serverId);

    try {
      final response = await _dio.get('/users/$serverId');
      _validateResponse(response);

      final data = _asJsonMap(response.data, 'contact');
      return _mapContact(data);
    } catch (error) {
      throw _dioClient.handleException(error);
    }
  }

  Future<ContactModel> createContact(ContactModel contact) async {
    try {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] CREATE request started '
        'localId=${contact.id}',
      );
      final response = await _dio.post(
        '/users/add',
        data: _contactPayload(contact),
      );
      _validateResponse(response);

      final data = _asJsonMap(response.data, 'created contact');
      final created = _mapContact(data, localId: contact.id);
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] CREATE response succeeded '
        'localId=${contact.id} statusCode=${response.statusCode} '
        'serverId=${created.serverId} responseKeys=${data.keys.toList()}',
      );
      return created;
    } catch (error, stackTrace) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] CREATE request failed '
        'localId=${contact.id} error=$error\n$stackTrace',
      );
      throw _dioClient.handleException(error);
    }
  }

  Future<ContactModel> updateContact(
    int serverId,
    ContactModel contact, {
    bool usePatch = false,
  }) async {
    _validateServerId(serverId);

    try {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] UPDATE request started '
        'localId=${contact.id} serverId=$serverId method=${usePatch ? 'PATCH' : 'PUT'}',
      );
      final response = usePatch
          ? await _dio.patch('/users/$serverId', data: _contactPayload(contact))
          : await _dio.put('/users/$serverId', data: _contactPayload(contact));
      _validateResponse(response);

      final data = _asJsonMap(response.data, 'updated contact');
      final updated = _mapContact(data, localId: contact.id);
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] UPDATE response succeeded '
        'localId=${contact.id} serverId=$serverId '
        'statusCode=${response.statusCode} responseKeys=${data.keys.toList()}',
      );
      return updated;
    } catch (error, stackTrace) {
      if (_isDummyJsonMissingUserResponse(error, serverId)) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][Remote] UPDATE treated as synced for '
          'non-persistent DummyJSON user localId=${contact.id} '
          'serverId=$serverId',
        );
        return contact.copyWith(serverId: serverId, syncStatus: 'synced');
      }
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][Remote] UPDATE request failed '
        'localId=${contact.id} serverId=$serverId error=$error\n$stackTrace',
      );
      throw _dioClient.handleException(error);
    }
  }

  /// DummyJSON simulates POST /users/add without persisting new users, so a
  /// subsequent PUT /users/{id} returns HTTP 404 with a specific message.
  bool _isDummyJsonMissingUserResponse(Object error, int serverId) {
    if (error is! DioException ||
        error.type != DioExceptionType.badResponse ||
        error.response?.statusCode != 404) {
      return false;
    }

    final requestOptions = error.requestOptions;
    final host =
        (requestOptions.uri.host.isNotEmpty
                ? requestOptions.uri.host
                : Uri.tryParse(requestOptions.baseUrl)?.host ?? '')
            .toLowerCase();
    if (host != 'dummyjson.com' && !host.endsWith('.dummyjson.com')) {
      return false;
    }

    final data = error.response?.data;
    if (data is! Map) {
      return false;
    }
    final message = data['message']?.toString().trim().toLowerCase();
    return message == "user with id '$serverId' not found";
  }

  Future<bool> deleteContact(int serverId) async {
    _validateServerId(serverId);

    try {
      final response = await _dio.delete('/users/$serverId');
      _validateResponse(response);
      return true;
    } catch (error) {
      throw _dioClient.handleException(error);
    }
  }

  ContactModel _mapContact(Map<String, dynamic> json, {String? localId}) {
    final serverId = _nullableInt(json['id']);
    final firstName = _nullableString(json['firstName']);
    final lastName = _nullableString(json['lastName']);
    final email = _nullableString(json['email']);
    final phone = _nullableString(json['phone']);
    final image = _nullableString(json['image']);

    return ContactModel(
      id: localId ?? _uuid.v4(),
      serverId: serverId,
      firstName: firstName?.trim().isNotEmpty == true
          ? firstName!.trim()
          : 'Unknown',
      lastName: lastName?.trim().isNotEmpty == true ? lastName!.trim() : null,
      email: email?.trim().isNotEmpty == true ? email!.trim() : null,
      phone: phone?.trim().isNotEmpty == true ? phone!.trim() : null,
      image: image?.trim().isNotEmpty == true ? image!.trim() : null,
      syncStatus: 'synced',
      updatedAt: _nullableInt(json['updatedAt']) ?? 0,
    );
  }

  Map<String, dynamic> _contactPayload(ContactModel contact) {
    return {
      'firstName': contact.firstName,
      'lastName': contact.lastName,
      'email': contact.email,
      'phone': contact.phone,
      'image': contact.image,
    };
  }

  Map<String, dynamic> _asJsonMap(dynamic data, String context) {
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    throw FormatException('Invalid $context response.');
  }

  int? _nullableInt(dynamic value) {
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

  String? _nullableString(dynamic value) {
    return value is String ? value : null;
  }

  void _validateResponse(Response<dynamic> response) {
    final statusCode = response.statusCode ?? 0;
    if (statusCode < 200 || statusCode >= 300) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
      );
    }
  }

  void _validatePagination({required int limit, required int skip}) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }
    if (skip < 0) {
      throw ArgumentError.value(skip, 'skip', 'Must not be negative.');
    }
  }

  void _validateServerId(int serverId) {
    if (serverId <= 0) {
      throw ArgumentError.value(
        serverId,
        'serverId',
        'Must be greater than zero.',
      );
    }
  }
}
