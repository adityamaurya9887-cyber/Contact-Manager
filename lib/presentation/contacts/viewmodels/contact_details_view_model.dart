import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/native_dialer.dart';
import '../../../data/models/contact_model.dart';
import '../../providers/app_providers.dart';

final contactDetailsProvider = FutureProvider.autoDispose
    .family<ContactModel?, String>((ref, localId) {
      return ref.watch(contactRepositoryProvider).getContactByLocalId(localId);
    });

final contactCallActionProvider = Provider<ContactCallAction>((ref) {
  return ContactCallAction(ref.watch(nativeDialerProvider));
});

class ContactCallAction {
  const ContactCallAction(this._dialer);

  final NativeDialer _dialer;

  Future<String?> call(String phone) async {
    if (!NativeDialer.isValidDialableNumber(phone)) {
      return 'Invalid phone number';
    }
    final launched = await _dialer.openDialer(phone);
    return launched ? null : 'Unable to open phone dialer';
  }
}
