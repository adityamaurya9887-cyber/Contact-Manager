import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';
import '../../contacts/widgets/contact_display_widgets.dart';
import '../viewmodels/dialer_view_model.dart';

class DialerResultsView extends StatelessWidget {
  const DialerResultsView({
    required this.state,
    required this.isKeypadExpanded,
    required this.onOpenContact,
    required this.onCreateNewContact,
    required this.onAddToContact,
    this.feedbackMessage,
    super.key,
  });

  final DialerState state;
  final bool isKeypadExpanded;
  final String? feedbackMessage;
  final ValueChanged<ContactModel> onOpenContact;
  final VoidCallback onCreateNewContact;
  final VoidCallback onAddToContact;

  @override
  Widget build(BuildContext context) {
    final bottomListPadding = isKeypadExpanded ? AppSpacing.sm : 88.0;
    final message = feedbackMessage;

    if (message != null && !state.hasInput) {
      return _CenteredScrollable(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 15),
        ),
      );
    }

    if (!state.hasInput) {
      return const _EmptyRecentContactsState();
    }

    final feedbackBanner = message == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.error, fontSize: 14),
            ),
          );

    if (state.isSearching && state.matches.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }

    if (state.error != null && state.matches.isEmpty) {
      return const Center(
        child: Text(
          'Could not search contacts',
          style: TextStyle(color: AppColors.secondaryText, fontSize: 15),
        ),
      );
    }

    if (state.matches.isNotEmpty) {
      return Column(
        children: [
          ?feedbackBanner,
          Expanded(
            child: ListView.builder(
              key: const Key('dialer-results-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: AppSpacing.sm,
                bottom: bottomListPadding,
              ),
              itemCount: state.matches.length,
              itemBuilder: (context, index) {
                final contact = state.matches[index];
                return _DialerMatchTile(
                  key: ValueKey('dialer-match-${contact.id}'),
                  contact: contact,
                  onTap: () => onOpenContact(contact),
                );
              },
            ),
          ),
        ],
      );
    }

    if (!state.hasSearched) {
      return feedbackBanner ?? const SizedBox.shrink();
    }

    return ListView(
      key: const Key('dialer-results-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        bottomListPadding,
      ),
      children: [
        if (feedbackBanner != null) ...[
          feedbackBanner,
          const SizedBox(height: AppSpacing.sm),
        ],
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadii.card),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _DialerActionRow(
                key: const Key('dialer-add-to-contact'),
                icon: Icons.person_outline,
                label: 'Add to Contact',
                onTap: onAddToContact,
              ),
              const Divider(
                height: 1,
                thickness: 1,
                indent: 56,
                color: AppColors.divider,
              ),
              _DialerActionRow(
                key: const Key('dialer-create-new-contact'),
                icon: Icons.person_add_outlined,
                label: 'Create New Contact',
                onTap: onCreateNewContact,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CenteredScrollable extends StatelessWidget {
  const _CenteredScrollable({required this.child, this.scrollKey});

  final Widget child;
  final Key? scrollKey;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          key: scrollKey,
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.xs,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyRecentContactsState extends StatelessWidget {
  const _EmptyRecentContactsState();

  @override
  Widget build(BuildContext context) {
    return const _CenteredScrollable(
      scrollKey: Key('dialer-empty-recent-scroll'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.menu_book_outlined,
            size: 44,
            color: AppColors.secondaryText,
          ),
          SizedBox(height: AppSpacing.md),
          Text(
            'No recent contacts',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.secondaryText,
              fontSize: 15,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _DialerMatchTile extends StatelessWidget {
  const _DialerMatchTile({
    required this.contact,
    required this.onTap,
    super.key,
  });

  final ContactModel contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fullName = contactFullName(contact);
    final phone = contact.phone?.trim() ?? '';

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (phone.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialerActionRow extends StatelessWidget {
  const _DialerActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 16,
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primaryText, size: 22),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                label,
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
