/// Date helpers (dates only, no time of day).
library;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Storage form: 2026-12-07.
String isoDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

DateTime parseIsoDate(String s) {
  final parts = s.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

DateTime? tryParseIsoDate(String? s) {
  if (s == null || s.isEmpty) return null;
  try {
    return parseIsoDate(s);
  } on FormatException {
    return null;
  }
}

/// Invoice form: 07/12/2026.
String slashDate(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// File name form: 07.12.2026.
String dotDate(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';

/// Friendly form: 7 Dec 2026, or 7 Dec when [withYear] is false.
String friendlyDate(DateTime d, {bool withYear = true}) =>
    withYear ? '${d.day} ${_months[d.month - 1]} ${d.year}' : '${d.day} ${_months[d.month - 1]}';

/// Time of day: 9:05 AM, 12:30 PM.
String friendlyTime(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$hour:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// Whole calendar days from [then] to [now]: 0 for the same day.
int daysBetween(DateTime then, DateTime now) =>
    DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(then.year, then.month, then.day))
        .inDays;

/// today, yesterday, 3 days ago.
String daysAgo(DateTime then, DateTime now) => switch (daysBetween(then, now)) {
      <= 0 => 'today',
      1 => 'yesterday',
      final days => '$days days ago',
    };
