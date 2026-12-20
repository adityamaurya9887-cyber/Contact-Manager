import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

const Object _searchStateNotProvided = Object();

final searchViewModelProvider =
    StateNotifierProvider.autoDispose<SearchViewModel, SearchState>((ref) {
      return SearchViewModel(ref);
    });

class SearchState {
  const SearchState({
    this.query = '',
    this.contacts = const [],
    this.history = const [],
    this.isLoadingHistory = true,
    this.isLoadingResults = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
    this.historyError,
    this.paginationError,
  });

  final String query;
  final List<ContactModel> contacts;
  final List<String> history;
  final bool isLoadingHistory;
  final bool isLoadingResults;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;
  final Object? historyError;
  final Object? paginationError;

  bool get hasQuery => query.isNotEmpty;

  SearchState copyWith({
    String? query,
    List<ContactModel>? contacts,
    List<String>? history,
    bool? isLoadingHistory,
    bool? isLoadingResults,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error = _searchStateNotProvided,
    Object? historyError = _searchStateNotProvided,
    Object? paginationError = _searchStateNotProvided,
  }) {
    return SearchState(
      query: query ?? this.query,
      contacts: contacts ?? this.contacts,
      history: history ?? this.history,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      isLoadingResults: isLoadingResults ?? this.isLoadingResults,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: identical(error, _searchStateNotProvided) ? this.error : error,
      historyError: identical(historyError, _searchStateNotProvided)
          ? this.historyError
          : historyError,
      paginationError: identical(paginationError, _searchStateNotProvided)
          ? this.paginationError
          : paginationError,
    );
  }
}

class SearchViewModel extends StateNotifier<SearchState> {
  SearchViewModel(this._ref) : super(const SearchState());

  static const int _pageSize = 30;
  static const Duration _debounceDuration = Duration(milliseconds: 350);

  final Ref _ref;
  Timer? _debounce;
  bool _isLoadingHistory = false;
  bool _isLoadingMore = false;
  int _searchRevision = 0;

  Future<void> loadHistory() async {
    if (_isLoadingHistory) {
      return;
    }

    _isLoadingHistory = true;
    state = state.copyWith(isLoadingHistory: true, historyError: null);
    try {
      final history = await _ref
          .read(contactRepositoryProvider)
          .getSearchHistory();
      state = state.copyWith(
        history: history,
        isLoadingHistory: false,
        historyError: null,
      );
    } on Object catch (error) {
      state = state.copyWith(isLoadingHistory: false, historyError: error);
    } finally {
      _isLoadingHistory = false;
    }
  }

  void updateQuery(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final revision = ++_searchRevision;
    state = state.copyWith(
      query: query,
      contacts: const [],
      isLoadingResults: query.isNotEmpty,
      isLoadingMore: false,
      hasMore: true,
      error: null,
      paginationError: null,
    );

    if (query.isNotEmpty) {
      _debounce = Timer(_debounceDuration, () {
        unawaited(_search(query, revision));
      });
    }
  }

  Future<void> searchImmediately(String value) async {
    _debounce?.cancel();
    final query = value.trim();
    final revision = ++_searchRevision;
    state = state.copyWith(
      query: query,
      contacts: const [],
      isLoadingResults: query.isNotEmpty,
      isLoadingMore: false,
      hasMore: true,
      error: null,
      paginationError: null,
    );
    if (query.isNotEmpty) {
      await _search(query, revision);
    }
  }

  Future<void> retry() async {
    final query = state.query;
    if (query.isEmpty) {
      await loadHistory();
      return;
    }
    await searchImmediately(query);
  }

  Future<void> clearHistory() async {
    try {
      await _ref.read(contactRepositoryProvider).clearSearchHistory();
      state = state.copyWith(history: const [], historyError: null);
    } on Object catch (error) {
      state = state.copyWith(historyError: error);
    }
  }

  Future<void> loadMore() async {
    final query = state.query;
    final revision = _searchRevision;
    if (query.isEmpty ||
        _isLoadingMore ||
        state.isLoadingResults ||
        !state.hasMore ||
        state.contacts.isEmpty) {
      return;
    }

    _isLoadingMore = true;
    state = state.copyWith(isLoadingMore: true, paginationError: null);
    try {
      final contacts = await _ref
          .read(contactRepositoryProvider)
          .searchContacts(
            query,
            limit: _pageSize,
            offset: state.contacts.length,
          );
      if (revision != _searchRevision) {
        return;
      }
      state = state.copyWith(
        contacts: [...state.contacts, ...contacts],
        hasMore: contacts.length == _pageSize,
        isLoadingMore: false,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _searchRevision) {
        state = state.copyWith(isLoadingMore: false, paginationError: error);
      }
    } finally {
      _isLoadingMore = false;
    }
  }

  Future<void> _search(String query, int revision) async {
    if (revision != _searchRevision) {
      return;
    }

    final repository = _ref.read(contactRepositoryProvider);
    try {
      await repository.addSearchHistory(query);
      final history = await repository.getSearchHistory();
      if (revision == _searchRevision) {
        state = state.copyWith(history: history, historyError: null);
      }
    } on Object catch (error) {
      if (revision == _searchRevision) {
        state = state.copyWith(historyError: error);
      }
    }

    if (revision != _searchRevision) {
      return;
    }

    try {
      final contacts = await repository.searchContacts(
        query,
        limit: _pageSize,
        offset: 0,
      );
      if (revision != _searchRevision) {
        return;
      }
      state = state.copyWith(
        contacts: contacts,
        isLoadingResults: false,
        hasMore: contacts.length == _pageSize,
        error: null,
        paginationError: null,
      );
    } on Object catch (error) {
      if (revision == _searchRevision) {
        state = state.copyWith(isLoadingResults: false, error: error);
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
