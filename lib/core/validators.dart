/// Form validators with the Vietnamese messages shown under each field.
/// They return null when the value is fine, as Flutter's form fields expect.
library;

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

const minPasswordLength = 8;

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Vui lòng nhập email';
  if (email.length > 254 || !_email.hasMatch(email)) return 'Email không hợp lệ';
  return null;
}

String? validatePassword(String? value) {
  final password = value ?? '';
  if (password.length < minPasswordLength) return 'Mật khẩu tối thiểu $minPasswordLength ký tự';
  if (password.length > 128) return 'Mật khẩu tối đa 128 ký tự';
  return null;
}

String? validateDisplayName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Vui lòng nhập tên hiển thị';
  if (name.length > 60) return 'Tên hiển thị tối đa 60 ký tự';
  return null;
}

/// Checks that a "type it again" field matches [original].
String? Function(String?) validateConfirmation(String Function() original) =>
    (value) => value == original() ? null : 'Mật khẩu nhập lại không khớp';

String? validateResetCode(String? value) {
  final code = value?.trim() ?? '';
  return RegExp(r'^\d{6}$').hasMatch(code) ? null : 'Mã gồm 6 chữ số';
}
