import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/string_utils.dart';
import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

final addContactViewModelProvider =
    StateNotifierProvider.autoDispose<AddContactViewModel, AddContactState>((
      ref,
    ) {
      return AddContactViewModel(ref);
    });

class AddContactState {
  const AddContactState({this.isSaving = false, this.error});

  final bool isSaving;
  final Object? error;
}

class AddContactViewModel extends StateNotifier<AddContactState> {
  AddContactViewModel(this._ref) : super(const AddContactState());

  final Ref _ref;

  Future<ContactModel?> saveContact({
    required String firstName,
    String? lastName,
    String? email,
    String? phone,
  }) async {
    if (state.isSaving) {
      return null;
    }

    state = const AddContactState(isSaving: true);
    try {
      final contact = ContactModel(
        id: '',
        firstName: firstName.trim(),
        lastName: cleanOptionalText(lastName),
        email: cleanOptionalText(email),
        phone: cleanOptionalText(phone),
        syncStatus: 'pending',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      final savedContact = await _ref
          .read(contactRepositoryProvider)
          .createContact(contact);

      unawaited(_processPendingQueue());
      state = const AddContactState();
      return savedContact;
    } on Object catch (error) {
      state = AddContactState(error: error);
      return null;
    }
  }

  Future<void> _processPendingQueue() async {
    try {
      await _ref.read(syncEngineProvider).processQueue();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'contact creation',
          context: ErrorDescription('while processing the contact sync queue'),
        ),
      );
    }
  }
}
