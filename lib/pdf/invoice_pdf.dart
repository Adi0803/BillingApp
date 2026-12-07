import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import '../logic/bill_math.dart';
import '../logic/dates.dart';
import '../logic/gstin.dart';
import '../logic/money.dart';

/// Fonts and images the invoice needs. Kept separate from Flutter so the PDF
/// can be built (and tested) anywhere.
class InvoicePdfAssets {
  const InvoicePdfAssets({
    required this.regular,
    required this.bold,
    this.headerImage,
    this.stampImage,
  });

  final pw.Font regular;
  final pw.Font bold;
  final Uint8List? headerImage;
  final Uint8List? stampImage;
}

final _accent = PdfColor.fromHex('#B71C1C');
final _line = PdfColor.fromHex('#424242');
final _shade = PdfColor.fromHex('#F3E5E5');
const _border = 0.8;

/// Column widths of the items table: Sr, Description, HSN, QTY, UNIT, Rate, Amount.
const _flex = [5, 38, 11, 8, 10, 11, 15];
const _headers = ['Sr.', 'Product Description', 'HSN', 'QTY', 'UNIT', 'Rate', 'Amount'];

/// `Invoice_KB000400_GREENENVIRO_BIOSCIENCES_07.12.2026.pdf`
String invoiceFileName(Bill bill) {
  var customer = bill.custName
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (customer.length > 30) customer = customer.substring(0, 30);
  final parts = [
    'Invoice',
    bill.invoiceNo ?? 'DRAFT',
    if (customer.isNotEmpty) customer,
    dotDate(bill.invoiceDate),
  ];
  return '${parts.join('_')}.pdf';
}

/// Builds the A4 invoice. A bill that fits on one page gets the sample's
/// full-height table frame; longer bills flow onto more pages with the
/// table header repeated.
Future<Uint8List> buildInvoicePdf(Bill bill, InvoicePdfAssets assets) async {
  final layout = _InvoiceLayout(bill, assets);
  final trial = layout.document(singlePage: false, safetyGap: 36);
  final fitsOnePage = trial.document.pdfPageList.pages.length == 1;
  final document = fitsOnePage
      ? layout.document(singlePage: true)
      : layout.document(singlePage: false);
  return document.save();
}

class _InvoiceLayout {
  _InvoiceLayout(this.bill, this.assets)
      : shop = bill.shop ?? const ShopProfile(),
        totals = bill.totals;

  final Bill bill;
  final InvoicePdfAssets assets;
  final ShopProfile shop;
  final BillTotals totals;

  pw.TextStyle get _small => const pw.TextStyle(fontSize: 8);
  pw.TextStyle get _body => const pw.TextStyle(fontSize: 9);
  pw.TextStyle get _bold => pw.TextStyle(fontSize: 9, font: assets.bold);

  pw.Document document({required bool singlePage, double safetyGap = 0}) {
    final doc = pw.Document(
      title: 'Invoice ${bill.invoiceNo ?? ''}',
      author: shop.name,
      creator: 'BillingApp',
    );
    final theme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(26, 22, 26, 22),
      theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
    );

