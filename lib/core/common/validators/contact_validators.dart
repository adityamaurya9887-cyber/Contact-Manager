String? validateRequiredFirstName(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'First name is required.';
  }
  return null;
}

String? validateOptionalEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) {
    return null;
  }

  final isValid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  return isValid ? null : 'Enter a valid email address.';
}

String? validateOptionalPhone(String? value) {
  final phone = value?.trim() ?? '';
  if (phone.isEmpty) {
    return null;
  }

  final isValid = RegExp(r'^\+?[\d\s().-]{7,20}$').hasMatch(phone);
  return isValid ? null : 'Enter a valid phone number.';
}
