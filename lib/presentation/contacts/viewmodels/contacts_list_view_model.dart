import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

const Object _notProvided = Object();

final contactsListViewModelProvider =
    StateNotifierProvider.autoDispose<ContactsListViewModel, ContactsListState>(
      (ref) {
        return ContactsListViewModel(ref);
      },
    );

class ContactsListState {
  const ContactsListState({
    this.contacts = const [],
    this.isLoading = true,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
    this.paginationError,
  });

  final List<ContactModel> contacts;
  final bool isLoading;
  final bool isRefreshing;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;
  final Object? paginationError;

  ContactsListState copyWith({
    List<ContactModel>? contacts,
    bool? isLoading,
    bool? isRefreshing,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error = _notProvided,
    Object? paginationError = _notProvided,
  }) {
    return ContactsListState(
      contacts: contacts ?? this.contacts,
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: identical(error, _notProvided) ? this.error : error,
      paginationError: identical(paginationError, _notProvided)
          ? this.paginationError
          : paginationError,
    );
  }
}

class ContactsListViewModel extends StateNotifier<ContactsListState> {
  ContactsListViewModel(this._ref) : super(const ContactsListState());

  static const int _pageSize = 30;

  final Ref _ref;
  bool _isFirstPageLoading = false;
  int _dataRevision = 0;
  int _refreshRevision = 0;
  int? _activePageRevision;
  Future<void>? _loadMoreRequest;

  Future<void> loadInitial() async {
    if (_isFirstPageLoading) {
      return;
    }

    _isFirstPageLoading = true;
    final revision = _dataRevision;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final contacts = await _ref
          .read(contactRepositoryProvider)
          .refreshContacts(limit: _pageSize, skip: 0);
      if (revision != _dataRevision) {
        return;
      }
      state = state.copyWith(
        contacts: contacts,
        isLoading: false,
        hasMore: contacts.length == _pageSize,
        error: null,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _dataRevision) {
        state = state.copyWith(isLoading: false, error: error);
      }
    } finally {
      _isFirstPageLoading = false;
    }
  }

  Future<void> reloadLocalContacts() async {
    final revision = ++_dataRevision;
    _refreshRevision++;
    state = state.copyWith(
      isLoading: true,
      isRefreshing: false,
      isLoadingMore: false,
      error: null,
      paginationError: null,
      hasMore: true,
    );

    try {
      final contacts = await _ref
          .read(contactRepositoryProvider)
          .getContacts(limit: _pageSize, offset: 0);
      if (revision != _dataRevision) {
        return;
      }
      state = state.copyWith(
        contacts: contacts,
        isLoading: false,
        hasMore: contacts.length == _pageSize,
        error: null,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _dataRevision) {
        state = state.copyWith(isLoading: false, error: error);
      }
    }
  }

  Future<void> refresh() async {
    if (state.isLoading || state.isRefreshing) {
      return;
    }

    final revision = _dataRevision;
    final refreshRevision = ++_refreshRevision;
    final activePage = _activePageRevision == revision
        ? _loadMoreRequest
        : null;

    state = state.copyWith(
      isRefreshing: true,
      error: null,
      paginationError: null,
    );
    try {
      await activePage;
      if (revision != _dataRevision) {
        return;
      }

      await _ref.read(connectivitySyncServiceProvider).syncIfConnected();
      if (revision != _dataRevision) {
        return;
      }

      final contacts = await _ref
          .read(contactRepositoryProvider)
          .refreshContacts(limit: _pageSize, skip: 0);
      if (revision != _dataRevision || refreshRevision != _refreshRevision) {
        return;
      }
      state = state.copyWith(
        contacts: contacts,
        hasMore: contacts.length == _pageSize,
        isRefreshing: false,
        isLoading: false,
        isLoadingMore: false,
        error: null,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _dataRevision && refreshRevision == _refreshRevision) {
        state = state.copyWith(
          isRefreshing: false,
          isLoading: false,
          error: error,
        );
      }
    } finally {
      if (refreshRevision == _refreshRevision &&
          revision == _dataRevision &&
          state.isRefreshing) {
        state = state.copyWith(isRefreshing: false);
      }
    }
  }

  Future<void> loadMore() {
    final revision = _dataRevision;
    if (_activePageRevision == revision) {
      return _loadMoreRequest ?? Future<void>.value();
    }
    if (state.isLoading ||
        state.isRefreshing ||
        !state.hasMore ||
        state.contacts.isEmpty) {
      return Future<void>.value();
    }

    _activePageRevision = revision;
    state = state.copyWith(isLoadingMore: true, paginationError: null);
    final request = _fetchNextPage(revision);
    _loadMoreRequest = request;
    return request.whenComplete(() {
      if (_activePageRevision == revision) {
        _activePageRevision = null;
        _loadMoreRequest = null;
        if (revision == _dataRevision && state.isLoadingMore) {
          state = state.copyWith(isLoadingMore: false);
        }
      }
    });
  }

  Future<void> _fetchNextPage(int revision) async {
    try {
      final offset = state.contacts.length;
      final nextContacts = await _ref
          .read(contactRepositoryProvider)
          .getContacts(limit: _pageSize, offset: offset);
      if (revision != _dataRevision) {
        return;
      }
      state = state.copyWith(
        contacts: [...state.contacts, ...nextContacts],
        hasMore: nextContacts.length == _pageSize,
        isLoadingMore: false,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _dataRevision) {
        state = state.copyWith(isLoadingMore: false, paginationError: error);
      }
    }
  }
}
