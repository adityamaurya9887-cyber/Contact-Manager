import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:contact_manager/core/platform/native_dialer.dart';
import 'package:contact_manager/core/sync/connectivity_sync_service.dart';
import 'package:contact_manager/core/sync/sync_engine.dart';
import 'package:contact_manager/core/theme/app_theme.dart';
import 'package:contact_manager/data/models/contact_model.dart';
import 'package:contact_manager/domain/repositories/contact_repository.dart';
import 'package:contact_manager/presentation/contacts/screens/add_contact_screen.dart';
import 'package:contact_manager/presentation/contacts/screens/contact_details_screen.dart';
import 'package:contact_manager/presentation/contacts/screens/contacts_list_screen.dart';
import 'package:contact_manager/presentation/contacts/screens/edit_contact_screen.dart';
import 'package:contact_manager/presentation/contacts/screens/search_screen.dart';
import 'package:contact_manager/presentation/contacts/viewmodels/contacts_list_view_model.dart';
import 'package:contact_manager/presentation/contacts/widgets/contact_display_widgets.dart';
import 'package:contact_manager/presentation/dialer/screens/dialer_screen.dart';
import 'package:contact_manager/presentation/home/screens/home_shell_screen.dart';
import 'package:contact_manager/presentation/providers/app_providers.dart';

class FakeContactRepository extends Fake implements ContactRepository {
  FakeContactRepository(this.contacts);

  List<ContactModel> contacts;
  Object? refreshError;
  Object? searchError;
  int refreshCalls = 0;
  int getContactsCalls = 0;
  final List<String> detailLocalIds = [];
  int searchCalls = 0;
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;
  Object? deleteError;
  bool markUpdatedContactsSynced = true;
  final List<String> searchHistory = [];
  Completer<ContactModel>? pendingCreate;
  Completer<ContactModel>? pendingUpdate;
  final List<String> searchQueries = [];
  Completer<List<ContactModel>>? pendingRefresh;
  Completer<List<ContactModel>>? pendingPage;
  final Map<String, Completer<List<ContactModel>>> pendingSearches = {};

  @override
  Future<List<ContactModel>> refreshContacts({
    int limit = 10,
    int skip = 0,
  }) async {
    refreshCalls++;
    final error = refreshError;
    if (error != null) {
      throw error;
    }
    final deferredRefresh = pendingRefresh;
    if (deferredRefresh != null) {
      pendingRefresh = null;
      return deferredRefresh.future;
    }
    return _page(skip, limit);
  }

  @override
  Future<List<ContactModel>> getContacts({
    int limit = 50,
    int offset = 0,
  }) async {
    getContactsCalls++;
    final deferredPage = pendingPage;
    if (deferredPage != null) {
      pendingPage = null;
      return deferredPage.future;
    }
    return _page(offset, limit);
  }

  @override
  Future<List<ContactModel>> searchContacts(
    String query, {
    int limit = 50,
    int offset = 0,
  }) async {
    searchCalls++;
    searchQueries.add(query);
    final error = searchError;
    if (error != null) {
      throw error;
    }
    final deferredSearch = pendingSearches.remove(query);
    if (deferredSearch != null) {
      return deferredSearch.future;
    }

    final normalizedQuery = query.toLowerCase();
    final matches = contacts.where((contact) {
      final fullName = '${contact.firstName} ${contact.lastName ?? ''}';
      return [
        contact.firstName,
        contact.lastName ?? '',
        fullName,
        contact.email ?? '',
      ].any((value) => value.toLowerCase().contains(normalizedQuery));
    }).toList();
    if (offset >= matches.length) {
      return [];
    }
    final end = (offset + limit).clamp(0, matches.length);
    return matches.sublist(offset, end);
  }

  @override
  Future<List<ContactModel>> searchContactsByPhone(
    String phone, {
    int limit = 50,
    int offset = 0,
  }) async {
    final normalizedQuery = NativeDialer.normalizePhoneInput(phone);
    if (normalizedQuery.isEmpty) {
      return [];
    }
    final matches = contacts.where((contact) {
      final normalizedPhone = NativeDialer.normalizePhoneInput(
        contact.phone ?? '',
      );
      return normalizedPhone.contains(normalizedQuery);
    }).toList();
    if (offset >= matches.length) {
      return [];
    }
    final end = (offset + limit).clamp(0, matches.length);
    return matches.sublist(offset, end);
  }

  @override
  Future<ContactModel?> getContactByLocalId(String localId) async {
    detailLocalIds.add(localId);
    for (final contact in contacts) {
      if (contact.id == localId) {
        return contact;
      }
    }
    return null;
  }

