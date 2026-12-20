import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/contact_model.dart';

const List<String> kContactAlphabet = [
  'A',
  'B',
  'C',
  'D',
  'E',
  'F',
  'G',
  'H',
  'I',
  'J',
  'K',
  'L',
  'M',
  'N',
  'O',
  'P',
  'Q',
  'R',
  'S',
  'T',
  'U',
  'V',
  'W',
  'X',
  'Y',
  'Z',
  '#',
];

class ContactListEntry {
  const ContactListEntry({this.section, this.contact});

  final String? section;
  final ContactModel? contact;
}

class ContactSectionLayout {
  const ContactSectionLayout({
    required this.entries,
    required this.sectionOffsets,
  });

  final List<ContactListEntry> entries;
  final Map<String, double> sectionOffsets;
}

ContactSectionLayout buildContactSections(
  List<ContactModel> contacts, {
  required double initialOffset,
  required double sectionHeaderHeight,
  required double contactRowHeight,
}) {
  final entries = <ContactListEntry>[];
  final sectionOffsets = <String, double>{};
  double currentOffset = initialOffset;
  String? currentSection;

  for (final contact in contacts) {
    final name = contact.firstName.trim();
    final firstChar = name.isEmpty ? '#' : name.characters.first.toUpperCase();
    final section = RegExp(r'^[A-Z]$').hasMatch(firstChar) ? firstChar : '#';
    if (section != currentSection) {
      sectionOffsets[section] = currentOffset;
      entries.add(ContactListEntry(section: section));
      currentOffset += sectionHeaderHeight;
      currentSection = section;
    }
    entries.add(ContactListEntry(contact: contact));
    currentOffset += contactRowHeight;
  }

  return ContactSectionLayout(entries: entries, sectionOffsets: sectionOffsets);
}

class AlphabetIndexBar extends StatelessWidget {
  const AlphabetIndexBar({
    required this.letters,
    required this.availableLetters,
    required this.onLetterSelected,
    required this.onSelectionEnded,
    this.activeLetter,
    super.key,
  });

  static const double _barVerticalPadding = 6.0;

  final List<String> letters;
  final Set<String> availableLetters;
  final String? activeLetter;
  final ValueChanged<String> onLetterSelected;
  final VoidCallback onSelectionEnded;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight =
              (constraints.maxHeight - _barVerticalPadding * 2).clamp(
                letters.length * 10.0,
                letters.length * 16.0,
              );
          final itemHeight = availableHeight / letters.length;
          final barHeight =
              itemHeight * letters.length + _barVerticalPadding * 2;

          String letterForLocalY(double localY) {
            final index = ((localY - _barVerticalPadding) / itemHeight)
                .floor()
                .clamp(0, letters.length - 1);
            return letters[index];
          }

          return GestureDetector(
            key: const Key('contacts-alpha-index'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) =>
                onLetterSelected(letterForLocalY(details.localPosition.dy)),
            onTapUp: (_) => onSelectionEnded(),
            onTapCancel: onSelectionEnded,
            onVerticalDragStart: (details) =>
                onLetterSelected(letterForLocalY(details.localPosition.dy)),
            onVerticalDragUpdate: (details) =>
                onLetterSelected(letterForLocalY(details.localPosition.dy)),
            onVerticalDragEnd: (_) => onSelectionEnded(),
            onVerticalDragCancel: onSelectionEnded,
            child: Container(
              width: 20,
              height: barHeight,
              padding: const EdgeInsets.symmetric(
                vertical: _barVerticalPadding,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF141414),
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final letter in letters)
                    SizedBox(
                      key: Key('contacts-alpha-$letter'),
                      height: itemHeight,
                      child: Center(
                        child: Text(
                          letter,
                          style: TextStyle(
                            color: activeLetter == letter
                                ? AppColors.green
                                : availableLetters.contains(letter)
                                ? AppColors.primaryText.withValues(alpha: 0.78)
                                : AppColors.secondaryText.withValues(
                                    alpha: 0.45,
                                  ),
                            fontSize: activeLetter == letter ? 10.5 : 9.5,
                            fontWeight: activeLetter == letter
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
