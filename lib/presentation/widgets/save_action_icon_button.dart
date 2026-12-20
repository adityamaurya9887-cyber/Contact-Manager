import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class SaveActionIconButton extends StatelessWidget {
  const SaveActionIconButton({
    required this.isSaving,
    required this.onPressed,
    this.buttonKey,
    super.key,
  });

  final bool isSaving;
  final VoidCallback onPressed;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: buttonKey,
      tooltip: 'Save contact',
      onPressed: isSaving ? null : onPressed,
      icon: isSaving
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.green,
              ),
            )
          : const Icon(Icons.check, color: AppColors.green),
    );
  }
}
