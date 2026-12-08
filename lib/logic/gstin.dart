/// GSTIN helpers: format check, check digit and the state it belongs to.
library;

const _codePoints = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
final _gstinPattern = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');

const Map<String, String> gstStates = {
  '01': 'Jammu and Kashmir',
  '02': 'Himachal Pradesh',
  '03': 'Punjab',
  '04': 'Chandigarh',
  '05': 'Uttarakhand',
  '06': 'Haryana',
  '07': 'Delhi',
  '08': 'Rajasthan',
  '09': 'Uttar Pradesh',
  '10': 'Bihar',
  '11': 'Sikkim',
  '12': 'Arunachal Pradesh',
  '13': 'Nagaland',
  '14': 'Manipur',
  '15': 'Mizoram',
  '16': 'Tripura',
  '17': 'Meghalaya',
  '18': 'Assam',
  '19': 'West Bengal',
  '20': 'Jharkhand',
  '21': 'Odisha',
  '22': 'Chhattisgarh',
  '23': 'Madhya Pradesh',
  '24': 'Gujarat',
  '25': 'Daman and Diu',
  '26': 'Dadra and Nagar Haveli and Daman and Diu',
  '27': 'Maharashtra',
  '28': 'Andhra Pradesh (old)',
  '29': 'Karnataka',
  '30': 'Goa',
  '31': 'Lakshadweep',
  '32': 'Kerala',
  '33': 'Tamil Nadu',
  '34': 'Puducherry',
  '35': 'Andaman and Nicobar Islands',
  '36': 'Telangana',
  '37': 'Andhra Pradesh',
  '38': 'Ladakh',
  '97': 'Other Territory',
  '99': 'Centre Jurisdiction',
};

enum GstinStatus { empty, valid, badFormat, badState, badCheckDigit }

String normalizeGstin(String input) =>
    input.toUpperCase().replaceAll(RegExp(r'\s'), '');

String _checkDigit(String first14) {
  var factor = 2;
  var sum = 0;
  for (var i = first14.length - 1; i >= 0; i--) {
    final product = factor * _codePoints.indexOf(first14[i]);
    factor = factor == 2 ? 1 : 2;
    sum += product ~/ 36 + product % 36;
  }
  return _codePoints[(36 - sum % 36) % 36];
}

GstinStatus checkGstin(String input) {
  final gstin = normalizeGstin(input);
  if (gstin.isEmpty) return GstinStatus.empty;
  if (!_gstinPattern.hasMatch(gstin)) return GstinStatus.badFormat;
  if (!gstStates.containsKey(gstin.substring(0, 2))) {
    return GstinStatus.badState;
  }
  if (_checkDigit(gstin.substring(0, 14)) != gstin[14]) {
    return GstinStatus.badCheckDigit;
  }
  return GstinStatus.valid;
}

/// Error text for a form field, or null when the value is fine (or empty).
String? gstinError(String input) {
  switch (checkGstin(input)) {
    case GstinStatus.empty:
    case GstinStatus.valid:
      return null;
    case GstinStatus.badFormat:
      return 'Should look like 27ABCDE1234F1Z0 (15 characters)';
    case GstinStatus.badState:
      return 'The first two digits are not a state code';
    case GstinStatus.badCheckDigit:
      return 'Last character doesn\'t match: please re-check the number';
  }
}

/// Two-digit state code of a valid-looking GSTIN, otherwise null.
String? gstinStateCode(String input) {
  final gstin = normalizeGstin(input);
  if (gstin.length < 2) return null;
  final code = gstin.substring(0, 2);
  return gstStates.containsKey(code) ? code : null;
}

String? gstinStateName(String input) {
  final code = gstinStateCode(input);
  return code == null ? null : gstStates[code];
}
