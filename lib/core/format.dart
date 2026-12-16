/// Dates as Vietnamese users write them, and "today" in Vietnam time.
library;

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

/// Today's date in Vietnam (UTC+7, no daylight saving), whatever the phone's time zone.
DateTime vietnamToday([DateTime? now]) {
  final vn = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return DateTime(vn.year, vn.month, vn.day);
}

/// Overridden in tests to pin the date.
final todayProvider = Provider<DateTime>((ref) => vietnamToday());

/// Number of days a trip covers, both ends included.
int tripDays(DateTime start, DateTime end) => end.difference(start).inDays + 1;

/// 1.250.000 đ (or -250.000 đ).
String formatVnd(int amount) {
  if (amount < 0) return '-${formatVnd(-amount)}';
  final digits = amount.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
    out.write(digits[i]);
  }
  return '$out đ';
}