  @override
  Future<List<String>> getSearchHistory() async {
    return List<String>.from(searchHistory);
  }

  @override
  Future<void> addSearchHistory(String query) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      return;
    }
    searchHistory.removeWhere(
      (savedQuery) => savedQuery.toLowerCase() == normalizedQuery.toLowerCase(),
    );
    searchHistory.insert(0, normalizedQuery);
  }

  @override
  Future<void> clearSearchHistory() async {
    searchHistory.clear();
  }

  @override
  Future<ContactModel> createContact(ContactModel contact) async {
    createCalls++;
    final deferredCreate = pendingCreate;
    if (deferredCreate != null) {
      pendingCreate = null;
      final savedContact = await deferredCreate.future;
      contacts.insert(0, savedContact);
      return savedContact;
    }

    final savedContact = contact.copyWith(
      id: 'created-$createCalls',
      syncStatus: 'pending',
    );
    contacts.insert(0, savedContact);
    return savedContact;
  }

  @override
  Future<ContactModel> updateContact(ContactModel contact) async {
    updateCalls++;
    final deferredUpdate = pendingUpdate;
    if (deferredUpdate != null) {
      pendingUpdate = null;
      final savedContact = await deferredUpdate.future;
      contacts[contacts.indexWhere((item) => item.id == savedContact.id)] =
          savedContact;
      return savedContact;
    }

    final savedContact = contact.copyWith(
      syncStatus: markUpdatedContactsSynced ? 'synced' : 'pending',
    );
    final index = contacts.indexWhere((item) => item.id == savedContact.id);
    if (index >= 0) {
      contacts[index] = savedContact;
    }
    return savedContact;
  }

  @override
  Future<bool> deleteContact(ContactModel contact) async {
    deleteCalls++;
    final error = deleteError;
    if (error != null) {
      throw error;
    }
    contacts.removeWhere((item) => item.id == contact.id);
    return true;
  }

  List<ContactModel> _page(int offset, int limit) {
    if (offset >= contacts.length) {
      return [];
    }
    final end = (offset + limit).clamp(0, contacts.length);
    return contacts.sublist(offset, end);
  }
}

ContactModel _contact({
  required String id,
  required String firstName,
  String? lastName,
  String? email,
  String? phone,
  String? image,
  String status = 'synced',
}) {
  return ContactModel(
    id: id,
    serverId: null,
    firstName: firstName,
    lastName: lastName,
    email: email,
    phone: phone,
    image: image,
    syncStatus: status,
    updatedAt: 1,
  );
}

class FakeSyncEngine extends Fake implements SyncEngine {
  int processQueueCalls = 0;

  @override
  Future<void> processQueue() async {
    processQueueCalls++;
  }
}

class FakeConnectivitySyncService extends Fake
    implements ConnectivitySyncService {
  int syncIfConnectedCalls = 0;

  @override
  Future<void> syncIfConnected() async {
    syncIfConnectedCalls++;
  }
}

class FakeNativeDialer extends Fake implements NativeDialer {
  final List<String> dialedNumbers = [];
  bool returnValue = true;

  @override
  Future<bool> openDialer(String rawNumber) async {
    dialedNumbers.add(rawNumber);
    return returnValue;
  }
}

