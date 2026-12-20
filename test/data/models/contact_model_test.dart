import 'package:flutter_test/flutter_test.dart';

import 'package:contact_manager/data/models/contact_model.dart';

void main() {
  test('copyWith can explicitly clear nullable values', () {
    final contact = ContactModel(
      id: 'local-id',
      serverId: 7,
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
      phone: '555-0100',
      image: 'https://example.com/ada.png',
      syncStatus: 'synced',
      updatedAt: 123,
    );

    final cleared = contact.copyWith(email: null, phone: null, image: null);

    expect(cleared.email, isNull);
    expect(cleared.phone, isNull);
    expect(cleared.image, isNull);
    expect(cleared.lastName, 'Lovelace');
    expect(cleared.serverId, 7);
  });

  test('map serialization preserves explicit null optional fields', () {
    final contact = ContactModel(
      id: 'local-id',
      serverId: 7,
      firstName: 'Ada',
      email: null,
      phone: null,
      syncStatus: 'pending',
      updatedAt: 123,
    );

    final map = contact.toMap();
    final restored = ContactModel.fromMap(map);

    expect(map.containsKey('email'), isTrue);
    expect(map['email'], isNull);
    expect(map.containsKey('phone'), isTrue);
    expect(map['phone'], isNull);
    expect(restored.email, isNull);
    expect(restored.phone, isNull);
  });

  test('JSON serialization preserves cleared optional fields', () {
    final contact = ContactModel(
      id: 'local-id',
      serverId: 7,
      firstName: 'Ada',
      email: null,
      phone: null,
      syncStatus: 'synced',
      updatedAt: 123,
    );

    final json = contact.toJson();
    final restored = ContactModel.fromJson(json, localId: contact.id);

    expect(json.containsKey('email'), isTrue);
    expect(json['email'], isNull);
    expect(json.containsKey('phone'), isTrue);
    expect(json['phone'], isNull);
    expect(restored.id, contact.id);
    expect(restored.serverId, 7);
    expect(restored.email, isNull);
    expect(restored.phone, isNull);
  });
}
