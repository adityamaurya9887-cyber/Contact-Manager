import 'package:uuid/uuid.dart';

const Object _unset = Object();

class ContactModel {
  const ContactModel({
    required this.id,
    required this.firstName,
    required this.syncStatus,
    required this.updatedAt,
    this.serverId,
    this.lastName,
    this.email,
    this.phone,
    this.image,
  });

  static final Uuid _uuid = Uuid();

  final String id;
  final int? serverId;
  final String firstName;
  final String? lastName;
  final String? email;
  final String? phone;
  final String? image;
  final String syncStatus;
  final int updatedAt;

  factory ContactModel.fromMap(Map<String, Object?> map) {
    return ContactModel(
      id: _requiredString(map, 'id'),
      serverId: _nullableInt(map, 'server_id'),
      firstName: _requiredString(map, 'first_name'),
      lastName: _nullableString(map, 'last_name'),
      email: _nullableString(map, 'email'),
      phone: _nullableString(map, 'phone'),
      image: _nullableString(map, 'image'),
      syncStatus: _requiredString(map, 'sync_status'),
      updatedAt: _requiredInt(map, 'updated_at'),
    );
  }

  factory ContactModel.fromJson(Map<String, dynamic> json, {String? localId}) {
    return ContactModel(
      id: localId ?? _uuid.v4(),
      serverId: _nullableInt(json, 'id'),
      firstName: _requiredString(json, 'firstName'),
      lastName: _nullableString(json, 'lastName'),
      email: _nullableString(json, 'email'),
      phone: _nullableString(json, 'phone'),
      image: _nullableString(json, 'image'),
      syncStatus: 'synced',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'server_id': serverId,
      'first_name': firstName,
      'last_name': lastName,
      'email': email,
      'phone': phone,
      'image': image,
      'sync_status': syncStatus,
      'updated_at': updatedAt,
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'id': serverId,
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'phone': phone,
      'image': image,
    };
  }

  ContactModel copyWith({
    String? id,
    Object? serverId = _unset,
    String? firstName,
    Object? lastName = _unset,
    Object? email = _unset,
    Object? phone = _unset,
    Object? image = _unset,
    String? syncStatus,
    int? updatedAt,
  }) {
    return ContactModel(
      id: id ?? this.id,
      serverId: _copyNullable(serverId, this.serverId),
      firstName: firstName ?? this.firstName,
      lastName: _copyNullable(lastName, this.lastName),
      email: _copyNullable(email, this.email),
      phone: _copyNullable(phone, this.phone),
      image: _copyNullable(image, this.image),
      syncStatus: syncStatus ?? this.syncStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static String _requiredString(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value is String) {
      return value;
    }

    throw FormatException('Expected "$key" to be a non-null string.');
  }

  static String? _nullableString(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value == null || value is String) {
      return value as String?;
    }

    throw FormatException('Expected "$key" to be a string or null.');
  }

  static int _requiredInt(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value is int) {
      return value;
    }

    throw FormatException('Expected "$key" to be a non-null integer.');
  }

  static int? _nullableInt(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value == null || value is int) {
      return value as int?;
    }

    throw FormatException('Expected "$key" to be an integer or null.');
  }

  static T? _copyNullable<T>(Object? value, T? currentValue) {
    if (identical(value, _unset)) {
      return currentValue;
    }

    return value as T?;
  }
}
