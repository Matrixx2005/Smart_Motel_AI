/// Canonical Supabase phone identity (Vietnamese mobile numbers).
String? normalizeTenantPhone(String input) {
  final phone = input.trim().replaceAll(RegExp(r'[ ()+.\-]'), '');
  if (RegExp(r'^0[35789][0-9]{8}$').hasMatch(phone)) {
    return '84${phone.substring(1)}';
  }
  return RegExp(r'^84[35789][0-9]{8}$').hasMatch(phone) ? phone : null;
}
