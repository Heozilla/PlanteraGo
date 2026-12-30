/// Dates as Vietnamese users write them, and "today" in Vietnam time.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String two(int n) => n.toString().padLeft(2, '0');

/// 03/01/2027
String formatDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';

/// 01/01 – 03/01/2027, or 30/12/2026 – 02/01/2027 across years.
String formatDateRange(DateTime start, DateTime end) {
  if (start == end) return formatDate(start);
  final left = start.year == end.year ? '${two(start.day)}/${two(start.month)}' : formatDate(start);
  return '$left – ${formatDate(end)}';
}

/// yyyy-mm-dd, the API's date format.
String apiDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

DateTime parseApiDate(String value) {
  final parts = value.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

/// Wall clock in Vietnam (UTC+7), independent of the device time zone.
DateTime vietnamClock([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));

DateTime vietnamToday([DateTime? now]) {
  final vn = vietnamClock(now);
  return DateTime(vn.year, vn.month, vn.day);
}

/// Overridden in tests to pin the date.
final todayProvider = Provider<DateTime>((ref) => vietnamToday());

/// Number of days a trip covers, both ends included.
int tripDays(DateTime start, DateTime end) => end.difference(start).inDays + 1;

/// 1.250.000 đ (or -250.000 đ).
String formatVnd(int amount) {
  if (amount < 0) return '-${formatVnd(-amount)}';
  return '${formatVndDigits(amount.toString())} đ';
}

/// Formats digit-only input with Vietnamese thousand dots (`3500000` -> `3.500.000`).
String formatVndDigits(String input) {
  final raw = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (raw.isEmpty) return '';
  final digits = raw.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
    out.write(digits[i]);
  }
  return '$out';
}

/// Parses a VND input formatted with thousand dots into an integer, or null if empty.
int? parseVndInput(String input) {
  final raw = input.replaceAll('.', '').trim();
  return raw.isEmpty ? null : int.tryParse(raw);
}

/// Formats VND integers with `.` thousand separators while typing and keeps cursor position natural.
class VndInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final oldDigits = oldValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    var newDigits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    var digitsBeforeCursor = newValue.text
        .substring(0, cursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;

    // Deleting a separator dot deletes the adjacent digit instead of snapping back unchanged.
    if (oldValue.text.length == newValue.text.length + 1 && oldDigits == newDigits) {
      if (newValue.selection.end < oldValue.selection.end && digitsBeforeCursor > 0) {
        newDigits =
            newDigits.substring(0, digitsBeforeCursor - 1) +
            newDigits.substring(digitsBeforeCursor);
        digitsBeforeCursor--;
      } else if (newValue.selection.end == oldValue.selection.end &&
          digitsBeforeCursor < newDigits.length) {
        newDigits =
            newDigits.substring(0, digitsBeforeCursor) +
            newDigits.substring(digitsBeforeCursor + 1);
      }
    }

    if (newDigits.isEmpty) {
      return const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    }

    final stripped = newDigits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final targetDigits = (digitsBeforeCursor - (newDigits.length - stripped.length)).clamp(
      0,
      stripped.length,
    );
    final formatted = formatVndDigits(stripped);

    var offset = 0;
    if (targetDigits > 0) {
      var seen = 0;
      for (var i = 0; i < formatted.length; i++) {
        if (formatted[i] != '.') seen++;
        if (seen == targetDigits) {
          offset = i + 1;
          break;
        }
      }
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
