/// Bill totals: subtotal, GST, round-off and grand total, all in paise.
library;

import 'money.dart';

/// intra = same state (CGST + SGST), inter = other state (IGST).
enum TaxMode { intra, inter }

TaxMode taxModeFromName(String? name) =>
    name == TaxMode.inter.name ? TaxMode.inter : TaxMode.intra;

class BillTotals {
  const BillTotals({
    required this.mode,
    required this.subtotal,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.roundOff,
    required this.grandTotal,
    required this.taxable,
    required this.singleRateBp,
  });

  final TaxMode mode;
  final int subtotal;
  final int cgst;
  final int sgst;
  final int igst;

  /// Added to reach a whole-rupee total; can be negative.
  final int roundOff;
  final int grandTotal;

  /// True when at least one line carries GST.
  final bool taxable;

  /// The GST rate when every taxed line uses the same one, for labels like
  /// "IGST @18%". Null for mixed rates or no tax.
  final int? singleRateBp;

  int get tax => cgst + sgst + igst;

  String get cgstLabel => _label('CGST', 2);
  String get sgstLabel => _label('SGST', 2);
  String get igstLabel => _label('IGST', 1);

  String _label(String name, int split) {
    final rate = singleRateBp;
    if (rate == null) return name;
    return '$name @${formatRate(rate ~/ split)}%';
  }
}

/// GST is worked out per rate group on the summed value, which matches how
/// the sample invoice was calculated (2,03,200 x 18% = 36,576).
BillTotals computeTotals(
  Iterable<({int amountPaise, int gstBp})> lines,
  TaxMode mode,
) {
  var subtotal = 0;
  final byRate = <int, int>{};
  for (final line in lines) {
    subtotal += line.amountPaise;
    if (line.gstBp > 0) {
      byRate.update(line.gstBp, (sum) => sum + line.amountPaise,
          ifAbsent: () => line.amountPaise);
    }
  }

  var cgst = 0, sgst = 0, igst = 0;
  byRate.forEach((rateBp, value) {
    if (mode == TaxMode.inter) {
      igst += divRound(value * rateBp, 10000);
    } else {
      final half = divRound(value * rateBp, 20000);
      cgst += half;
      sgst += half;
    }
  });

  final beforeRounding = subtotal + cgst + sgst + igst;
  final grandTotal = divRound(beforeRounding, 100) * 100;

  return BillTotals(
    mode: mode,
    subtotal: subtotal,
    cgst: cgst,
    sgst: sgst,
    igst: igst,
    roundOff: grandTotal - beforeRounding,
    grandTotal: grandTotal,
    taxable: byRate.isNotEmpty,
    singleRateBp: byRate.length == 1 ? byRate.keys.single : null,
  );
}
