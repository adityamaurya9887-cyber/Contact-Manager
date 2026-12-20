import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class NativeDialer {
  const NativeDialer();

  static String normalizePhoneInput(String raw) {
    return raw.trim().replaceAll(RegExp(r'[\s().-]'), '');
  }

  static bool isValidDialableNumber(String raw) {
    final normalized = normalizePhoneInput(raw);
    if (normalized.isEmpty) {
      return false;
    }
    return RegExp(r'^[+*#0-9]+$').hasMatch(normalized);
  }

  Future<bool> openDialer(String rawNumber) async {
    final normalized = normalizePhoneInput(rawNumber);
    if (!isValidDialableNumber(normalized)) {
      return false;
    }

    final uri = Uri(scheme: 'tel', path: normalized);
    try {
      return await launchUrl(uri);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
