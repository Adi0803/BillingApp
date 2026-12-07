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
