/// Backup files: everything in the app in one zip file, and an import that
/// adds only what this phone is missing.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../logic/bill_math.dart';
import '../logic/dates.dart';
import '../services/file_store.dart';
import '../services/images.dart';
import 'bill_repo.dart';
import 'models.dart';
import 'sample_data.dart';
import 'settings_repo.dart';

const backupAppName = 'BillingApp';
const backupFormat = 1;
const _jsonName = 'backup.json';

/// No backup of this app comes close: 10,000 bills is about 3 MB.
const maxBackupBytes = 200 * 1024 * 1024;
const _maxJsonBytes = 150 * 1024 * 1024;
const _maxImageBytes = 20 * 1024 * 1024;

/// Runs heavy work (zipping, reading a backup) off the main thread, so the
/// screen never freezes. Widget tests swap in a version that runs in place.
@visibleForTesting
Future<R> Function<M, R>(ComputeCallback<M, R> callback, M message) runInBackground = compute;

/// BillingApp-backup-2026-12-07.zip
String backupFileName(DateTime day) => 'BillingApp-backup-${isoDate(day)}.zip';

/// Why a file can't be imported, in words for the shop owner.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  static const notBackup = BackupFormatException(
    "This file isn't a BillingApp backup. Choose a file whose name starts "
    'with BillingApp-backup.',
  );
  static const damaged = BackupFormatException(
    "This backup file is damaged and can't be used. Try another copy of it.",
  );
  static const tooNew = BackupFormatException(
    'This backup was made by a newer version of BillingApp. Update the app '
    'on this phone, then import it again.',
  );
  static const tooBig = BackupFormatException(
    'This file is far too big to be a BillingApp backup.',
  );

  final String message;

  @override
  String toString() => message;
}

/// An item with the times it was created and last changed (milliseconds).
typedef Stamped<T> = ({T item, int createdAt, int updatedAt});

/// A generated bill from a backup. Its customer and products are named by
/// phone number and product code, so it can be linked up on another phone.
class BackupBill {
  const BackupBill({
    required this.bill,
    required this.customerPhone,
    required this.productCodes,
    required this.updatedAt,
  });

  final Bill bill;

  /// Phone number of the customer the bill belonged to, when there was one.
  final String? customerPhone;

  /// Code of the product behind each line, when there was one.
  final List<String?> productCodes;
  final int updatedAt;

  String get invoiceNo => bill.invoiceNo!;
  int get createdAt => bill.createdAt!.millisecondsSinceEpoch;
}

/// What a backup file holds, checked and ready to import.
class BackupContents {
  const BackupContents({
    required this.createdAt,
    required this.shop,
    required this.nextInvoiceNo,
    required this.products,
    required this.customers,
    required this.bills,
    required this.images,
  });

  final DateTime createdAt;

  /// Null when the shop details were never filled in on that phone.
  final ShopProfile? shop;
  final int nextInvoiceNo;
  final List<Stamped<Product>> products;
  final List<Stamped<Customer>> customers;
  final List<BackupBill> bills;

  /// Letterhead and stamp images by their stored path (images/...).
  final Map<String, Uint8List> images;
}

// ---------------------------------------------------------------------------
// Making a backup

const _productFields = [
  'code', 'name', 'unit', 'unit_size', 'rate_paise', 'hsn', 'gst_bp', //
  'created_at', 'updated_at',
];
const _customerFields = ['phone', 'name', 'address', 'gstin', 'created_at', 'updated_at'];
const _billFields = [
  'invoice_no', 'invoice_date', 'cust_phone', 'cust_name', 'cust_address', //
  'cust_gstin', 'site', 'po_no', 'po_date', 'tax_mode', 'subtotal_paise',
  'tax_paise', 'round_off_paise', 'total_paise', 'created_at', 'updated_at',
];
const _lineFields = [
  'code', 'name', 'unit', 'unit_size', 'hsn', 'qty', 'rate_paise', 'gst_bp', //
  'amount_paise',
];

