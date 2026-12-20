import '../../data/models/contact_model.dart';

abstract class ContactRepository {
  Future<List<ContactModel>> getContacts({int limit = 50, int offset = 0});

  Future<List<ContactModel>> searchContacts(
    String query, {
    int limit = 50,
    int offset = 0,
  });

  Future<List<ContactModel>> searchContactsByPhone(
    String phone, {
    int limit = 50,
    int offset = 0,
  });

  Future<ContactModel?> getContactByLocalId(String localId);

  Future<ContactModel> createContact(ContactModel contact);

  Future<ContactModel> updateContact(ContactModel contact);

  Future<bool> deleteContact(ContactModel contact);

  Future<List<ContactModel>> refreshContacts({int limit = 10, int skip = 0});

  Future<List<String>> getSearchHistory();

  Future<void> addSearchHistory(String query);

  Future<void> clearSearchHistory();
}
