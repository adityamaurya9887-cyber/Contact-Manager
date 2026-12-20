import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';
import '../../widgets/app_state_views.dart';
import '../../widgets/compact_toast.dart';
import '../../widgets/confirm_delete_dialog.dart';
import '../viewmodels/contact_details_view_model.dart';
import '../viewmodels/contacts_list_view_model.dart';
import '../viewmodels/delete_contact_view_model.dart';
import '../widgets/contact_details_cards.dart';
import '../widgets/contact_display_widgets.dart';
import 'edit_contact_screen.dart';

class ContactDetailsScreen extends ConsumerStatefulWidget {
  const ContactDetailsScreen({required this.localId, super.key});

  final String localId;

  @override
  ConsumerState<ContactDetailsScreen> createState() =>
      _ContactDetailsScreenState();
}

class _ContactDetailsScreenState extends ConsumerState<ContactDetailsScreen> {
  final CompactToastController _toast = CompactToastController();

  @override
  void dispose() {
    _toast.dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contactAsync = ref.watch(contactDetailsProvider(widget.localId));
    final deleteState = ref.watch(
      deleteContactViewModelProvider(widget.localId),
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('contact-details-back'),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, color: AppColors.primaryText),
        ),
        actions: [
          IconButton(
            key: const Key('contact-details-edit'),
            tooltip: 'Edit contact',
            onPressed: deleteState.isDeleting ? null : _openEdit,
            icon: const Icon(Icons.edit_outlined, color: AppColors.primaryText),
          ),
          PopupMenuButton<_ContactMenuAction>(
            key: const Key('contact-details-more'),
            tooltip: 'More contact actions',
            enabled: !deleteState.isDeleting,
            icon: const Icon(Icons.more_vert, color: AppColors.primaryText),
            onSelected: _onMenuSelected,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _ContactMenuAction.delete,
                child: Text(
                  'Delete contact',
                  style: TextStyle(color: AppColors.primaryText),
                ),
              ),
              PopupMenuItem(
                value: _ContactMenuAction.share,
                child: Text(
                  'Share contact',
                  style: TextStyle(color: AppColors.primaryText),
                ),
              ),
              PopupMenuItem(
                value: _ContactMenuAction.block,
                child: Text(
                  'Block contact',
                  style: TextStyle(color: AppColors.primaryText),
                ),
              ),
            ],
          ),
        ],
      ),
      body: contactAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => AppErrorState(
          message: 'Could not load contact details',
          onRetry: () => ref.invalidate(contactDetailsProvider(widget.localId)),
        ),
        data: (contact) {
          if (contact == null) {
            return const Center(child: Text('Contact not found'));
          }

          return SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ContactAvatar(contact: contact, radius: 48),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        contactFullName(contact),
                        key: const Key('contact-details-name'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.primaryText,
                          fontSize: 28,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      ContactInfoCard(
                        contact: contact,
                        onCallPressed: _callContact,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const Padding(
                        padding: EdgeInsets.only(
                          left: AppSpacing.xs,
                          bottom: AppSpacing.sm,
                        ),
                        child: Text(
                          'Details',
                          style: TextStyle(
                            color: AppColors.secondaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      ContactMetadataCard(contact: contact),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _onMenuSelected(_ContactMenuAction action) {
    final contact = ref
        .read(contactDetailsProvider(widget.localId))
        .asData
        ?.value;
    if (contact == null) {
      return;
    }

    switch (action) {
      case _ContactMenuAction.delete:
        unawaited(_confirmDelete(contact));
      case _ContactMenuAction.share:
        _toast.show(context, message: 'Share contact is not available yet');
      case _ContactMenuAction.block:
        _toast.show(context, message: 'Block contact is not available yet');
    }
  }

  Future<void> _callContact(String phone) async {
    final errorMessage = await ref.read(contactCallActionProvider).call(phone);
    if (errorMessage != null && mounted) {
      _toast.show(
        context,
        message: errorMessage,
        icon: Icons.error_outline,
        iconColor: AppColors.error,
      );
    }
  }

  Future<void> _openEdit() async {
    final didSave = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditContactScreen(localId: widget.localId),
      ),
    );
    if (didSave != true || !mounted) {
      return;
    }

    ref.invalidate(contactDetailsProvider(widget.localId));
    await ref
        .read(contactsListViewModelProvider.notifier)
        .reloadLocalContacts();
  }

  Future<void> _confirmDelete(ContactModel contact) async {
    final confirmed = await showConfirmDeleteDialog(
      context,
      contactName: contactFullName(contact),
    );
    if (!confirmed || !mounted) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final deleted = await ref
        .read(deleteContactViewModelProvider(widget.localId).notifier)
        .deleteContact();
    if (!mounted) {
      return;
    }

    if (!deleted) {
      _toast.show(
        context,
        message: 'Could not delete contact',
        icon: Icons.error_outline,
        iconColor: AppColors.error,
      );
      return;
    }

    ref.invalidate(contactDetailsProvider(widget.localId));
    await ref
        .read(contactsListViewModelProvider.notifier)
        .reloadLocalContacts();
    if (!mounted) {
      return;
    }

    navigator.pop(true);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Contact deleted'),
        duration: Duration(seconds: 2),
      ),
    );
  }
}

enum _ContactMenuAction { delete, share, block }