Widget _testApp(
  FakeContactRepository repository, {
  FakeSyncEngine? syncEngine,
  FakeConnectivitySyncService? connectivitySyncService,
  FakeNativeDialer? nativeDialer,
  Widget? home,
}) {
  return ProviderScope(
    overrides: [
      contactRepositoryProvider.overrideWithValue(repository),
      syncEngineProvider.overrideWithValue(syncEngine ?? FakeSyncEngine()),
      connectivitySyncServiceProvider.overrideWithValue(
        connectivitySyncService ?? FakeConnectivitySyncService(),
      ),
      nativeDialerProvider.overrideWithValue(
        nativeDialer ?? FakeNativeDialer(),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.dark,
      home: home ?? const ContactsListScreen(),
    ),
  );
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows contact names only without filters or arrows', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: '1',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phone: '555-0100',
      ),
      _contact(id: '2', firstName: '', status: 'pending'),
      _contact(id: '3', firstName: 'Grace', status: 'failed'),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Contacts')),
      findsOneWidget,
    );
    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isTrue);
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Ada Lovelace'),
      ),
      findsOneWidget,
    );
    expect(find.text('ada@example.com'), findsNothing);
    expect(find.text('555-0100'), findsNothing);
    expect(find.text('Unnamed contact'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Pending'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Failed'),
      ),
      findsNothing,
    );
  });

  testWidgets('home shell defaults to Dialer with search and empty state', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada', phone: '90825 62499'),
    ]);
    await tester.pumpWidget(
      _testApp(repository, home: const HomeShellScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DialerScreen), findsOneWidget);
    expect(find.byKey(const Key('nav-dialer')), findsOneWidget);
    expect(find.byKey(const Key('nav-contacts')), findsOneWidget);
    expect(find.byKey(const Key('dialer-search-field')), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    expect(find.text('No recent contacts'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DialerScreen),
        matching: find.text('Dialer'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('dialer-search-field')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-contacts')));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsListScreen), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('dialer enters, deletes, matches contacts, and places calls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeContactRepository([
      _contact(
        id: 'm1',
        firstName: 'Oppo',
        lastName: 'A9',
        phone: '90825 62499',
      ),
    ]);
    final dialer = FakeNativeDialer();
    await tester.pumpWidget(
      _testApp(repository, nativeDialer: dialer, home: const HomeShellScreen()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dialer-call-button')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a phone number to call.'), findsOneWidget);
    expect(dialer.dialedNumbers, isEmpty);

    for (final digit in ['9', '0', '8', '2', '5']) {
      await tester.tap(find.byKey(Key('dialer-key-$digit')));
    }
    await tester.pumpAndSettle();
    expect(find.text('90825'), findsOneWidget);
    expect(find.text('Oppo A9'), findsOneWidget);
    expect(find.text('90825 62499'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialer-call-button')));
    await tester.pumpAndSettle();
    expect(dialer.dialedNumbers, ['90825']);

    await tester.tap(find.byKey(const Key('dialer-backspace-button')));
    await tester.pumpAndSettle();
    expect(find.text('9082'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialer-key-*')));
    await tester.tap(find.byKey(const Key('dialer-key-#')));
    await tester.pumpAndSettle();
    expect(find.text('9082*#'), findsOneWidget);
    expect(find.byKey(const Key('dialer-add-to-contact')), findsOneWidget);
    expect(find.byKey(const Key('dialer-create-new-contact')), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialer-create-new-contact')));
    await tester.pumpAndSettle();
    expect(find.byType(AddContactScreen), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('add-contact-phone')))
          .controller!
          .text,
      '9082*#',
    );
  });

  testWidgets('list and add form fit a narrow viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _testApp(
        FakeContactRepository([
          _contact(id: 'narrow-screen', firstName: 'Ada'),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('add-contact-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-contact-first-name')), findsOneWidget);
    expect(find.byKey(const Key('add-contact-save')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows empty state when repository has no contacts', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp(FakeContactRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('No contacts yet'), findsOneWidget);
  });

  testWidgets('shows retry action after initial repository failure', (
    tester,
  ) async {
    final repository = FakeContactRepository([])
      ..refreshError = StateError('DB error');

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    expect(find.text('Could not load contacts'), findsOneWidget);

    repository.refreshError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('No contacts yet'), findsOneWidget);
    expect(repository.refreshCalls, 2);
  });

  testWidgets('loads another local page when scrolling near the end', (
    tester,
  ) async {
    final repository = FakeContactRepository(
      List.generate(
        31,
        (index) => _contact(id: '$index', firstName: 'Contact ${index + 1}'),
      ),
    );

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    expect(repository.refreshCalls, 1);
    expect(find.text('Contact 31'), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(repository.getContactsCalls, 1);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Contact 31'), findsOneWidget);
  });

  testWidgets('pull-to-refresh calls the repository refresh method', (
    tester,
  ) async {
    final syncService = FakeConnectivitySyncService();
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
    ]);
    await tester.pumpWidget(
      _testApp(repository, connectivitySyncService: syncService),
    );
    await tester.pumpAndSettle();

    repository.contacts = [_contact(id: '2', firstName: 'Grace')];
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(repository.refreshCalls, 2);
    expect(syncService.syncIfConnectedCalls, 1);
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Grace'),
      ),
      findsOneWidget,
    );
    expect(find.text('Ada'), findsNothing);
    expect(find.text('Contacts refreshed'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Contacts refreshed'), findsNothing);
  });

  testWidgets('preserves cached contacts when refresh fails', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    repository.refreshError = StateError('Offline');
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Could not refresh contacts'), findsOneWidget);
    expect(find.text('Contacts refreshed'), findsNothing);
  });

  testWidgets('shows a loading footer and prevents duplicate page requests', (
    tester,
  ) async {
    final repository = FakeContactRepository(
      List.generate(
        60,
        (index) => _contact(id: '$index', firstName: 'Contact ${index + 1}'),
      ),
    );
    final pendingPage = Completer<List<ContactModel>>();
    repository.pendingPage = pendingPage;

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pump();

    expect(repository.getContactsCalls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pendingPage.complete([]);
    await tester.pumpAndSettle();
    expect(repository.getContactsCalls, 1);
  });

  testWidgets(
    'refresh waits for an active page request before replacing data',
    (tester) async {
      final repository = FakeContactRepository(
        List.generate(
          60,
          (index) => _contact(id: '$index', firstName: 'Contact ${index + 1}'),
        ),
      );
      final pendingPage = Completer<List<ContactModel>>();
      repository.pendingPage = pendingPage;

      await tester.pumpWidget(_testApp(repository));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();

      repository.contacts = [
        _contact(id: 'new', firstName: 'Refreshed contact'),
      ];
      final element = tester.element(find.byType(ContactsListScreen));
      final container = ProviderScope.containerOf(element);
      final viewModel = container.read(contactsListViewModelProvider.notifier);
      expect(
        container.read(contactsListViewModelProvider).contacts,
        hasLength(30),
      );
      final refresh = viewModel.refresh();
      await tester.pump();

      expect(repository.refreshCalls, 1);
      expect(
        container.read(contactsListViewModelProvider).contacts,
        hasLength(30),
      );

      pendingPage.complete([
        _contact(id: 'page', firstName: 'Stale page contact'),
      ]);
      await refresh;
      await tester.pumpAndSettle();

      expect(repository.refreshCalls, 2);
      final refreshedContacts = container
          .read(contactsListViewModelProvider)
          .contacts;
      expect(refreshedContacts, hasLength(1));
      expect(refreshedContacts.single.firstName, 'Refreshed contact');
    },
  );

  testWidgets('stops pagination when repository returns no more contacts', (
    tester,
  ) async {
    final repository = FakeContactRepository(
      List.generate(
        30,
        (index) => _contact(id: '$index', firstName: 'Contact ${index + 1}'),
      ),
    );

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(repository.getContactsCalls, 1);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(repository.getContactsCalls, 1);
  });

  testWidgets('search navigates to a screen and debounces local queries', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: '1',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
      ),
      _contact(
        id: '2',
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@example.com',
      ),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);

    final searchField = find.byKey(const Key('search-input-field'));
    await tester.enterText(searchField, 'Grace');
    await tester.pump(const Duration(milliseconds: 349));
    expect(repository.searchCalls, 0);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(repository.searchQueries, ['Grace']);
    expect(find.text('Grace Hopper'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);

    await tester.enterText(searchField, 'ada@example.com');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(repository.searchQueries.last, 'ada@example.com');
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsNothing);
  });

  testWidgets('searches full names and shows an empty-results message', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: '1',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
      ),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    final searchField = find.byKey(const Key('search-input-field'));
    await tester.enterText(searchField, 'Ada Lovelace');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Ada Lovelace'),
      ),
      findsOneWidget,
    );

    await tester.enterText(searchField, 'no match');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('No matching contacts'), findsOneWidget);
  });

  testWidgets('search errors can be retried', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
    ])..searchError = StateError('Local database error');
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('search-input-field')), 'Ada');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Could not load search data'), findsOneWidget);

    repository.searchError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Ada'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('clearing search returns to search history', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
      _contact(id: '2', firstName: 'Grace'),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    final searchField = find.byKey(const Key('search-input-field'));
    await tester.enterText(searchField, 'Ada');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Grace'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.byKey(const Key('search-clear-history')), findsOneWidget);
    expect(repository.searchHistory, ['Ada']);
  });

  testWidgets('rapid searches ignore results from an older query', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
      _contact(id: '2', firstName: 'Grace'),
    ]);
    final oldSearch = Completer<List<ContactModel>>();
    repository.pendingSearches['Ada'] = oldSearch;

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    final searchField = find.byKey(const Key('search-input-field'));
    await tester.enterText(searchField, 'Ada');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    await tester.enterText(searchField, 'Grace');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Grace'),
      ),
      findsOneWidget,
    );

    oldSearch.complete([_contact(id: '1', firstName: 'Ada')]);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ContactListTile),
        matching: find.text('Grace'),
      ),
      findsOneWidget,
    );
    expect(find.text('Ada'), findsNothing);
  });

  testWidgets('pagination continues within search results only', (
    tester,
  ) async {
    final repository = FakeContactRepository(
      List.generate(
        31,
        (index) => _contact(
          id: '$index',
          firstName: 'Contact ${index + 1}',
          email: 'contact${index + 1}@example.com',
        ),
      ),
    );
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('search-input-field')),
      'Contact',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Contact 31'), findsNothing);
    expect(repository.searchCalls, 1);

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(find.text('Contact 31'), findsOneWidget);
    expect(repository.searchCalls, 2);
    expect(repository.searchQueries, ['Contact', 'Contact']);
    expect(repository.getContactsCalls, 0);
  });

  testWidgets('shows saved search history and clears it', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada'),
    ])..searchHistory.addAll(['Ada', 'Grace']);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Grace'), findsOneWidget);
    expect(find.byKey(const Key('search-clear-history')), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-clear-history')));
    await tester.pumpAndSettle();

    expect(repository.searchHistory, isEmpty);
    expect(find.byKey(const Key('search-clear-history')), findsNothing);
    expect(find.text('No recent searches'), findsOneWidget);
  });

  testWidgets('selecting search history runs the saved query', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: '1', firstName: 'Ada', lastName: 'Lovelace'),
    ])..searchHistory.add('Ada');

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-history-Ada')));
    await tester.pumpAndSettle();

    expect(repository.searchQueries, ['Ada']);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('search-input-field')))
          .controller!
          .text,
      'Ada',
    );
  });

  testWidgets('empty search history does not show the clear action', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp(FakeContactRepository([])));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts-search-field')));
    await tester.pumpAndSettle();

    expect(find.text('No recent searches'), findsOneWidget);
    expect(find.byKey(const Key('search-clear-history')), findsNothing);
  });

  testWidgets('opens details with contact information from local repository', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: 'local-detail-1',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phone: '555-0100',
        status: 'pending',
      ),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-local-detail-1')));
    await tester.pumpAndSettle();

    expect(find.byType(ContactDetailsScreen), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(tester.getSize(find.byType(ContactAvatar)), const Size(96, 96));
    expect(
      tester.getSize(find.byType(ContactAvatar)),
      const Size(96, 96),
    );
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(find.text('555-0100'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    final firstNameLeft = tester.getTopLeft(find.text('Ada')).dx;
    final lastNameLeft = tester.getTopLeft(find.text('Lovelace')).dx;
    final syncChipLeft = tester
        .getTopLeft(find.byType(ContactSyncStatusChip))
        .dx;
    expect(syncChipLeft, firstNameLeft);
    expect(lastNameLeft, firstNameLeft);
    expect(find.byKey(const Key('contact-details-call')), findsOneWidget);
    expect(find.byKey(const Key('contact-details-edit')), findsOneWidget);
    expect(find.byKey(const Key('contact-details-more')), findsOneWidget);
    expect(find.byKey(const Key('contact-details-delete')), findsNothing);
    expect(repository.detailLocalIds, ['local-detail-1']);

    await tester.tap(find.byKey(const Key('contact-details-more')));
    await tester.pumpAndSettle();
    expect(find.text('Delete contact'), findsOneWidget);
    expect(find.text('Share contact'), findsOneWidget);
    expect(find.text('Block contact'), findsOneWidget);
    expect(find.text('Edit contact'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(PopupMenuItem<Object?>),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
  });

  testWidgets('shows detail fallbacks when optional fields are missing', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: 'missing-info', firstName: 'Grace'),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-missing-info')));
    await tester.pumpAndSettle();

    expect(find.text('Grace'), findsWidgets);
    expect(find.text('No email address'), findsOneWidget);
    expect(find.text('No phone number'), findsOneWidget);
    expect(find.byKey(const Key('contact-details-call')), findsNothing);
  });

  testWidgets('cancelled contact deletion leaves contact unchanged', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: 'cancel-delete', firstName: 'Ada'),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-cancel-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-details-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete contact'));
    await tester.pumpAndSettle();

    expect(find.text('Delete contact?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('contact-delete-cancel')));
    await tester.pumpAndSettle();

    expect(repository.deleteCalls, 0);
    expect(find.byType(ContactDetailsScreen), findsOneWidget);
    expect(find.text('Ada'), findsWidgets);
  });

  testWidgets('confirmed deletion removes contact and shows success feedback', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: 'confirm-delete', firstName: 'Ada'),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-confirm-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-details-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete contact'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-delete-confirm')));
    await tester.pumpAndSettle();

    expect(repository.deleteCalls, 1);
    expect(find.byType(ContactDetailsScreen), findsNothing);
    expect(find.text('Ada'), findsNothing);
    expect(find.text('Contact deleted'), findsOneWidget);
  });

  testWidgets('failed deletion keeps contact and shows failure feedback', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: 'failed-delete', firstName: 'Ada'),
    ])..deleteError = StateError('Database failure');

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-failed-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-details-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete contact'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-delete-confirm')));
    await tester.pumpAndSettle();

    expect(repository.deleteCalls, 1);
    expect(find.byType(ContactDetailsScreen), findsOneWidget);
    expect(find.text('Ada'), findsWidgets);
    expect(find.text('Could not delete contact'), findsOneWidget);
  });

  testWidgets('back button returns to the Contacts List', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: 'back-contact', firstName: 'Ada'),
    ]);

    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-back-contact')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-details-back')));
    await tester.pumpAndSettle();

    expect(find.byType(ContactDetailsScreen), findsNothing);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Contacts')),
      findsOneWidget,
    );
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('edit pre-fills fields and updates details and contacts list', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: 'edit-contact',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phone: '555-0100',
      ),
    ]);
    final syncService = FakeConnectivitySyncService();
    await tester.pumpWidget(
      _testApp(repository, connectivitySyncService: syncService),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-edit-contact')));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('contact-details-edit')));

    expect(find.byType(EditContactScreen), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('edit-contact-first-name')),
          )
          .controller!
          .text,
      'Ada',
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('edit-contact-last-name')),
          )
          .controller!
          .text,
      'Lovelace',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('edit-contact-email')))
          .controller!
          .text,
      'ada@example.com',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('edit-contact-phone')))
          .controller!
          .text,
      '555-0100',
    );

    await tester.enterText(
      find.byKey(const Key('edit-contact-first-name')),
      'Grace',
    );
    await tester.enterText(
      find.byKey(const Key('edit-contact-last-name')),
      'Hopper',
    );
    await tester.enterText(
      find.byKey(const Key('edit-contact-email')),
      'grace@example.com',
    );
    await _tapVisible(tester, find.byKey(const Key('edit-contact-save')));

    expect(find.byType(ContactDetailsScreen), findsOneWidget);
    expect(find.text('Grace Hopper'), findsOneWidget);
    expect(find.text('grace@example.com'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
    expect(repository.updateCalls, 1);
    expect(syncService.syncIfConnectedCalls, 1);

    await tester.tap(find.byKey(const Key('contact-details-back')));
    await tester.pumpAndSettle();
    expect(find.text('Grace Hopper'), findsOneWidget);
  });

  testWidgets('edit form validates first name, email and phone', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(id: 'edit-validation', firstName: 'Ada'),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('contact-card-edit-validation')),
    );
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('contact-details-edit')));

    await tester.enterText(
      find.byKey(const Key('edit-contact-first-name')),
      ' ',
    );
    await _tapVisible(tester, find.byKey(const Key('edit-contact-save')));
    expect(find.text('First name is required.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('edit-contact-first-name')),
      'Ada',
    );
    await tester.enterText(
      find.byKey(const Key('edit-contact-email')),
      'invalid-email',
    );
    await _tapVisible(tester, find.byKey(const Key('edit-contact-save')));
    expect(find.text('Enter a valid email address.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('edit-contact-email')),
      'ada@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('edit-contact-phone')),
      'phone-number',
    );
    await _tapVisible(tester, find.byKey(const Key('edit-contact-save')));
    expect(find.text('Enter a valid phone number.'), findsOneWidget);
    expect(repository.updateCalls, 0);
  });

  testWidgets('offline edit returns with Pending status', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: 'edit-offline', firstName: 'Ada'),
    ])..markUpdatedContactsSynced = false;
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-edit-offline')));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('contact-details-edit')));

    await tester.enterText(
      find.byKey(const Key('edit-contact-first-name')),
      'Grace',
    );
    await _tapVisible(tester, find.byKey(const Key('edit-contact-save')));

    expect(find.text('Grace'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(ContactDetailsScreen),
        matching: find.text('Pending'),
      ),
      findsOneWidget,
    );
    expect(repository.updateCalls, 1);
  });

  testWidgets('prevents duplicate edit submissions', (tester) async {
    final repository = FakeContactRepository([
      _contact(id: 'edit-duplicate', firstName: 'Ada'),
    ]);
    final pendingUpdate = Completer<ContactModel>();
    repository.pendingUpdate = pendingUpdate;
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-edit-duplicate')));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('contact-details-edit')));
    await tester.enterText(
      find.byKey(const Key('edit-contact-first-name')),
      'Grace',
    );
    await tester.ensureVisible(find.byKey(const Key('edit-contact-save')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('edit-contact-save')));
    await tester.pump();
    expect(repository.updateCalls, 1);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('edit-contact-save')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('edit-contact-save')));
    await tester.pump();
    expect(repository.updateCalls, 1);

    pendingUpdate.complete(
      _contact(id: 'edit-duplicate', firstName: 'Grace', status: 'synced'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Grace'), findsWidgets);
  });

  testWidgets('creates an offline contact and shows it in the list', (
    tester,
  ) async {
    final repository = FakeContactRepository([]);
    final syncEngine = FakeSyncEngine();
    await tester.pumpWidget(_testApp(repository, syncEngine: syncEngine));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add-contact-open')));
    await tester.pumpAndSettle();
    expect(find.text('Add contact'), findsOneWidget);
    expect(find.byKey(const Key('add-contact-cancel')), findsNothing);

    await _tapVisible(tester, find.byKey(const Key('add-contact-first-name')));
    final container = tester.widget<Container>(
      find
          .ancestor(
            of: find.byKey(const Key('add-contact-first-name')),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.border!.top.color, AppColors.focusBlue);
    final fieldTheme = Theme.of(
      tester.element(find.byKey(const Key('add-contact-first-name'))),
    );
    expect(fieldTheme.textSelectionTheme.cursorColor, AppColors.focusBlue);
    expect(
      fieldTheme.textSelectionTheme.selectionHandleColor,
      AppColors.focusBlue,
    );
    expect(
      fieldTheme.textSelectionTheme.selectionColor,
      AppColors.focusBlue.withValues(alpha: 0.35),
    );
    expect(fieldTheme.colorScheme.primary, AppColors.focusBlue);

    await tester.enterText(
      find.byKey(const Key('add-contact-first-name')),
      '  Ada ',
    );
    await tester.enterText(
      find.byKey(const Key('add-contact-last-name')),
      'Lovelace',
    );
    await tester.enterText(
      find.byKey(const Key('add-contact-email')),
      'ada@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('add-contact-phone')),
      '+1 555-0100',
    );
    await tester.tap(find.byKey(const Key('add-contact-save')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 1);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(syncEngine.processQueueCalls, 1);
  });

  testWidgets('validates required name, email and phone', (tester) async {
    final repository = FakeContactRepository([]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-contact-open')));
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('add-contact-save')));
    expect(find.text('First name is required.'), findsOneWidget);
    expect(repository.createCalls, 0);

    await tester.enterText(
      find.byKey(const Key('add-contact-first-name')),
      'Ada',
    );
    await tester.enterText(
      find.byKey(const Key('add-contact-email')),
      'invalid-email',
    );
    await _tapVisible(tester, find.byKey(const Key('add-contact-save')));
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(repository.createCalls, 0);

    await tester.enterText(
      find.byKey(const Key('add-contact-email')),
      'ada@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('add-contact-phone')),
      'phone-number',
    );
    await _tapVisible(tester, find.byKey(const Key('add-contact-save')));
    expect(find.text('Enter a valid phone number.'), findsOneWidget);
    expect(repository.createCalls, 0);
  });

  testWidgets('prevents duplicate save submissions', (tester) async {
    final repository = FakeContactRepository([]);
    final pendingCreate = Completer<ContactModel>();
    repository.pendingCreate = pendingCreate;
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-contact-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('add-contact-first-name')),
      'Ada',
    );

    await tester.tap(find.byKey(const Key('add-contact-save')));
    await tester.pump();
    expect(repository.createCalls, 1);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('add-contact-save')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('add-contact-save')));
    await tester.pump();
    expect(repository.createCalls, 1);

    pendingCreate.complete(
      _contact(id: 'created-offline', firstName: 'Ada', status: 'pending'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('edit screen shows minus icon only on phone and blue focus', (
    tester,
  ) async {
    final repository = FakeContactRepository([
      _contact(
        id: 'edit-clear',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phone: '90825 62499',
      ),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-edit-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-details-edit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edit-contact-cancel')), findsNothing);
    expect(find.byTooltip('Clear phone'), findsOneWidget);
    expect(find.byTooltip('Clear email'), findsNothing);
    expect(find.byTooltip('Clear last name'), findsNothing);

    await _tapVisible(tester, find.byKey(const Key('edit-contact-first-name')));
    final container = tester.widget<Container>(
      find
          .ancestor(
            of: find.byKey(const Key('edit-contact-first-name')),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.border!.top.color, AppColors.focusBlue);
    final fieldTheme = Theme.of(
      tester.element(find.byKey(const Key('edit-contact-first-name'))),
    );
    expect(fieldTheme.textSelectionTheme.cursorColor, AppColors.focusBlue);
    expect(
      fieldTheme.textSelectionTheme.selectionHandleColor,
      AppColors.focusBlue,
    );
    expect(
      fieldTheme.textSelectionTheme.selectionColor,
      AppColors.focusBlue.withValues(alpha: 0.35),
    );
    expect(fieldTheme.colorScheme.primary, AppColors.focusBlue);

    await _tapVisible(tester, find.byTooltip('Clear phone'));
    await tester.tap(find.byKey(const Key('edit-contact-save')));
    await tester.pumpAndSettle();

    expect(find.text('No phone number'), findsOneWidget);
    expect(repository.updateCalls, 1);
  });

  testWidgets('alphabetical index bar jumps to matching section safely', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeContactRepository([
      ...List.generate(
        20,
        (index) => _contact(id: 'a-$index', firstName: 'Alice ${index + 1}'),
      ),
      _contact(id: 'z-1', firstName: 'Zara'),
    ]);
    await tester.pumpWidget(_testApp(repository));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('contacts-alpha-index')), findsOneWidget);
    expect(find.text('Zara'), findsNothing);

    await tester.tap(find.byKey(const Key('contacts-alpha-M')));
    await tester.pumpAndSettle();
    expect(find.text('Alice 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('contacts-alpha-Z')));
    await tester.pumpAndSettle();
    expect(find.text('Zara'), findsOneWidget);
  });

  testWidgets('dialer keypad collapses on scroll and expands on button tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeContactRepository([
      ...List.generate(
        10,
        (index) => _contact(
          id: 'match-$index',
          firstName: 'User ${index + 1}',
          phone: '90825 0000$index',
        ),
      ),
    ]);
    await tester.pumpWidget(
      _testApp(repository, home: const HomeShellScreen()),
    );
    await tester.pumpAndSettle();

    // Expanded initially: keypad is visible and floating button is hidden.
    expect(find.byKey(const Key('dialer-key-1')), findsOneWidget);
    final fabFinder = find.byKey(const Key('dialer-open-keypad-button'));
    expect(fabFinder, findsOneWidget);
    final keypadIgnore = find.ancestor(
      of: find.byKey(const Key('dialer-key-1')),
      matching: find.byWidgetPredicate(
        (widget) => widget is IgnorePointer && widget.ignoring == true,
      ),
    );
    final fabIgnore = find.byKey(const Key('dialer-open-keypad-ignore'));
    expect(keypadIgnore, findsNothing);
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isTrue);

    // Scrolling the empty recent contacts area smoothly collapses the keypad.
    await tester.drag(
      find.byKey(const Key('dialer-empty-recent-scroll')),
      const Offset(0, -120),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(keypadIgnore, findsOneWidget);
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isFalse);

    // Tapping the circular keypad button expands it back and stays functional.
    await tester.tap(fabFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isTrue);

    for (final digit in ['9', '0', '8', '2', '5']) {
      await tester.tap(find.byKey(Key('dialer-key-$digit')));
    }
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('dialer-number-display'))).data,
      '90825',
    );
    expect(find.text('User 1'), findsOneWidget);

    // Scrolling matching results collapses both the keypad and entered number
    // bar together while preserving the number in state.
    await tester.drag(
      find.byKey(const Key('dialer-results-list')),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isFalse);
    expect(keypadIgnore, findsOneWidget);
    final numberIgnore = find.ancestor(
      of: find.byKey(const Key('dialer-number-display')),
      matching: find.byWidgetPredicate(
        (widget) => widget is IgnorePointer && widget.ignoring == true,
      ),
    );
    expect(numberIgnore, findsOneWidget);

    // Expanding again brings back both the keypad and the exact same number.
    await tester.tap(fabFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isTrue);
    expect(numberIgnore, findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('dialer-number-display'))).data,
      '90825',
    );

    // Tapping the keypad hide icon collapses both while keeping the number.
    await tester.tap(find.byKey(const Key('dialer-hide-keypad-button')));
    await tester.pumpAndSettle();
    expect(keypadIgnore, findsOneWidget);
    expect(numberIgnore, findsOneWidget);
    expect(tester.widget<IgnorePointer>(fabIgnore).ignoring, isFalse);

    // Re-expanding and typing appends to the preserved number.
    await tester.tap(fabFinder);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('dialer-number-display'))).data,
      '90825',
    );
    await tester.tap(find.byKey(const Key('dialer-key-6')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('dialer-number-display'))).data,
      '908256',
    );
  });
}
