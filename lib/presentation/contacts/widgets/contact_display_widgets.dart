import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';

class ContactListTile extends StatelessWidget {
  const ContactListTile({required this.contact, this.onTap, super.key});

  final ContactModel contact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fullName = contactFullName(contact);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 10,
        ),
        child: Row(
          children: [
            ContactAvatar(contact: contact, radius: 22),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                fullName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ContactAvatar extends StatelessWidget {
  const ContactAvatar({required this.contact, this.radius = 44, super.key});

  final ContactModel? contact;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = contact?.image?.trim();
    final fallback = _PersonAvatar(radius: radius);
    if (image == null || image.isEmpty) {
      return fallback;
    }

    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox.square(
        dimension: radius * 2,
        child: ClipOval(
          child: Image.network(
            image,
            width: radius * 2,
            height: radius * 2,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => fallback,
          ),
        ),
      ),
    );
  }
}

class _PersonAvatar extends StatelessWidget {
  const _PersonAvatar({required this.radius});

  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColors.avatarBackground,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.person,
        size: radius * 1.15,
        color: AppColors.avatarIcon,
      ),
    );
  }
}

class ContactSyncStatusChip extends StatelessWidget {
  const ContactSyncStatusChip({required this.status, super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalizedStatus = status.toLowerCase();
    final (label, color, background, icon) = switch (normalizedStatus) {
      'synced' => (
        'Synced',
        AppColors.green,
        AppColors.greenContainer,
        Icons.check_circle_outline,
      ),
      'pending' => (
        'Pending',
        AppColors.secondaryText,
        AppColors.surfaceRaised,
        Icons.schedule,
      ),
      'failed' => (
        'Failed',
        AppColors.error,
        AppColors.surfaceRaised,
        Icons.error_outline,
      ),
      _ => (
        'Unknown',
        AppColors.secondaryText,
        AppColors.surfaceRaised,
        Icons.help_outline,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

String contactFullName(ContactModel contact) {
  final firstName = contact.firstName.trim();
  final lastName = contact.lastName?.trim() ?? '';
  final fullName = [
    firstName,
    lastName,
  ].where((part) => part.isNotEmpty).join(' ');
  return fullName.isEmpty ? 'Unnamed contact' : fullName;
}
