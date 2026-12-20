import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';
import '../../contacts/screens/add_contact_screen.dart';
import '../../contacts/screens/contact_details_screen.dart';
import '../../contacts/screens/edit_contact_screen.dart';
import '../../contacts/screens/search_screen.dart';
import '../../contacts/viewmodels/contacts_list_view_model.dart';
import '../../widgets/compact_toast.dart';
import '../../widgets/search_pill_field.dart';
import '../viewmodels/dialer_view_model.dart';
import '../widgets/dialer_entered_number_bar.dart';
import '../widgets/dialer_keypad.dart';
import '../widgets/dialer_results_view.dart';
import '../widgets/existing_contact_picker_sheet.dart';

class DialerScreen extends ConsumerStatefulWidget {
  const DialerScreen({super.key});

  @override
  ConsumerState<DialerScreen> createState() => _DialerScreenState();
}

class _DialerScreenState extends ConsumerState<DialerScreen>
    with SingleTickerProviderStateMixin {
  final CompactToastController _toast = CompactToastController();
  String? _feedbackMessage;
  bool _isKeypadExpanded = true;
  late final AnimationController _keypadController;
  late final Animation<double> _keypadSizeAnimation;
  late final Animation<double> _keypadFadeAnimation;
  late final Animation<Offset> _keypadSlideAnimation;
  late final Animation<double> _fabScaleAnimation;
  late final Animation<double> _fabOpacityAnimation;

  @override
  void initState() {
    super.initState();
    _keypadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
    final sizeCurve = CurvedAnimation(
      parent: _keypadController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _keypadSizeAnimation = sizeCurve;
    _keypadFadeAnimation = CurvedAnimation(
      parent: _keypadController,
      curve: const Interval(0.25, 1.0, curve: Curves.easeOut),
      reverseCurve: const Interval(0.0, 0.75, curve: Curves.easeIn),
    );
    _keypadSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.18),
      end: Offset.zero,
    ).animate(sizeCurve);
    final reverseController = ReverseAnimation(_keypadController);
    _fabScaleAnimation = CurvedAnimation(
      parent: reverseController,
      curve: const Interval(0.35, 1.0, curve: Curves.easeOutBack),
      reverseCurve: const Interval(0.0, 0.5, curve: Curves.easeIn),
    );
    _fabOpacityAnimation = CurvedAnimation(
      parent: reverseController,
      curve: const Interval(0.35, 1.0, curve: Curves.easeOut),
      reverseCurve: const Interval(0.0, 0.5, curve: Curves.easeIn),
    );
  }

  @override
  void dispose() {
    _toast.dismiss();
    _keypadController.dispose();
    super.dispose();
  }

  void _setKeypadExpanded(bool expanded) {
    if (_isKeypadExpanded == expanded) {
      return;
    }
    setState(() => _isKeypadExpanded = expanded);
    if (expanded) {
      unawaited(_keypadController.forward());
    } else {
      unawaited(_keypadController.reverse());
    }
  }

  void _clearFeedback() {
    if (_feedbackMessage != null) {
      setState(() => _feedbackMessage = null);
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical || !_isKeypadExpanded) {
      return false;
    }
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _setKeypadExpanded(false);
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        (notification.scrollDelta?.abs() ?? 0) > 2) {
      _setKeypadExpanded(false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dialerViewModelProvider);
    final viewModel = ref.read(dialerViewModelProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Dialer')),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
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
                    fieldKey: const Key('dialer-search-field'),
                    readOnly: true,
                    onTap: _openSearch,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  NotificationListener<ScrollNotification>(
                    onNotification: _handleScrollNotification,
                    child: DialerResultsView(
                      state: state,
                      feedbackMessage: _feedbackMessage,
                      isKeypadExpanded: _isKeypadExpanded,
                      onOpenContact: _openDetails,
                      onCreateNewContact: () =>
                          _openCreateNewContact(state.number),
                      onAddToContact: () =>
                          _openAddToContactPicker(state.number),
                    ),
                  ),
                  Positioned(
                    right: AppSpacing.lg + AppSpacing.sm,
                    bottom: AppSpacing.lg,
                    child: IgnorePointer(
                      key: const Key('dialer-open-keypad-ignore'),
                      ignoring: _isKeypadExpanded,
                      child: FadeTransition(
                        opacity: _fabOpacityAnimation,
                        child: ScaleTransition(
                          scale: _fabScaleAnimation,
                          child: FloatingActionButton(
                            key: const Key('dialer-open-keypad-button'),
                            heroTag: 'dialer-open-keypad-fab',
                            tooltip: 'Show keypad',
                            onPressed: () => _setKeypadExpanded(true),
                            child: const Icon(Icons.dialpad_rounded, size: 26),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IgnorePointer(
              ignoring: !_isKeypadExpanded,
              child: AnimatedBuilder(
                animation: _keypadController,
                builder: (context, child) {
                  return ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: _keypadSizeAnimation.value.clamp(0.0, 1.0),
                      child: FadeTransition(
                        opacity: _keypadFadeAnimation,
                        child: SlideTransition(
                          position: _keypadSlideAnimation,
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state.hasInput)
                      DialerEnteredNumberBar(
                        number: state.number,
                        onDeletePressed: () {
                          _clearFeedback();
                          viewModel.deleteLast();
                        },
                        onDeleteLongPressed: () {
                          _clearFeedback();
                          viewModel.clear();
                        },
                      ),
                    DialerKeypad(
                      onKeyPressed: (digit) {
                        _clearFeedback();
                        viewModel.append(digit);
                      },
                      onHideKeypadPressed: () => _setKeypadExpanded(false),
                      onCallPressed: () => _placeCall(state.number),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _placeCall(String rawNumber) async {
    final message = await ref
        .read(dialerViewModelProvider.notifier)
        .placeCall(rawNumber);
    if (!mounted) {
      return;
    }
    setState(() => _feedbackMessage = message);
  }

  Future<void> _openSearch() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));
  }

  Future<void> _openDetails(ContactModel contact) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ContactDetailsScreen(localId: contact.id),
      ),
    );
    if (mounted) {
      await ref.read(dialerViewModelProvider.notifier).refreshMatches();
    }
  }

  Future<void> _openCreateNewContact(String number) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddContactScreen(initialPhone: number),
      ),
    );
    if (saved == true && mounted) {
      await _reloadAfterContactChange();
    }
  }

  Future<void> _openAddToContactPicker(String number) async {
    final contacts = await ref
        .read(dialerViewModelProvider.notifier)
        .loadExistingContacts();
    if (!mounted) {
      return;
    }

    if (contacts.isEmpty) {
      _toast.show(
        context,
        message: 'No existing contacts to update',
        icon: Icons.info_outline,
        iconColor: AppColors.secondaryText,
      );
      return;
    }

    final selected = await showModalBottomSheet<ContactModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      builder: (_) => ExistingContactPickerSheet(contacts: contacts),
    );
    if (selected == null || !mounted) {
      return;
    }

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            EditContactScreen(localId: selected.id, initialPhone: number),
      ),
    );
    if (saved == true && mounted) {
      await _reloadAfterContactChange();
    }
  }

  Future<void> _reloadAfterContactChange() async {
    await ref
        .read(contactsListViewModelProvider.notifier)
        .reloadLocalContacts();
    await ref.read(dialerViewModelProvider.notifier).refreshMatches();
  }
}
