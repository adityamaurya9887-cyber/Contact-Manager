import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/native_dialer.dart';
import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

final dialerViewModelProvider =
    StateNotifierProvider<DialerViewModel, DialerState>((ref) {
      return DialerViewModel(ref);
    });

class DialerState {
  const DialerState({
    this.number = '',
    this.matches = const [],
    this.isSearching = false,
    this.hasSearched = false,
    this.error,
  });

  final String number;
  final List<ContactModel> matches;
  final bool isSearching;
  final bool hasSearched;
  final Object? error;

  bool get hasInput => number.isNotEmpty;

  DialerState copyWith({
    String? number,
    List<ContactModel>? matches,
    bool? isSearching,
    bool? hasSearched,
    Object? error = _notProvided,
  }) {
    return DialerState(
      number: number ?? this.number,
      matches: matches ?? this.matches,
      isSearching: isSearching ?? this.isSearching,
      hasSearched: hasSearched ?? this.hasSearched,
      error: identical(error, _notProvided) ? this.error : error,
    );
  }
}

const Object _notProvided = Object();

class DialerViewModel extends StateNotifier<DialerState> {
  DialerViewModel(this._ref) : super(const DialerState());

  final Ref _ref;
  int _searchRevision = 0;

  void append(String value) {
    if (value.isEmpty) {
      return;
    }
    _updateNumber('${state.number}$value');
  }

  void deleteLast() {
    if (state.number.isEmpty) {
      return;
    }
    _updateNumber(state.number.substring(0, state.number.length - 1));
  }

  void clear() {
    if (state.number.isEmpty) {
      return;
    }
    _updateNumber('');
  }

  Future<void> refreshMatches() async {
    if (state.number.isEmpty) {
      return;
    }
    await _search(state.number, ++_searchRevision);
  }

  Future<String?> placeCall(String rawNumber) async {
    final normalized = NativeDialer.normalizePhoneInput(rawNumber);
    if (normalized.isEmpty) {
      return 'Enter a phone number to call.';
    }
    if (!NativeDialer.isValidDialableNumber(normalized)) {
      return 'Enter a valid phone number.';
    }

    final launched = await _ref
        .read(nativeDialerProvider)
        .openDialer(rawNumber);
    return launched ? null : 'Unable to open the phone dialer.';
  }

  Future<List<ContactModel>> loadExistingContacts({int limit = 200}) {
    return _ref
        .read(contactRepositoryProvider)
        .getContacts(limit: limit, offset: 0);
  }

  void _updateNumber(String nextNumber) {
    final revision = ++_searchRevision;
    if (nextNumber.isEmpty) {
      state = const DialerState();
      return;
    }

    state = state.copyWith(
      number: nextNumber,
      isSearching: true,
      hasSearched: false,
      error: null,
    );
    unawaited(_search(nextNumber, revision));
  }

  Future<void> _search(String query, int revision) async {
    try {
      final matches = await _ref
          .read(contactRepositoryProvider)
          .searchContactsByPhone(query, limit: 20);
      if (revision != _searchRevision) {
        return;
      }
      state = state.copyWith(
        matches: matches,
        isSearching: false,
        hasSearched: true,
        error: null,
      );
    } on Object catch (error) {
      if (revision != _searchRevision) {
        return;
      }
      state = state.copyWith(
        matches: const [],
        isSearching: false,
        hasSearched: true,
        error: error,
      );
    }
  }
}
