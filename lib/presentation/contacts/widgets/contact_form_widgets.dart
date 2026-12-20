import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';
import 'contact_display_widgets.dart';

class ContactFormAvatar extends StatelessWidget {
  const ContactFormAvatar({this.contact, super.key});

  final ContactModel? contact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xl),
      child: Center(child: ContactAvatar(contact: contact, radius: 46)),
    );
  }
}

class ContactRoundedFieldCard extends StatefulWidget {
  const ContactRoundedFieldCard({
    required this.controller,
    required this.hint,
    this.sectionLabel,
    this.fieldKey,
    this.validator,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.showClearMinus = false,
    this.onCleared,
    this.autofocus = false,
    this.focusBorderColor = AppColors.green,
    super.key,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String? sectionLabel;
  final String hint;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final bool showClearMinus;
  final VoidCallback? onCleared;
  final bool autofocus;
  final Color focusBorderColor;

  @override
  State<ContactRoundedFieldCard> createState() =>
      _ContactRoundedFieldCardState();
}

class _ContactRoundedFieldCardState extends State<ContactRoundedFieldCard> {
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant ContactRoundedFieldCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
      _hasText = widget.controller.text.isNotEmpty;
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChange)
      ..dispose();
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) {
      setState(() => _hasFocus = _focusNode.hasFocus);
    }
  }

  void _onTextChange() {
    final hasText = widget.controller.text.isNotEmpty;
    if (hasText != _hasText && mounted) {
      setState(() => _hasText = hasText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parentTheme = Theme.of(context);
    final accentColor = widget.focusBorderColor;
    final fieldTheme = parentTheme.copyWith(
      colorScheme: parentTheme.colorScheme.copyWith(primary: accentColor),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accentColor,
        selectionColor: accentColor.withValues(alpha: 0.35),
        selectionHandleColor: accentColor,
      ),
      inputDecorationTheme: parentTheme.inputDecorationTheme.copyWith(
        floatingLabelStyle: TextStyle(color: accentColor),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.field),
        border: Border.all(
          color: _hasFocus ? accentColor : Colors.transparent,
          width: 1.5,
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        widget.sectionLabel != null ? AppSpacing.md : AppSpacing.xs,
        widget.showClearMinus ? AppSpacing.sm : AppSpacing.lg,
        widget.sectionLabel != null ? AppSpacing.sm : AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.sectionLabel != null) ...[
            Text(
              widget.sectionLabel!,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Row(
            children: [
              Expanded(
                child: Theme(
                  data: fieldTheme,
                  child: TextFormField(
                    key: widget.fieldKey,
                    controller: widget.controller,
                    focusNode: _focusNode,
                    autofocus: widget.autofocus,
                    cursorColor: accentColor,
                    keyboardType: widget.keyboardType,
                    textCapitalization: widget.textCapitalization,
                    textInputAction: widget.textInputAction,
                    validator: widget.validator,
                    style: const TextStyle(
                      color: AppColors.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      hintStyle: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                      ),
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      errorStyle: const TextStyle(
                        color: AppColors.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.showClearMinus && _hasText)
                IconButton(
                  tooltip: 'Clear ${widget.hint.toLowerCase()}',
                  icon: const Icon(
                    Icons.remove_circle,
                    color: AppColors.error,
                    size: 24,
                  ),
                  onPressed: () {
                    widget.controller.clear();
                    widget.onCleared?.call();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class ContactFormError extends StatelessWidget {
  const ContactFormError({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.field),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.error, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