/// Makes the backup file: products, customers, bills, shop details, the next
/// invoice number and the images. The zip is built in the background.
Future<Uint8List> createBackup(DatabaseExecutor db, FileStore files, {DateTime? now}) async {
  final data = await backupData(db, now: now ?? DateTime.now());
  final images = <String, Uint8List>{};
  for (final path in files.listImages()) {
    final bytes = await files.read(path);
    if (bytes != null) images[path] = bytes;
  }
  return runInBackground(_zip, (data: data, images: images));
}

Uint8List _zip(({Map<String, Object?> data, Map<String, Uint8List> images}) input) {
  final archive = Archive()
    ..addFile(ArchiveFile.string(_jsonName, const JsonEncoder.withIndent(' ').convert(input.data)));
  for (final MapEntry(key: path, value: bytes) in input.images.entries) {
    // PNG and JPG are compressed already.
    archive.addFile(ArchiveFile.bytes(path, bytes)..compression = CompressionType.none);
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Everything in the database, as the backup.json file holds it.
Future<Map<String, Object?>> backupData(DatabaseExecutor db, {required DateTime now}) async {
  final settings = SettingsRepo(db);
  final shop = await settings.get(kvShop);
  final products = await db.query('products', orderBy: 'id');
  final customers = await db.query('customers', orderBy: 'id');
  final bills = await db.rawQuery('''
    SELECT b.*, c.phone AS customer_phone
    FROM bills b LEFT JOIN customers c ON c.id = b.customer_id
    ORDER BY b.id''');
  final lines = await db.rawQuery('''
    SELECT l.*, p.code AS product_code
    FROM bill_lines l LEFT JOIN products p ON p.id = l.product_id
    ORDER BY l.bill_id, l.position''');
  final linesByBill = <int, List<Map<String, Object?>>>{};
  for (final line in lines) {
    (linesByBill[line['bill_id'] as int] ??= []).add({
      for (final key in _lineFields) key: line[key],
      'product_code': line['product_code'],
    });
  }
  return {
    'app': backupAppName,
    'format': backupFormat,
    'created_at': now.toIso8601String(),
    'shop': shop == null ? null : jsonDecode(shop),
    'next_invoice_no': await settings.nextInvoiceNumber(),
    'products': [
      for (final p in products) {for (final key in _productFields) key: p[key]},
    ],
    'customers': [
      for (final c in customers) {for (final key in _customerFields) key: c[key]},
    ],
    'bills': [
      for (final b in bills)
        {
          for (final key in _billFields) key: b[key],
          'customer_phone': b['customer_phone'],
          'shop': jsonDecode(b['shop_json'] as String),
          'lines': linesByBill[b['id'] as int] ?? const <Object?>[],
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// Reading a backup

/// [parseBackup], off the main thread.
Future<BackupContents> readBackup(Uint8List bytes) => runInBackground(parseBackup, bytes);

/// Opens and checks a backup file. Throws [BackupFormatException] when the
/// file can't be used.
BackupContents parseBackup(Uint8List bytes) {
  if (bytes.length > maxBackupBytes) throw BackupFormatException.tooBig;
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Object {
    throw BackupFormatException.notBackup;
  }
  final jsonFile = archive.findFile(_jsonName);
  if (jsonFile == null || !jsonFile.isFile) throw BackupFormatException.notBackup;
  if (jsonFile.size > _maxJsonBytes) throw BackupFormatException.damaged;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(jsonFile.content));
  } on Object {
    throw BackupFormatException.damaged;
  }
  if (json is! Map || json['app'] != backupAppName) throw BackupFormatException.notBackup;
  final format = json['format'];
  if (format is! int || format < 1) throw BackupFormatException.damaged;
  if (format > backupFormat) throw BackupFormatException.tooNew;
  try {
    final images = <String, Uint8List>{};
    for (final file in archive.files) {
      if (!file.isFile || !isStoredImagePath(file.name) || file.size > _maxImageBytes) continue;
      final content = file.content;
      if (sniffImage(content) != null) images[file.name] = content;
    }
    return _contents(json.cast<String, Object?>(), images);
  } on BackupFormatException {
    rethrow;
  } on Object {
    // A missing field, or a value of the wrong kind.
    throw BackupFormatException.damaged;
  }
}

void _check(bool ok) {
  if (!ok) throw BackupFormatException.damaged;
}

Map<String, Object?> _map(Object? value) => (value as Map).cast<String, Object?>();

BackupContents _contents(Map<String, Object?> json, Map<String, Uint8List> images) {
  final products = <Stamped<Product>>[];
  final codes = <String>{};
  for (final raw in json['products'] as List) {
    final row = _map(raw);
    final product = Product.fromMap({...row, 'id': null});
    _check(product.code.trim().isNotEmpty && codes.add(product.code.toUpperCase()));
    _check(product.unitSize >= 1 && product.ratePaise >= 0 && product.gstBp >= 0);
    products.add((item: product, createdAt: row['created_at'] as int, updatedAt: row['updated_at'] as int));
  }

  final customers = <Stamped<Customer>>[];
  final phones = <String>{};
  for (final raw in json['customers'] as List) {
    final row = _map(raw);
    final customer = Customer.fromMap({...row, 'id': null});
    _check(customer.phone.isNotEmpty && phones.add(customer.phone));
    customers.add((item: customer, createdAt: row['created_at'] as int, updatedAt: row['updated_at'] as int));
  }

  final bills = <BackupBill>[];
  final numbers = <String>{};
  for (final raw in json['bills'] as List) {
    final row = _map(raw);
    final lines = <BillLine>[];
    final productCodes = <String?>[];
    for (final rawLine in row['lines'] as List) {
      final lineRow = _map(rawLine);
      final line = BillLine.fromJson({...lineRow, 'product_id': null});
      _check(line.qty >= 1 && line.unitSize >= 1 && line.ratePaise >= 0 && line.gstBp >= 0);
      lines.add(line);
      productCodes.add(lineRow['product_code'] as String?);
    }
    final invoiceNo = row['invoice_no'] as String;
    _check(invoiceNo.isNotEmpty && numbers.add(invoiceNo));
    final taxMode = row['tax_mode'] as String;
    _check(TaxMode.values.any((m) => m.name == taxMode));
    bills.add(BackupBill(
      bill: Bill(
        invoiceNo: invoiceNo,
        invoiceDate: parseIsoDate(row['invoice_date'] as String),
        custPhone: row['cust_phone'] as String,
        custName: row['cust_name'] as String,
        custAddress: row['cust_address'] as String,
        custGstin: row['cust_gstin'] as String,
        site: row['site'] as String,
        poNo: row['po_no'] as String,
        poDate: tryParseIsoDate(row['po_date'] as String?),
        taxMode: taxModeFromName(taxMode),
        taxModeManual: true,
        lines: lines,
        shop: ShopProfile.fromJson(_map(row['shop'])),
        createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      ),
      customerPhone: row['customer_phone'] as String?,
      productCodes: productCodes,
      updatedAt: row['updated_at'] as int,
    ));
  }

  final shop = json['shop'];
  return BackupContents(
    createdAt: DateTime.parse(json['created_at'] as String),
    shop: shop == null ? null : ShopProfile.fromJson(_map(shop)),
    nextInvoiceNo: json['next_invoice_no'] as int,
    products: products,
    customers: customers,
    bills: bills,
    images: images,
  );
}

// ---------------------------------------------------------------------------
// Importing

/// What importing a backup would add to this phone. Nothing already here is
/// changed: products are matched by code, customers by phone number and
/// bills by invoice number.
class ImportPlan {
  const ImportPlan({
    required this.backup,
    required this.products,
    required this.customers,
    required this.bills,
    required this.clashes,
    required this.copiesShop,
  });

  final BackupContents backup;
  final List<Stamped<Product>> products;
  final List<Stamped<Customer>> customers;
  final List<BackupBill> bills;

  /// Invoice numbers that a different bill already uses on this phone. Those
  /// bills are left out.
  final List<String> clashes;

  /// True when this phone has no shop details yet (or only the sample shop)
  /// and the backup has them.
  final bool copiesShop;

  bool get addsAnything =>
      products.isNotEmpty || customers.isNotEmpty || bills.isNotEmpty || copiesShop;
}

Future<ImportPlan> planImport(DatabaseExecutor db, BackupContents backup) async {
  final codes = {
    for (final row in await db.query('products', columns: ['code']))
      (row['code'] as String).toUpperCase(),
  };
  final phones = {
    for (final row in await db.query('customers', columns: ['phone'])) row['phone'] as String,
  };
  final billsHere = {
    for (final row in await db.query('bills',
        columns: ['invoice_no', 'invoice_date', 'cust_phone', 'total_paise', 'created_at']))
      row['invoice_no'] as String: row,
  };
  final newBills = <BackupBill>[];
  final clashes = <String>[];
  for (final bill in backup.bills) {
    final here = billsHere[bill.invoiceNo];
    if (here == null) {
      newBills.add(bill);
    } else if (!_sameBill(here, bill)) {
      clashes.add(bill.invoiceNo);
    }
  }
  final shopHere = await SettingsRepo(db).loadShop();
  final shopThere = backup.shop;
  return ImportPlan(
    backup: backup,
    products: [
      for (final p in backup.products)
        if (!codes.contains(p.item.code.toUpperCase())) p,
    ],
    customers: [
      for (final c in backup.customers)
        if (!phones.contains(c.item.phone)) c,
    ],
    bills: newBills,
    clashes: clashes,
    copiesShop: shopThere != null &&
        shopThere.isSet &&
        (!shopHere.isSet || isSampleShop(shopHere)) &&
        !_sameShop(shopThere, shopHere),
  );
}

bool _sameShop(ShopProfile a, ShopProfile b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson());

/// The same bill, perhaps edited since: made at the same moment, or with the
/// same date, customer and total.
bool _sameBill(Map<String, Object?> here, BackupBill bill) =>
    here['created_at'] == bill.createdAt ||
    (here['invoice_date'] == isoDate(bill.bill.invoiceDate) &&
        here['cust_phone'] == bill.bill.custPhone &&
        here['total_paise'] == bill.bill.totals.grandTotal);

/// The demo shop from "Load sample data", untouched.
bool isSampleShop(ShopProfile shop) => _sameShop(shop, sampleShop);

class ImportResult {
  const ImportResult({
    required this.products,
    required this.customers,
    required this.bills,
    required this.clashes,
    required this.shopCopied,
    this.nextInvoiceNo,
  });

  final int products;
  final int customers;
  final int bills;
  final List<String> clashes;
  final bool shopCopied;

  /// The next bill's number, e.g. KB003001, when the import moved it on past
  /// the imported bills; null when it stayed as it was.
  final String? nextInvoiceNo;

  bool get addedAnything => products + customers + bills > 0 || shopCopied;
}

/// Adds what this phone is missing from [backup]. All or nothing: if
/// anything fails, the phone is left as it was.
Future<ImportResult> importBackup(Database db, FileStore files, BackupContents backup) async {
  // Images go first; only missing ones are written, and they are removed
  // again if the database part fails.
  final written = <String>[];
  try {
    for (final MapEntry(key: path, value: bytes) in backup.images.entries) {
      if (await files.restoreImage(path, bytes)) written.add(path);
    }
    return await db.transaction((txn) => _merge(txn, backup));
  } on Object {
    for (final path in written) {
      try {
        await files.file(path)?.delete();
      } on FileSystemException {
        // An unused image left behind does no harm.
      }
    }
    rethrow;
  }
}

Future<ImportResult> _merge(Transaction txn, BackupContents backup) async {
  final plan = await planImport(txn, backup);
  for (final p in plan.products) {
    await txn.insert('products', {
      ...p.item.toMap(),
      'created_at': p.createdAt,
      'updated_at': p.updatedAt,
    });
  }
  for (final c in plan.customers) {
    await txn.insert('customers', {
      'phone': c.item.phone,
      'name': c.item.name,
      'address': c.item.address,
      'gstin': c.item.gstin,
      'created_at': c.createdAt,
      'updated_at': c.updatedAt,
    });
  }

  final productIds = {
    for (final row in await txn.query('products', columns: ['id', 'code']))
      (row['code'] as String).toUpperCase(): row['id'] as int,
  };
  final customerIds = {
    for (final row in await txn.query('customers', columns: ['id', 'phone']))
      row['phone'] as String: row['id'] as int,
  };
  for (final b in plan.bills) {
    final lines = b.bill.lines;
    final bill = b.bill.copyWith(
      customerId: customerIds[b.customerPhone],
      lines: [
        for (var i = 0; i < lines.length; i++)
          lines[i].withProductId(productIds[b.productCodes[i]?.toUpperCase()]),
      ],
    );
    final id = await txn.insert('bills', {
      ...BillRepo.rowOf(bill),
      'invoice_no': b.invoiceNo,
      'shop_json': jsonEncode((bill.shop ?? const ShopProfile()).toJson()),
      'created_at': b.createdAt,
      'updated_at': b.updatedAt,
    });
    await BillRepo.insertLines(txn, id, bill.lines);
  }

  final settings = SettingsRepo(txn);
  if (plan.copiesShop) await settings.saveShop(backup.shop!);
  final shop = await settings.loadShop();
  final current = await settings.nextInvoiceNumber();
  final next = nextNumberAfterImport(current: current, prefix: shop.invoicePrefix, backup: backup);
  if (next != current) await settings.setNextInvoiceNumber(next);

  return ImportResult(
    products: plan.products.length,
    customers: plan.customers.length,
    bills: plan.bills.length,
    clashes: plan.clashes,
    shopCopied: plan.copiesShop,
    nextInvoiceNo: next == current ? null : formatInvoiceNo(shop.invoicePrefix, next),
  );
}

/// The next invoice number after importing [backup]: never lower than
/// [current], and past every number the backup used with this [prefix], so
/// no number is given out twice.
int nextNumberAfterImport({
  required int current,
  required String prefix,
  required BackupContents backup,
}) {
  final ours = prefix.trim().toUpperCase();
  var next = current;
  final theirs = (backup.shop ?? const ShopProfile()).invoicePrefix.trim().toUpperCase();
  if (theirs == ours) next = math.max(next, backup.nextInvoiceNo);
  for (final bill in backup.bills) {
    final number = invoiceNumberOf(bill.invoiceNo, ours);
    if (number != null) next = math.max(next, number + 1);
  }
  return next;
}

/// 400 for KB000400 with prefix KB; null when the number has another prefix.
int? invoiceNumberOf(String invoiceNo, String prefix) {
  if (!invoiceNo.startsWith(prefix)) return null;
  final digits = invoiceNo.substring(prefix.length);
  return RegExp(r'^\d{6,}$').hasMatch(digits) ? int.tryParse(digits) : null;
}

// ---------------------------------------------------------------------------
// Reminder

/// How often the owner is reminded to back up.
const backupInterval = Duration(days: 7);

/// Whether to remind the owner to back up when the app opens: once the
/// newest backup (or, with none, the first bill) is over a week old, and at
/// most once a day.
bool shouldRemindBackup({
  required DateTime now,
  required DateTime? lastBackup,
  required DateTime? firstBill,
  required DateTime? lastReminder,
}) {
  if (firstBill == null) return false;
  final since = lastBackup ?? firstBill;
  if (now.difference(since) <= backupInterval) return false;
  if (lastReminder != null && dateOnly(lastReminder) == dateOnly(now)) return false;
  return true;
}
