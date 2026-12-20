import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../widgets/app_state_views.dart';
import '../../widgets/search_pill_field.dart';
import '../viewmodels/search_view_model.dart';
import '../widgets/contact_display_widgets.dart';
import 'contact_details_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _searchController;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _scrollController = ScrollController()..addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(searchViewModelProvider.notifier).loadHistory());
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 300) {
      unawaited(ref.read(searchViewModelProvider.notifier).loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchViewModelProvider);
    final viewModel = ref.read(searchViewModelProvider.notifier);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SearchPillField(
                      fieldKey: const Key('search-input-field'),
                      controller: _searchController,
                      autofocus: true,
                      onChanged: viewModel.updateQuery,
                      showClearButton: state.query.isNotEmpty,
                      clearButtonKey: const Key('search-clear'),
                      onClear: () {
                        _searchController.clear();
                        viewModel.updateQuery('');
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.green,
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: state.hasQuery
                  ? _buildResults(state, viewModel)
                  : _buildHistory(state, viewModel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistory(SearchState state, SearchViewModel viewModel) {
    return ListView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      children: [
        const Text(
          'History',
          style: TextStyle(
            color: AppColors.secondaryText,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.isLoadingHistory && state.history.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (state.historyError != null && state.history.isEmpty)
          AppErrorState(
            message: 'Could not load search data',
            onRetry: viewModel.retry,
          )
        else if (state.history.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.xl),
            child: Center(
              child: Text(
                'No recent searches',
                style: TextStyle(color: AppColors.secondaryText, fontSize: 14),
              ),
            ),
          )
        else ...[
          ...state.history.map(
            (query) => InkWell(
              key: ValueKey('search-history-$query'),
              onTap: () {
                _searchController.text = query;
                unawaited(viewModel.searchImmediately(query));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  query,
                  style: const TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('search-clear-history'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.secondaryText,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              ),
              onPressed: viewModel.clearHistory,
              child: const Text(
                'Clear history',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildResults(SearchState state, SearchViewModel viewModel) {
    if (state.isLoadingResults && state.contacts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.contacts.isEmpty) {
      return AppErrorState(
        message: 'Could not load search data',
        onRetry: viewModel.retry,
      );
    }
    if (state.contacts.isEmpty) {
      return const AppEmptyState(
        icon: Icons.search_off,
        iconSize: 48,
        title: 'No matching contacts',
        subtitle: 'Try another name, phone number, or email address.',
      );
    }

    final showFooter = state.isLoadingMore || state.paginationError != null;
    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      itemCount: state.contacts.length + (showFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.contacts.length) {
          return AppPaginationFooter(
            isLoading: state.isLoadingMore,
            onRetry: viewModel.loadMore,
          );
        }

        final contact = state.contacts[index];
        return ContactListTile(
          key: ValueKey('search-result-${contact.id}'),
          contact: contact,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ContactDetailsScreen(localId: contact.id),
            ),
          ),
        );
      },
    );
  }
}
