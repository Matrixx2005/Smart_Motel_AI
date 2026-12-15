final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

String? normalizeTenantEmail(String value) {
  final email = value.trim().toLowerCase();
  return _emailPattern.hasMatch(email) ? email : null;
}
