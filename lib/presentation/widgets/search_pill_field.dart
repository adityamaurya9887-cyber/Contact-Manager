import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class SearchPillField extends StatelessWidget {
  const SearchPillField({
    this.fieldKey,
    this.controller,
    this.hintText = 'Search contacts',
    this.readOnly = false,
    this.autofocus = false,
    this.onTap,
    this.onChanged,
    this.showClearButton = false,
    this.onClear,
    this.clearButtonKey,
    super.key,
  });

  final Key? fieldKey;
  final TextEditingController? controller;
  final String hintText;
  final bool readOnly;
  final bool autofocus;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final bool showClearButton;
  final VoidCallback? onClear;
  final Key? clearButtonKey;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      readOnly: readOnly,
      autofocus: autofocus,
      onTap: onTap,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(color: AppColors.primaryText),
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(
          Icons.search,
          color: AppColors.secondaryText,
          size: 22,
        ),
        suffixIcon: showClearButton
            ? IconButton(
                key: clearButtonKey,
                tooltip: 'Clear search',
                onPressed: onClear,
                icon: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: Color(0xFF4A4A4A),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close,
                    size: 13,
                    color: AppColors.primaryText,
                  ),
                ),
              )
            : null,
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
