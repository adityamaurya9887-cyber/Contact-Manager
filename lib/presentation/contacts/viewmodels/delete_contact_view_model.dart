import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

final deleteContactViewModelProvider = StateNotifierProvider.autoDispose
    .family<DeleteContactViewModel, DeleteContactState, String>((ref, localId) {
      return DeleteContactViewModel(ref, localId);
    });

class DeleteContactState {
  const DeleteContactState({this.isDeleting = false, this.error});

  final bool isDeleting;
  final Object? error;
}

class DeleteContactViewModel extends StateNotifier<DeleteContactState> {
  DeleteContactViewModel(this._ref, this._localId)
    : super(const DeleteContactState());

  final Ref _ref;
  final String _localId;

  Future<bool> deleteContact() async {
    if (state.isDeleting) {
      return false;
    }

    state = const DeleteContactState(isDeleting: true);
    try {
      final repository = _ref.read(contactRepositoryProvider);
      final contact = await repository.getContactByLocalId(_localId);
      if (contact == null) {
        throw StateError('The contact no longer exists.');
      }

      final deleted = await repository.deleteContact(contact);
      if (!deleted) {
        throw StateError('The contact could not be deleted.');
      }

      state = const DeleteContactState();
      unawaited(_processPendingQueue());
      return true;
    } on Object catch (error) {
      state = DeleteContactState(error: error);
      return false;
    }
  }

  Future<void> _processPendingQueue() async {
    try {
      await _ref.read(connectivitySyncServiceProvider).syncIfConnected();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'contact deletion',
          context: ErrorDescription('while processing the contact sync queue'),
        ),
      );
    }
  }
}
