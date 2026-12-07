/// Money helpers. All amounts are whole paise (1 rupee = 100 paise) so that
/// sums never pick up floating point errors.
library;

/// Divides two non-negative integers and rounds half up.
int divRound(int numerator, int denominator) {
  assert(numerator >= 0 && denominator > 0);
  return (numerator * 2 + denominator) ~/ (denominator * 2);
}

/// Groups digits the Indian way: 12345678 -> 1,23,45,678.
String groupIndian(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// 23977600 -> "2,39,776.00" (or "₹2,39,776.00" with [symbol]).
String formatPaise(int paise, {bool symbol = false, bool grouped = true}) {
  final negative = paise < 0;
  final abs = paise.abs();
  final rupees = (abs ~/ 100).toString();
  final fraction = (abs % 100).toString().padLeft(2, '0');
  final body = '${grouped ? groupIndian(rupees) : rupees}.$fraction';
  return '${negative ? '-' : ''}${symbol ? '₹' : ''}$body';
}

/// Short form for tight spaces: drops ".00" when there are no paise.
/// 23977600 -> "₹2,39,776", 11050 -> "₹110.50".
String formatPaiseShort(int paise, {bool symbol = true}) {
  if (paise % 100 == 0) {
    final negative = paise < 0;
    final rupees = groupIndian((paise.abs() ~/ 100).toString());
    return '${negative ? '-' : ''}${symbol ? '₹' : ''}$rupees';
  }
  return formatPaise(paise, symbol: symbol);
}

/// Text for an editable rupee field: 11000 -> "110", 11050 -> "110.50".
String paiseToInput(int paise) {
  final rupees = paise ~/ 100;
  final fraction = paise % 100;
  if (fraction == 0) return '$rupees';
  return '$rupees.${fraction.toString().padLeft(2, '0')}';
}

final _rupeePattern = RegExp(r'^(\d{1,9})(?:\.(\d{0,2}))?$');

/// Parses "110", "110.5" or "110.50" into paise. Returns null when invalid.
int? parseRupees(String input) {
  final text = input.trim().replaceAll(',', '');
  final match = _rupeePattern.firstMatch(text);
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return rupees * 100 + int.parse(fraction);
}

/// GST rate in basis points (1800 = 18%) to a label: "18", "0.25", "12.5".
String formatRate(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final fraction = basisPoints % 100;
  if (fraction == 0) return '$whole';
  final text = fraction.toString().padLeft(2, '0');
  return '$whole.${text.endsWith('0') ? text.substring(0, 1) : text}';
}

final _ratePattern = RegExp(r'^(\d{1,2})(?:\.(\d{0,2}))?$');

/// Parses a GST percentage such as "18" or "0.25" into basis points.
int? parseRate(String input) {
  final match = _ratePattern.firstMatch(input.trim());
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  final value = whole * 100 + int.parse(fraction);
  return value > 10000 ? null : value;
}

const _ones = [
  '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
  'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
  'Seventeen', 'Eighteen', 'Nineteen',
];
const _tens = [
  '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty',
  'Ninety',
];

String _upTo99(int n) {
  if (n < 20) return _ones[n];
  final tens = _tens[n ~/ 10];
  final ones = _ones[n % 10];
  return ones.isEmpty ? tens : '$tens $ones';
}

String _upTo999(int n) {
  final hundreds = n ~/ 100;
  final rest = n % 100;
  final parts = <String>[
    if (hundreds > 0) '${_ones[hundreds]} Hundred',
    if (rest > 0) _upTo99(rest),
  ];
  return parts.join(' ');
}

/// Whole number in words using the Indian system (thousand, lakh, crore).
String numberInWords(int n) {
  assert(n >= 0);
  if (n == 0) return 'Zero';
  var rest = n;
  final crore = rest ~/ 10000000;
  rest %= 10000000;
  final lakh = rest ~/ 100000;
  rest %= 100000;
  final thousand = rest ~/ 1000;
  rest %= 1000;
  final parts = <String>[
    if (crore > 0) '${numberInWords(crore)} Crore',
    if (lakh > 0) '${_upTo99(lakh)} Lakh',
    if (thousand > 0) '${_upTo99(thousand)} Thousand',
    if (rest > 0) _upTo999(rest),
  ];
  return parts.join(' ');
}

/// 23977600 -> "Rupees Two Lakh Thirty Nine Thousand Seven Hundred Seventy Six Only".
String amountInWords(int paise) {
  final abs = paise.abs();
  final rupees = abs ~/ 100;
  final fraction = abs % 100;
  final buffer = StringBuffer('Rupees ${numberInWords(rupees)}');
  if (fraction > 0) buffer.write(' and ${_upTo99(fraction)} Paise');
  buffer.write(' Only');
  return buffer.toString();
}
