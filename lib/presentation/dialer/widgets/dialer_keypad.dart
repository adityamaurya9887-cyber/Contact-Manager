import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

class DialerKeypad extends StatelessWidget {
  const DialerKeypad({
    required this.onKeyPressed,
    required this.onHideKeypadPressed,
    required this.onCallPressed,
    super.key,
  });

  final ValueChanged<String> onKeyPressed;
  final VoidCallback onHideKeypadPressed;
  final VoidCallback onCallPressed;

  static const _rows = <List<_DialKeySpec>>[
    [
      _DialKeySpec(digit: '1', showVoicemail: true),
      _DialKeySpec(digit: '2', letters: 'ABC'),
      _DialKeySpec(digit: '3', letters: 'DEF'),
    ],
    [
      _DialKeySpec(digit: '4', letters: 'GHI'),
      _DialKeySpec(digit: '5', letters: 'JKL'),
      _DialKeySpec(digit: '6', letters: 'MNO'),
    ],
    [
      _DialKeySpec(digit: '7', letters: 'PQRS'),
      _DialKeySpec(digit: '8', letters: 'TUV'),
      _DialKeySpec(digit: '9', letters: 'WXYZ'),
    ],
    [
      _DialKeySpec(digit: '*', letters: ','),
      _DialKeySpec(digit: '0', letters: '+', longPressValue: '+'),
      _DialKeySpec(digit: '#'),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.divider, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.md,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final row in _rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      for (final keySpec in row)
                        Expanded(
                          child: _DialKeyButton(
                            spec: keySpec,
                            onTap: () => onKeyPressed(keySpec.digit),
                            onLongPress: keySpec.longPressValue == null
                                ? null
                                : () => onKeyPressed(keySpec.longPressValue!),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  const Expanded(child: SizedBox.shrink()),
                  Expanded(
                    child: Center(
                      child: Material(
                        color: AppColors.green,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('dialer-call-button'),
                          customBorder: const CircleBorder(),
                          onTap: onCallPressed,
                          child: const SizedBox(
                            width: 68,
                            height: 68,
                            child: Icon(
                              Icons.call,
                              color: AppColors.primaryText,
                              size: 30,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: InkWell(
                        key: const Key('dialer-hide-keypad-button'),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        onTap: onHideKeypadPressed,
                        child: const Tooltip(
                          message: 'Hide keypad',
                          child: Padding(
                            padding: EdgeInsets.all(14),
                            child: Icon(
                              Icons.dialpad_rounded,
                              color: AppColors.secondaryText,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialKeySpec {
  const _DialKeySpec({
    required this.digit,
    this.letters,
    this.showVoicemail = false,
    this.longPressValue,
  });

  final String digit;
  final String? letters;
  final bool showVoicemail;
  final String? longPressValue;
}

class _DialKeyButton extends StatelessWidget {
  const _DialKeyButton({
    required this.spec,
    required this.onTap,
    this.onLongPress,
  });

  final _DialKeySpec spec;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('dialer-key-${spec.digit}'),
      borderRadius: BorderRadius.circular(AppRadii.pill),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              spec.digit,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 32,
                fontWeight: FontWeight.w400,
                height: 1.05,
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 14,
              child: spec.showVoicemail
                  ? const Icon(
                      Icons.voicemail_rounded,
                      size: 14,
                      color: AppColors.secondaryText,
                    )
                  : Text(
                      spec.letters ?? '',
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 1.2,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
