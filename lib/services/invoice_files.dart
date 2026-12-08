import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart' show PdfRaster, Printing;
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../logic/money.dart';
import '../pdf/invoice_pdf.dart';
import 'file_store.dart';

/// Builds invoice PDFs and hands them to other apps: share (WhatsApp...),
/// save to the phone, or print.
class InvoiceFiles {
  InvoiceFiles(this.files);

  final FileStore files;
  Future<({pw.Font regular, pw.Font bold})>? _fonts;

  Future<Uint8List> pdf(Bill bill) async {
    final fonts = await (_fonts ??= _loadFonts());
    final shop = bill.shop ?? const ShopProfile();
    return buildInvoicePdf(
      bill,
      InvoicePdfAssets(
        regular: fonts.regular,
        bold: fonts.bold,
        headerImage: await files.read(shop.headerImagePath),
        stampImage: await files.read(shop.stampImagePath),
      ),
    );
  }

  static Future<({pw.Font regular, pw.Font bold})> _loadFonts() async => (
        regular: pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf')),
        bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
      );

  /// Opens the share sheet (WhatsApp, Gmail, Drive...). True when the user
  /// picked an app.
  Future<bool> share(Bill bill, Uint8List pdf) async {
    final file = await writeShareFile(invoiceFileName(bill), pdf);
    final shopName = bill.shop?.name ?? '';
    final result = await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'application/pdf')],
      subject: 'Invoice ${bill.invoiceNo ?? ''}',
      text: [
        'Invoice ${bill.invoiceNo ?? ''}',
        formatPaise(bill.totals.grandTotal, symbol: true),
        if (shopName.isNotEmpty) shopName,
      ].join(' · '),
    ));
    return result.status == ShareResultStatus.success;
  }

  /// Android's "Save as" screen (phone storage, Downloads, Drive...). True
  /// when the file was saved.
  Future<bool> saveToPhone(Bill bill, Uint8List pdf) async {
    final uri = await FilePicker.saveFile(
      fileName: invoiceFileName(bill),
      bytes: pdf,
      mimeType: 'application/pdf',
    );
    return uri != null;
  }

  /// The pages as images, for the preview.
  Stream<PdfRaster> rasterize(Uint8List pdf, {required double dpi}) =>
      Printing.raster(pdf, dpi: dpi);

  Future<void> printPdf(Bill bill, Uint8List pdf) =>
      Printing.layoutPdf(onLayout: (_) async => pdf, name: invoiceFileName(bill));
}

/// Writes [bytes] to a temporary file named [name] so other apps can read it.
Future<File> writeShareFile(String name, Uint8List bytes) async {
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
  await dir.create(recursive: true);
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes, flush: true);
  return file;
}
