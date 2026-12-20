import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

class DialerEnteredNumberBar extends StatelessWidget {
  const DialerEnteredNumberBar({
    required this.number,
    required this.onDeletePressed,
    required this.onDeleteLongPressed,
    super.key,
  });

  final String number;
  final VoidCallback onDeletePressed;
  final VoidCallback onDeleteLongPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          const SizedBox(width: 48),
          Expanded(
            child: Text(
              number,
              key: const Key('dialer-number-display'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 32,
                fontWeight: FontWeight.w400,
                letterSpacing: 1.0,
              ),
            ),
          ),
          InkWell(
            key: const Key('dialer-backspace-button'),
            borderRadius: BorderRadius.circular(AppRadii.pill),
            onTap: onDeletePressed,
            onLongPress: onDeleteLongPressed,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(
                Icons.backspace_outlined,
                color: AppColors.primaryText,
                size: 24,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
