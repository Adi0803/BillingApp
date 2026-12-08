import 'package:billing_app/data/models.dart';
import 'package:billing_app/logic/bill_math.dart';
import 'package:billing_app/logic/gstin.dart';
import 'package:billing_app/logic/money.dart';
import 'package:billing_app/logic/product_search.dart';
import 'package:flutter_test/flutter_test.dart';

BillLine line(String code, int qty, int ratePaise, {int gstBp = 1800}) =>
    BillLine(code: code, name: code, unit: 'FEET', qty: qty, ratePaise: ratePaise, gstBp: gstBp);

BillTotals totalsOf(List<BillLine> lines, TaxMode mode) => computeTotals(
    lines.map((l) => (amountPaise: l.amountPaise, gstBp: l.gstBp)), mode);

void main() {
  group('sample invoice KB000399', () {
    final lines = [
      line('BODR5', 740, 11000),
      line('PVC140', 140, 35000),
      line('PVC180', 23, 40000),
      line('BODR6', 384, 10000),
      line('PVC180', 63, 40000),
    ];

    test('line amounts', () {
      expect(lines.map((l) => formatPaise(l.amountPaise)).toList(),
          ['81,400.00', '49,000.00', '9,200.00', '38,400.00', '25,200.00']);
    });

    test('IGST totals match the paper invoice', () {
      final t = totalsOf(lines, TaxMode.inter);
      expect(formatPaise(t.subtotal), '2,03,200.00');
      expect(formatPaise(t.igst), '36,576.00');
      expect(t.cgst + t.sgst, 0);
      expect(formatPaise(t.roundOff), '0.00');
      expect(formatPaise(t.grandTotal), '2,39,776.00');
      expect(t.igstLabel, 'IGST @18%');
      expect(amountInWords(t.grandTotal),
          'Rupees Two Lakh Thirty Nine Thousand Seven Hundred Seventy Six Only');
    });

    test('same bill within the state splits into CGST + SGST', () {
      final t = totalsOf(lines, TaxMode.intra);
      expect(formatPaise(t.cgst), '18,288.00');
      expect(formatPaise(t.sgst), '18,288.00');
      expect(t.igst, 0);
      expect(t.cgstLabel, 'CGST @9%');
      expect(formatPaise(t.grandTotal), '2,39,776.00');
    });
  });

  group('rounding', () {
    test('odd paise: CGST and SGST are each rounded', () {
      final intra = totalsOf([line('A', 1, 10005)], TaxMode.intra);
      expect(intra.cgst, 900);
      expect(intra.sgst, 900);
      expect(intra.grandTotal, 11800);
      expect(intra.roundOff, -5);
      final inter = totalsOf([line('A', 1, 10005)], TaxMode.inter);
      expect(inter.igst, 1801);
      expect(inter.roundOff, -6);
    });

    test('50 paise rounds the total up', () {
      final t = totalsOf([line('A', 1, 10050, gstBp: 0)], TaxMode.intra);
      expect(t.taxable, isFalse);
      expect(t.grandTotal, 10100);
      expect(t.roundOff, 50);
    });

    test('mixed rates: tax per rate group, label without a rate', () {
      final t = totalsOf(
          [line('A', 1, 10000, gstBp: 1800), line('B', 1, 10000, gstBp: 500)],
          TaxMode.inter);
      expect(t.igst, 1800 + 500);
      expect(t.singleRateBp, isNull);
      expect(t.igstLabel, 'IGST');
    });

    test('empty bill', () {
      final t = totalsOf(const [], TaxMode.intra);
      expect(t.grandTotal, 0);
      expect(t.taxable, isFalse);
    });
  });

  group('money formatting', () {
    test('Indian grouping', () {
      expect(formatPaise(0), '0.00');
      expect(formatPaise(100), '1.00');
      expect(formatPaise(99999), '999.99');
      expect(formatPaise(100000), '1,000.00');
      expect(formatPaise(123456789012), '1,23,45,67,890.12');
      expect(formatPaise(-5), '-0.05');
      expect(formatPaise(23977600, symbol: true), '₹2,39,776.00');
      expect(formatPaiseShort(23977600), '₹2,39,776');
      expect(formatPaiseShort(11050), '₹110.50');
    });

    test('parsing rupees', () {
      expect(parseRupees('110'), 11000);
      expect(parseRupees('110.5'), 11050);
      expect(parseRupees('110.50'), 11050);
      expect(parseRupees('110.'), 11000);
      expect(parseRupees(' 1,234.5 '), 123450);
      expect(parseRupees('1.234'), isNull);
      expect(parseRupees('.'), isNull);
      expect(parseRupees(''), isNull);
      expect(parseRupees('abc'), isNull);
      expect(paiseToInput(11000), '110');
      expect(paiseToInput(11050), '110.50');
    });

    test('GST rates', () {
      expect(parseRate('18'), 1800);
      expect(parseRate('0.25'), 25);
      expect(parseRate('12.5'), 1250);
      expect(parseRate('101'), isNull);
      expect(formatRate(1800), '18');
      expect(formatRate(1250), '12.5');
      expect(formatRate(25), '0.25');
      expect(formatRate(900), '9');
    });
  });

  group('amount in words', () {
    test('edge cases', () {
      expect(numberInWords(0), 'Zero');
      expect(numberInWords(15), 'Fifteen');
      expect(numberInWords(100), 'One Hundred');
      expect(numberInWords(1000), 'One Thousand');
      expect(numberInWords(100000), 'One Lakh');
      expect(numberInWords(10000000), 'One Crore');
      expect(numberInWords(123456789),
          'Twelve Crore Thirty Four Lakh Fifty Six Thousand Seven Hundred Eighty Nine');
      expect(numberInWords(1000000000), 'One Hundred Crore');
      expect(amountInWords(0), 'Rupees Zero Only');
      expect(amountInWords(10105), 'Rupees One Hundred One and Five Paise Only');
    });
  });

  group('GSTIN', () {
    test('real numbers from the sample invoice are valid', () {
      expect(checkGstin('29AEDPB9029H1ZI'), GstinStatus.valid);
      expect(checkGstin('27ADQPW7083A1Z2'), GstinStatus.valid);
      expect(checkGstin('27abcde1234f1z0'), GstinStatus.valid);
    });

    test('mistakes are caught', () {
      expect(checkGstin(''), GstinStatus.empty);
      expect(checkGstin('29AEDPB9029H1ZJ'), GstinStatus.badCheckDigit);
      expect(checkGstin('29AEDPB9029H1Z'), GstinStatus.badFormat);
      expect(checkGstin('00AEDPB9029H1ZI'), GstinStatus.badState);
      expect(gstinError('29AEDPB9029H1ZI'), isNull);
      expect(gstinError('29AEDPB9029H1ZJ'), isNotNull);
    });

    test('state from the first two digits', () {
      expect(gstinStateName('29AEDPB9029H1ZI'), 'Karnataka');
      expect(gstinStateName('27ADQPW7083A1Z2'), 'Maharashtra');
      expect(gstinStateCode(''), isNull);
    });
  });

  group('product search', () {
    const products = [
      Product(code: 'BODR5', name: 'Borewell Drilling 5" Inch', unit: 'FEET', ratePaise: 11000),
      Product(code: 'BODR6', name: 'Borewell Drilling 6" Inch', unit: 'FEET', ratePaise: 10000),
      Product(code: 'PVC140', name: '140 MM PVC Casing Pipe', unit: 'FEET', ratePaise: 35000),
      Product(code: 'PVC180', name: '180 MM PVC Casing Pipe', unit: 'FEET', ratePaise: 40000),
      Product(code: 'WIRE2M', name: 'Copper Wire Spool', unit: 'METER', unitSize: 2, ratePaise: 18000),
    ];
    List<String> codes(String q) => searchProducts(products, q).map((p) => p.code).toList();

    test('codes first', () {
      expect(codes('bodr5'), ['BODR5']);
      expect(codes('BODR'), ['BODR5', 'BODR6']);
      expect(codes('pvc'), ['PVC140', 'PVC180']);
    });

    test('words in the name', () {
      expect(codes('pvc 180'), ['PVC180']);
      expect(codes('180mm'), ['PVC180']);
      expect(codes('casing'), ['PVC140', 'PVC180']);
      expect(codes('drilling 6'), ['BODR6']);
      expect(codes('copper'), ['WIRE2M']);
      expect(codes('zzz'), isEmpty);
      expect(codes('  '), hasLength(5));
    });

    test('unit label', () {
      expect(products[4].unitLabel, '2 METER');
      expect(products[0].unitLabel, 'FEET');
    });
  });
}
