import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class CompactToastController {
  OverlayEntry? _entry;
  Timer? _timer;

  void show(
    BuildContext context, {
    required String message,
    IconData? icon,
    Color iconColor = AppColors.green,
    Duration duration = const Duration(seconds: 2),
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) {
      return;
    }

    _entry = OverlayEntry(
      builder: (overlayContext) {
        return Positioned(
          left: 24,
          right: 24,
          bottom: MediaQuery.paddingOf(overlayContext).bottom + 20,
          child: IgnorePointer(
            child: Center(
              child: Material(
                color: AppColors.surfaceRaised,
                elevation: 2,
                borderRadius: BorderRadius.circular(AppRadii.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 15, color: iconColor),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
    _timer = Timer(duration, dismiss);
  }

  void dismiss() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }
}
