import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/string_utils.dart';
import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

final editContactViewModelProvider = StateNotifierProvider.autoDispose
    .family<EditContactViewModel, EditContactState, String>((ref, localId) {
      return EditContactViewModel(ref, localId);
    });

class EditContactState {
  const EditContactState({this.isSaving = false, this.error});

  final bool isSaving;
  final Object? error;
}

class EditContactViewModel extends StateNotifier<EditContactState> {
  EditContactViewModel(this._ref, this._localId)
    : super(const EditContactState());

  final Ref _ref;
  final String _localId;

  Future<ContactModel?> saveContact({
    required String firstName,
    String? lastName,
    String? email,
    String? phone,
  }) async {
    if (state.isSaving) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Save skipped: '
        'already saving localId=$_localId',
      );
      return null;
    }

    debugPrint(
      '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Save started localId=$_localId',
    );
    state = const EditContactState(isSaving: true);
    try {
      final repository = _ref.read(contactRepositoryProvider);
      final existingContact = await repository.getContactByLocalId(_localId);
      if (existingContact == null) {
        debugPrint(
          '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Save failed: '
          'contact missing localId=$_localId',
        );
        throw StateError('The contact no longer exists.');
      }
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Before save localId=$_localId '
        'serverId=${existingContact.serverId} '
        'status=${existingContact.syncStatus}',
      );

      final updatedContact = existingContact.copyWith(
        firstName: firstName.trim(),
        lastName: cleanOptionalText(lastName),
        email: cleanOptionalText(email),
        phone: cleanOptionalText(phone),
        syncStatus: 'pending',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      final pendingContact = await repository.updateContact(updatedContact);
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Local save complete '
        'localId=$_localId serverId=${pendingContact.serverId} '
        'status=${pendingContact.syncStatus}; requesting connectivity sync',
      );

      await _ref.read(connectivitySyncServiceProvider).syncIfConnected();

      final savedContact = await repository.getContactByLocalId(_localId);
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Save finished '
        'localId=$_localId serverId=${savedContact?.serverId} '
        'status=${savedContact?.syncStatus} '
        'queueRefresh=${savedContact != null}',
      );
      state = const EditContactState();
      return savedContact ?? pendingContact;
    } on Object catch (error) {
      debugPrint(
        '[CONTACT_SYNC_DIAGNOSTIC][EditViewModel] Save failed '
        'localId=$_localId error=$error',
      );
      state = EditContactState(error: error);
      return null;
    }
  }
}
