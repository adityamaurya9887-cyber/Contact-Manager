import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

Future<bool> showConfirmDeleteDialog(
  BuildContext context, {
  required String contactName,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete contact?'),
      content: Text('Are you sure you want to delete $contactName?'),
      actions: [
        TextButton(
          key: const Key('contact-delete-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('contact-delete-confirm'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
