import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';
import '../../widgets/app_state_views.dart';
import '../../widgets/save_action_icon_button.dart';
import '../viewmodels/contact_details_view_model.dart';
import '../viewmodels/edit_contact_view_model.dart';
import '../widgets/contact_form_fields.dart';
import '../widgets/contact_form_widgets.dart';

class EditContactScreen extends ConsumerStatefulWidget {
  const EditContactScreen({
    required this.localId,
    this.initialPhone,
    super.key,
  });

  final String localId;
  final String? initialPhone;

  @override
  ConsumerState<EditContactScreen> createState() => _EditContactScreenState();
}

class _EditContactScreenState extends ConsumerState<EditContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _isPrefilled = false;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contactAsync = ref.watch(contactDetailsProvider(widget.localId));
    final state = ref.watch(editContactViewModelProvider(widget.localId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit contact'),
        centerTitle: true,
        leading: IconButton(
          key: const Key('edit-contact-back'),
          tooltip: 'Cancel',
          onPressed: state.isSaving
              ? null
              : () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close, color: AppColors.primaryText),
        ),
        actions: [
          SaveActionIconButton(
            buttonKey: const Key('edit-contact-save'),
            isSaving: state.isSaving,
            onPressed: _saveContact,
          ),
        ],
      ),
      body: contactAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => AppErrorState(
          message: 'Could not load contact information',
          onRetry: () => ref.invalidate(contactDetailsProvider(widget.localId)),
        ),
        data: (contact) {
          if (contact == null) {
            return const Center(child: Text('Contact not found'));
          }
          if (!_isPrefilled) {
            _prefillFields(contact);
          }

          return SafeArea(
            child: Form(
              key: _formKey,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xs,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    children: [
                      ContactFormAvatar(contact: contact),
                      ContactFormFields(
                        keyPrefix: 'edit-contact',
                        firstNameController: _firstNameController,
                        lastNameController: _lastNameController,
                        phoneController: _phoneController,
                        emailController: _emailController,
                        showPhoneClearMinus: true,
                      ),
                      if (state.error != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        const ContactFormError(
                          message:
                              'Could not update contact. Please try again.',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _prefillFields(ContactModel contact) {
    _isPrefilled = true;
    _firstNameController.text = contact.firstName;
    _lastNameController.text = contact.lastName ?? '';
    _emailController.text = contact.email ?? '';
    final overridePhone = widget.initialPhone?.trim();
    _phoneController.text = (overridePhone != null && overridePhone.isNotEmpty)
        ? overridePhone
        : (contact.phone ?? '');
  }

  Future<void> _saveContact() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final savedContact = await ref
        .read(editContactViewModelProvider(widget.localId).notifier)
        .saveContact(
          firstName: _firstNameController.text,
          lastName: _lastNameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
        );
    if (savedContact != null && mounted) {
      Navigator.of(context).pop(true);
    }
  }
}
