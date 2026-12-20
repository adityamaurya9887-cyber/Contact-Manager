import 'package:flutter/material.dart';

import '../../../core/common/validators/contact_validators.dart';
import '../../../core/theme/app_theme.dart';
import 'contact_form_widgets.dart';

class ContactFormFields extends StatelessWidget {
  const ContactFormFields({
    required this.keyPrefix,
    required this.firstNameController,
    required this.lastNameController,
    required this.phoneController,
    required this.emailController,
    this.showPhoneClearMinus = false,
    super.key,
  });

  final String keyPrefix;
  final TextEditingController firstNameController;
  final TextEditingController lastNameController;
  final TextEditingController phoneController;
  final TextEditingController emailController;
  final bool showPhoneClearMinus;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ContactRoundedFieldCard(
          fieldKey: Key('$keyPrefix-first-name'),
          controller: firstNameController,
          hint: 'First name',
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: validateRequiredFirstName,
          focusBorderColor: AppColors.focusBlue,
        ),
        const SizedBox(height: AppSpacing.md),
        ContactRoundedFieldCard(
          fieldKey: Key('$keyPrefix-last-name'),
          controller: lastNameController,
          hint: 'Last name',
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          focusBorderColor: AppColors.focusBlue,
        ),
        const SizedBox(height: AppSpacing.md),
        ContactRoundedFieldCard(
          fieldKey: Key('$keyPrefix-phone'),
          controller: phoneController,
          sectionLabel: 'Mobile',
          hint: 'Phone',
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          validator: validateOptionalPhone,
          showClearMinus: showPhoneClearMinus,
          focusBorderColor: AppColors.focusBlue,
        ),
        const SizedBox(height: AppSpacing.md),
        ContactRoundedFieldCard(
          fieldKey: Key('$keyPrefix-email'),
          controller: emailController,
          sectionLabel: 'Email',
          hint: 'Email',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          validator: validateOptionalEmail,
          focusBorderColor: AppColors.focusBlue,
        ),
      ],
    );
  }
}
