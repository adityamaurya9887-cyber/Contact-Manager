import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../widgets/app_state_views.dart';
import '../../widgets/compact_toast.dart';
import '../../widgets/search_pill_field.dart';
import '../viewmodels/contacts_list_view_model.dart';
import '../widgets/alphabet_index_bar.dart';
import '../widgets/contact_display_widgets.dart';
import 'add_contact_screen.dart';
import 'contact_details_screen.dart';
import 'search_screen.dart';

class ContactsListScreen extends ConsumerStatefulWidget {
  const ContactsListScreen({super.key});

  @override
  ConsumerState<ContactsListScreen> createState() => _ContactsListScreenState();
}

class _ContactsListScreenState extends ConsumerState<ContactsListScreen> {
  static const double _listTopPadding = 4.0;
  static const double _sectionHeaderHeight = 32.0;
  static const double _contactRowHeight = 64.0;
  static const double _refreshBannerHeight = 72.0;

  late final ScrollController _scrollController;
  final CompactToastController _toast = CompactToastController();
  String? _activeIndexLetter;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(contactsListViewModelProvider.notifier).loadInitial(),
        );
      }
    });
  }

  @override
  void dispose() {
    _toast.dismiss();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 300) {
      unawaited(ref.read(contactsListViewModelProvider.notifier).loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(contactsListViewModelProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Contacts'), centerTitle: true),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SearchPillField(
                  fieldKey: const Key('contacts-search-field'),
                  readOnly: true,
                  onTap: _openSearch,
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: state.isLoading && state.contacts.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: _refreshContacts,
                        child: _buildList(context, state),
                      ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: FloatingActionButton(
          key: const Key('add-contact-open'),
          tooltip: 'Add contact',
          onPressed: _openAddContact,
          child: const Icon(Icons.add, size: 30),
        ),
      ),
    );
  }

  Future<void> _openAddContact() async {
    final wasSaved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const AddContactScreen()),
    );
    if (wasSaved == true && mounted) {
      await ref
          .read(contactsListViewModelProvider.notifier)
          .reloadLocalContacts();
    }
  }

  Future<void> _openSearch() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));
  }

  Future<void> _refreshContacts() async {
    final currentState = ref.read(contactsListViewModelProvider);
    if (currentState.isRefreshing || currentState.isLoading) {
      return;
    }

    await ref.read(contactsListViewModelProvider.notifier).refresh();
    if (mounted && ref.read(contactsListViewModelProvider).error == null) {
      _toast.show(
        context,
        message: 'Contacts refreshed',
        icon: Icons.check_circle_outline,
        iconColor: AppColors.green,
      );
    }
  }

  void _jumpToSection(String letter, Map<String, double> sectionOffsets) {
    if (_activeIndexLetter != letter && mounted) {
      setState(() => _activeIndexLetter = letter);
    }

    final offset = sectionOffsets[letter];
    if (offset == null || !_scrollController.hasClients) {
      return;
    }
    _scrollController.jumpTo(
      offset.clamp(0.0, _scrollController.position.maxScrollExtent),
    );
  }

  Widget _buildList(BuildContext context, ContactsListState state) {
    if (state.contacts.isEmpty && state.error != null) {
      return _buildStateList(
        AppErrorState(
          message: 'Could not load contacts',
          icon: Icons.cloud_off_outlined,
          iconColor: AppColors.error,
          onRetry: _retry,
        ),
      );
    }
    if (state.contacts.isEmpty) {
      return _buildStateList(
        const AppEmptyState(
          icon: Icons.contacts_outlined,
          title: 'No contacts yet',
          subtitle: 'Contacts saved on this device will appear here.',
        ),
      );
    }

    final showRefreshError = state.error != null;
    final layout = buildContactSections(
      state.contacts,
      initialOffset:
          _listTopPadding + (showRefreshError ? _refreshBannerHeight : 0.0),
      sectionHeaderHeight: _sectionHeaderHeight,
      contactRowHeight: _contactRowHeight,
    );
    final rows = layout.entries;
    final showFooter = state.isLoadingMore || state.paginationError != null;

    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(
            top: _listTopPadding,
            right: 24,
            bottom: AppSpacing.xxl * 3,
          ),
          itemCount:
              rows.length + (showFooter ? 1 : 0) + (showRefreshError ? 1 : 0),
          itemBuilder: (context, index) {
            if (showRefreshError && index == 0) {
              return SizedBox(
                height: _refreshBannerHeight,
                child: _RefreshErrorBanner(onRetry: _retry),
              );
            }

            final contactIndex = index - (showRefreshError ? 1 : 0);
            if (contactIndex == rows.length) {
              return AppPaginationFooter(
                isLoading: state.isLoadingMore,
                onRetry: () =>
                    ref.read(contactsListViewModelProvider.notifier).loadMore(),
              );
            }

            final row = rows[contactIndex];
            if (row.section != null) {
              return SizedBox(
                height: _sectionHeaderHeight,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      row.section!,
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }

            final contact = row.contact!;
            return SizedBox(
              height: _contactRowHeight,
              child: ContactListTile(
                contact: contact,
                key: ValueKey('contact-card-${contact.id}'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ContactDetailsScreen(localId: contact.id),
                  ),
                ),
              ),
            );
          },
        ),
        Positioned(
          top: AppSpacing.sm,
          bottom: AppSpacing.xxl * 2,
          right: 4,
          child: AlphabetIndexBar(
            letters: kContactAlphabet,
            activeLetter: _activeIndexLetter,
            availableLetters: layout.sectionOffsets.keys.toSet(),
            onLetterSelected: (letter) =>
                _jumpToSection(letter, layout.sectionOffsets),
            onSelectionEnded: () {
              if (_activeIndexLetter != null && mounted) {
                setState(() => _activeIndexLetter = null);
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStateList(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return ListView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [SizedBox(height: constraints.maxHeight, child: child)],
        );
      },
    );
  }

  void _retry() {
    unawaited(ref.read(contactsListViewModelProvider.notifier).refresh());
  }
}

class _RefreshErrorBanner extends StatelessWidget {
  const _RefreshErrorBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Material(
        color: AppColors.error.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.cloud_off_outlined, color: AppColors.error),
          title: const Text(
            'Could not refresh contacts',
            style: TextStyle(color: AppColors.primaryText, fontSize: 14),
          ),
          trailing: IconButton(
            tooltip: 'Retry',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, color: AppColors.primaryText),
          ),
        ),
      ),
    );
  }
}
