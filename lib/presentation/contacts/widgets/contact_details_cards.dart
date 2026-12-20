import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../data/models/contact_model.dart';
import '../../widgets/app_surface_panel.dart';
import 'contact_display_widgets.dart';

class ContactInfoCard extends StatelessWidget {
  const ContactInfoCard({
    required this.contact,
    required this.onCallPressed,
    super.key,
  });

  final ContactModel contact;
  final ValueChanged<String> onCallPressed;

  @override
  Widget build(BuildContext context) {
    final phone = contact.phone?.trim();
    final hasPhone = phone != null && phone.isNotEmpty;
    final email = contact.email?.trim();

    return AppSurfacePanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _DetailActionRow(
            value: hasPhone ? phone : 'No phone number',
            subtitle: 'Mobile',
            trailing: hasPhone
                ? Material(
                    color: AppColors.greenContainer,
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const Key('contact-details-call'),
                      customBorder: const CircleBorder(),
                      onTap: () => onCallPressed(phone),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.call,
                          color: AppColors.green,
                          size: 20,
                        ),
                      ),
                    ),
                  )
                : null,
          ),
          const _CardDivider(),
          _DetailActionRow(
            value: email != null && email.isNotEmpty
                ? email
                : 'No email address',
            subtitle: 'Email',
          ),
        ],
      ),
    );
  }
}

class ContactMetadataCard extends StatelessWidget {
  const ContactMetadataCard({required this.contact, super.key});

  final ContactModel contact;

  @override
  Widget build(BuildContext context) {
    final lastName = contact.lastName?.trim();

    return AppSurfacePanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _DetailMetadataRow(
            label: 'First name',
            value: contact.firstName.trim().isEmpty
                ? 'Not set'
                : contact.firstName.trim(),
          ),
          if (lastName != null && lastName.isNotEmpty) ...[
            const _CardDivider(),
            _DetailMetadataRow(label: 'Last name', value: lastName),
          ],
          const _CardDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: 14,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Expanded(
                  child: Text(
                    'Sync status',
                    style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 14,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ContactSyncStatusChip(status: contact.syncStatus),
                  ),
                ),
              ],
            ),
          ),
          const _CardDivider(),
          _DetailMetadataRow(
            label: 'Last updated',
            value: formatContactUpdatedAt(contact.updatedAt),
          ),
        ],
      ),
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      thickness: 0.8,
      indent: AppSpacing.lg,
      endIndent: AppSpacing.lg,
      color: AppColors.divider,
    );
  }
}

class _DetailActionRow extends StatelessWidget {
  const _DetailActionRow({
    required this.value,
    required this.subtitle,
    this.trailing,
  });

  final String value;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: 16,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.md),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _DetailMetadataRow extends StatelessWidget {
  const _DetailMetadataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: 14,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.secondaryText,
                fontSize: 14,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.start,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
