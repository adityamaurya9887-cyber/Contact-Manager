import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../widgets/save_action_icon_button.dart';
import '../viewmodels/add_contact_view_model.dart';
import '../widgets/contact_form_fields.dart';
import '../widgets/contact_form_widgets.dart';

class AddContactScreen extends ConsumerStatefulWidget {
  const AddContactScreen({this.initialPhone, super.key});

  final String? initialPhone;

  @override
  ConsumerState<AddContactScreen> createState() => _AddContactScreenState();
}

class _AddContactScreenState extends ConsumerState<AddContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initialPhone = widget.initialPhone?.trim();
    if (initialPhone != null && initialPhone.isNotEmpty) {
      _phoneController.text = initialPhone;
    }
  }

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
    final state = ref.watch(addContactViewModelProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add contact'),
        centerTitle: true,
        leading: IconButton(
          key: const Key('add-contact-back'),
          tooltip: 'Cancel',
          onPressed: state.isSaving
              ? null
              : () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close, color: AppColors.primaryText),
        ),
        actions: [
          SaveActionIconButton(
            buttonKey: const Key('add-contact-save'),
            isSaving: state.isSaving,
            onPressed: _saveContact,
          ),
        ],
      ),
      body: SafeArea(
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
                  const ContactFormAvatar(),
                  ContactFormFields(
                    keyPrefix: 'add-contact',
                    firstNameController: _firstNameController,
                    lastNameController: _lastNameController,
                    phoneController: _phoneController,
                    emailController: _emailController,
                  ),
                  if (state.error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    const ContactFormError(
                      message: 'Could not save contact. Please try again.',
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveContact() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final contact = await ref
        .read(addContactViewModelProvider.notifier)
        .saveContact(
          firstName: _firstNameController.text,
          lastName: _lastNameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
        );
    if (contact != null && mounted) {
      Navigator.of(context).pop(true);
    }
  }
}
