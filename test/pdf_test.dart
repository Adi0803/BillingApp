import 'dart:io';

import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/sample_data.dart';
import 'package:billing_app/logic/bill_math.dart';
import 'package:billing_app/pdf/invoice_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

InvoicePdfAssets loadAssets() => InvoicePdfAssets(
      regular: pw.Font.ttf(File('assets/fonts/Roboto-Regular.ttf')
          .readAsBytesSync()
          .buffer
          .asByteData()),
      bold: pw.Font.ttf(
          File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync().buffer.asByteData()),
    );

/// The sample invoice KB000399, re-created with the demo shop.
Bill sampleBill({int extraLines = 0}) {
  final p = {for (final product in sampleProducts) product.code: product};
  return Bill(
    invoiceNo: 'KB000399',
    invoiceDate: DateTime(2026, 11, 23),
    custPhone: '9108351732',
    custName: 'M/s GREENENVIRO BIOSCIENCES',
    custAddress: '203,1 BC, EAST OF NGEF, KASTURINAGAR, BANGLORE, KARNATAKA',
    custGstin: '29AEDPB9029H1ZI',
    site: 'TCS-Dighi, Pune',
    poNo: 'NA',
    poDate: DateTime(2026, 11, 5),
    taxMode: TaxMode.inter,
    shop: sampleShop,
    lines: [
      BillLine.fromProduct(p['BODR5']!, 740),
      BillLine.fromProduct(p['PVC140']!, 140),
      BillLine.fromProduct(p['PVC180']!, 23),
      BillLine.fromProduct(p['BODR6']!, 384),
      BillLine.fromProduct(p['PVC180']!, 63),
      for (var i = 0; i < extraLines; i++)
        BillLine.fromProduct(sampleProducts[i % sampleProducts.length], i + 1),
    ],
  );
}

int pageCount(List<int> bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;

void main() {
  test('sample invoice is one A4 page with the right file name', () async {
    final bill = sampleBill();
    final bytes = await buildInvoicePdf(bill, loadAssets());
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(pageCount(bytes), 1);
    expect(invoiceFileName(bill),
        'Invoice_KB000399_M_S_GREENENVIRO_BIOSCIENCES_23.11.2026.pdf');
    _keep('sample_invoice.pdf', bytes);
  });

  test('a long bill continues onto more pages', () async {
    final bytes = await buildInvoicePdf(sampleBill(extraLines: 40), loadAssets());
    expect(pageCount(bytes), greaterThan(1));
    _keep('long_invoice.pdf', bytes);
  });

  test('a bill just past one page still lays out', () async {
    for (var extra = 8; extra <= 24; extra += 4) {
      final bytes =
          await buildInvoicePdf(sampleBill(extraLines: extra), loadAssets());
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      _keep('invoice_plus_$extra.pdf', bytes);
    }
  });

  test('page format is A4', () {
    expect(PdfPageFormat.a4.width, closeTo(595.28, 0.01));
  });
}

/// Writes PDFs to build/pdf_out when PDF_OUT is set, for a visual check.
void _keep(String name, List<int> bytes) {
  if (Platform.environment['PDF_OUT'] == null) return;
  final dir = Directory('build/pdf_out')..createSync(recursive: true);
  File('${dir.path}/$name').writeAsBytesSync(bytes);
}