    if (singlePage) {
      doc.addPage(pw.Page(
        pageTheme: theme,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _band(),
            _framed(_header()),
            _framed(_party()),
            pw.Expanded(child: _itemsFrame()),
            _framed(_totals()),
            _framed(_signatureBlock()),
            _footer(),
            _band(),
          ],
        ),
      ));
      return doc;
    }

    doc.addPage(pw.MultiPage(
      pageTheme: theme,
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 6),
        child: pw.Text(
          '${bill.invoiceNo ?? ''}  ·  Page ${context.pageNumber} of ${context.pagesCount}',
          style: _small,
        ),
      ),
      build: (context) => [
        _band(),
        _framed(_header()),
        _framed(_party()),
        _itemsTable(),
        _framed(_totals()),
        _framed(_signatureBlock()),
        _footer(),
        _band(),
        if (safetyGap > 0) pw.SizedBox(height: safetyGap),
      ],
    ));
    return doc;
  }

  pw.Widget _band() => pw.Container(height: 6, color: _accent);

  /// Left and right rules so stacked blocks read as one bordered sheet.
  pw.Widget _framed(pw.Widget child) => pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border(
            left: pw.BorderSide(color: _line, width: _border),
            right: pw.BorderSide(color: _line, width: _border),
            bottom: pw.BorderSide(color: _line, width: _border),
          ),
        ),
        child: child,
      );

  pw.Widget _header() {
    final image = assets.headerImage;
    if (image != null) {
      return pw.Padding(
        padding: const pw.EdgeInsets.all(4),
        child: pw.ConstrainedBox(
          constraints: const pw.BoxConstraints(maxHeight: 150),
          child: pw.Image(pw.MemoryImage(image), fit: pw.BoxFit.contain),
        ),
      );
    }
    return pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: pw.Column(
        children: [
          if (shop.phones.isNotEmpty)
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text('Mob. : ${shop.phones}', style: _bold),
            ),
          pw.SizedBox(height: 4),
          pw.Text(
            shop.name.isEmpty ? 'YOUR SHOP NAME' : shop.name.toUpperCase(),
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                fontSize: 26, font: assets.bold, color: _accent, letterSpacing: 0.5),
          ),
          pw.SizedBox(height: 3),
          pw.Container(height: 1.2, width: 280, color: _accent),
          pw.SizedBox(height: 5),
          pw.Text('TAX INVOICE',
              style: pw.TextStyle(fontSize: 10, font: assets.bold, letterSpacing: 2)),
        ],
      ),
    );
  }

  pw.Widget _party() {
    final state = gstinStateName(bill.custGstin);
    final left = pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('BILL TO', style: pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
          pw.SizedBox(height: 2),
          pw.Text(bill.custName, style: pw.TextStyle(fontSize: 10, font: assets.bold)),
          if (bill.custAddress.isNotEmpty) pw.Text(bill.custAddress, style: _body),
          if (bill.custGstin.isNotEmpty)
            pw.Text('GST NO. ${bill.custGstin}${state == null ? '' : '  ($state)'}',
                style: _body),
          if (bill.custPhone.isNotEmpty) pw.Text('PH.NO.: ${bill.custPhone}', style: _body),
        ],
      ),
    );

    pw.Widget pair(String label, String value) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(text: '$label ', style: _body),
              pw.TextSpan(text: value, style: _bold),
            ]),
          ),
        );

    final right = pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(children: [
            pw.Expanded(child: pair('Invoice No.', bill.invoiceNo ?? '-')),
            pw.Expanded(child: pair('Date :', slashDate(bill.invoiceDate))),
          ]),
          pw.Row(children: [
            pw.Expanded(child: pair('PO No. :', bill.poNo.isEmpty ? 'NA' : bill.poNo)),
            pw.Expanded(
                child: bill.poDate == null
                    ? pw.SizedBox()
                    : pair('Date :', slashDate(bill.poDate!))),
          ]),
          if (bill.site.isNotEmpty) pair('LOCATION :', bill.site.toUpperCase()),
        ],
      ),
    );

    // Split matches the table so the rules line up: Sr+Description+HSN | rest.
    return _twoColumns(left, right, 54, 44);
  }

  /// Two cells with a full-height rule between them. A one-row table is used
  /// because rows that stretch their children can't be laid out in a
  /// multi-page document.
  pw.Widget _twoColumns(pw.Widget left, pw.Widget right, int leftFlex, int rightFlex) =>
      pw.Table(
        columnWidths: {
          0: pw.FlexColumnWidth(leftFlex.toDouble()),
          1: pw.FlexColumnWidth(rightFlex.toDouble()),
        },
        border: pw.TableBorder(verticalInside: pw.BorderSide(color: _line, width: _border)),
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
        children: [pw.TableRow(children: [left, right])],
      );

  List<String> _cells(int index, BillLine line) => [
        '${index + 1}',
        line.name,
        line.hsn,
        '${line.qty}',
        line.unitLabel,
        formatPaise(line.ratePaise),
        formatPaise(line.amountPaise),
      ];

  static const _align = [
    pw.TextAlign.center,
    pw.TextAlign.left,
    pw.TextAlign.center,
    pw.TextAlign.center,
    pw.TextAlign.center,
    pw.TextAlign.right,
    pw.TextAlign.right,
  ];

  pw.Widget _cell(String text, int column, {bool header = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: pw.Text(
          text,
          textAlign: header ? pw.TextAlign.center : _align[column],
          style: header || column == 1 || column == 6 ? _bold : _body,
        ),
      );

  pw.Widget _row(List<String> texts, {bool header = false}) => pw.Container(
        decoration: header
            ? pw.BoxDecoration(
                color: _shade,
                border: pw.Border(bottom: pw.BorderSide(color: _line, width: _border)),
              )
            : null,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < texts.length; c++)
              pw.Expanded(flex: _flex[c], child: _cell(texts[c], c, header: header)),
          ],
        ),
      );

  /// One-page layout: the column rules run down to the totals like the
  /// printed sample.
  pw.Widget _itemsFrame() {
    final rules = pw.Row(
      children: [
        for (var c = 0; c < _flex.length; c++)
          pw.Expanded(
            flex: _flex[c],
            child: pw.Container(
              decoration: c == _flex.length - 1
                  ? null
                  : pw.BoxDecoration(
                      border: pw.Border(right: pw.BorderSide(color: _line, width: _border))),
            ),
          ),
      ],
    );
    return _framed(pw.Stack(
      fit: pw.StackFit.expand,
      children: [
        rules,
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _row(_headers, header: true),
            for (var i = 0; i < bill.lines.length; i++) _row(_cells(i, bill.lines[i])),
          ],
        ),
      ],
    ));
  }

  /// Multi-page layout: a regular table whose header repeats on every page.
  pw.Widget _itemsTable() {
    final side = pw.BorderSide(color: _line, width: _border);
    return pw.Table(
      border: pw.TableBorder(left: side, right: side, bottom: side, verticalInside: side),
      columnWidths: {
        for (var c = 0; c < _flex.length; c++) c: pw.FlexColumnWidth(_flex[c].toDouble()),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: pw.BoxDecoration(
            color: _shade,
            border: pw.Border(bottom: side, top: side),
          ),
          children: [for (var c = 0; c < _headers.length; c++) _cell(_headers[c], c, header: true)],
        ),
        for (var i = 0; i < bill.lines.length; i++)
          pw.TableRow(children: [
            for (final (c, text) in _cells(i, bill.lines[i]).indexed) _cell(text, c),
          ]),
      ],
    );
  }

  pw.Widget _totals() {
    pw.Widget amountRow(String label, int paise, {bool strong = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
          child: pw.Row(children: [
            pw.Expanded(
              child: pw.Text(label,
                  style: strong ? pw.TextStyle(fontSize: 11, font: assets.bold) : _bold),
            ),
            pw.Text(formatPaise(paise),
                style: strong ? pw.TextStyle(fontSize: 11, font: assets.bold) : _bold),
          ]),
        );

    final rows = <pw.Widget>[
      amountRow('SUB TOTAL', totals.subtotal),
      if (totals.taxable && totals.mode == TaxMode.intra) ...[
        amountRow(totals.cgstLabel, totals.cgst),
        amountRow(totals.sgstLabel, totals.sgst),
      ],
      if (totals.taxable && totals.mode == TaxMode.inter)
        amountRow(totals.igstLabel, totals.igst),
      amountRow('ROUND OFF', totals.roundOff),
      pw.Divider(color: _line, thickness: 0.6, height: 6),
      amountRow('GRAND TOTAL', totals.grandTotal, strong: true),
    ];

    return _twoColumns(
      pw.Padding(
        padding: const pw.EdgeInsets.all(6),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.end,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Amount in words:', style: _small),
            pw.Text(amountInWords(totals.grandTotal), style: _bold),
          ],
        ),
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(8, 5, 6, 5),
        child: pw.Column(children: rows),
      ),
      62, // Sr+Description+HSN+QTY, so the rule lines up with the table
      36,
    );
  }

  pw.Widget _signatureBlock() {
    final bank = [
      if (shop.bankName.isNotEmpty) 'Bank Name : ${shop.bankName}',
      if (shop.accountNo.isNotEmpty) 'Account No : ${shop.accountNo}',
      if (shop.ifsc.isNotEmpty) 'IFSC Code : ${shop.ifsc}',
      if (shop.branch.isNotEmpty) 'Branch : ${shop.branch}',
    ];
    final stamp = assets.stampImage;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 60,
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(6),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (shop.gstin.isNotEmpty)
                  pw.Text('COMPANY GSTIN : ${shop.gstin}',
                      style: pw.TextStyle(fontSize: 10, font: assets.bold)),
                if (bank.isNotEmpty) ...[
                  pw.SizedBox(height: 6),
                  pw.Text('Bank Details', style: _bold),
                  for (final line in bank) pw.Text(line, style: _small),
                ],
              ],
            ),
          ),
        ),
        pw.Expanded(
          flex: 40,
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(6),
            child: pw.Column(
              children: [
                pw.Text('For ${shop.name.isEmpty ? 'YOUR SHOP' : shop.name.toUpperCase()}',
                    textAlign: pw.TextAlign.center, style: _bold),
                pw.SizedBox(height: 4),
                pw.SizedBox(
                  height: 62,
                  child: stamp == null
                      ? null
                      : pw.Image(pw.MemoryImage(stamp), fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(height: 4),
                pw.Text('Authorised Signatory', style: _bold),
              ],
            ),
          ),
        ),
      ],
    );
  }

  pw.Widget _footer() {
    final contact = [
      if (shop.email.isNotEmpty) 'Email: ${shop.email}',
      if (shop.website.isNotEmpty) 'Web: ${shop.website}',
    ].join('   |   ');
    final lines = [
      if (shop.footer.isNotEmpty) shop.footer,
      if (shop.address.isNotEmpty) 'Address: ${shop.address}',
      if (contact.isNotEmpty) contact,
    ];
    if (lines.isEmpty) return pw.SizedBox(height: 4);
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Column(
        children: [
          for (final (i, text) in lines.indexed)
            pw.Text(
              text,
              textAlign: pw.TextAlign.center,
              style: i == 0 && shop.footer.isNotEmpty
                  ? pw.TextStyle(fontSize: 8.5, font: assets.bold, color: _accent)
                  : _small,
            ),
        ],
      ),
    );
  }
}
