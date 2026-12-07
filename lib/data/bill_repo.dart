import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../logic/bill_math.dart';
import '../logic/dates.dart';
import 'db.dart';
import 'models.dart';
import 'settings_repo.dart';

class BillRepo {
  BillRepo(this.db);

  final Database db;

  /// Saves a new bill and gives it the next invoice number, in one
  /// transaction so two bills can never share a number.
  Future<Bill> create(Bill draft, ShopProfile shop) {
    return db.transaction((txn) async {
      final settings = SettingsRepo(txn);
      var number = await settings.nextInvoiceNumber();
      String invoiceNo;
      while (true) {
        invoiceNo = formatInvoiceNo(shop.invoicePrefix, number);
        final taken = await txn.query('bills',
            columns: ['id'], where: 'invoice_no = ?', whereArgs: [invoiceNo]);
        if (taken.isEmpty) break;
        number++;
      }
      final now = nowMillis();
      final id = await txn.insert('bills', {
        ...rowOf(draft),
        'invoice_no': invoiceNo,
        'shop_json': jsonEncode(shop.toJson()),
        'created_at': now,
        'updated_at': now,
      });
      await insertLines(txn, id, draft.lines);
      await settings.setNextInvoiceNumber(number + 1);
      return draft.copyWith(
        id: id,
        invoiceNo: invoiceNo,
        shop: shop,
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      );
    });
  }

  /// Saves changes to a generated bill. Its number and seller details stay.
  Future<void> update(Bill bill) {
    assert(bill.id != null);
    return db.transaction((txn) async {
      await txn.update(
        'bills',
        {...rowOf(bill), 'updated_at': nowMillis()},
        where: 'id = ?',
        whereArgs: [bill.id],
      );
      await txn.delete('bill_lines', where: 'bill_id = ?', whereArgs: [bill.id]);
      await insertLines(txn, bill.id!, bill.lines);
    });
  }

  Future<void> delete(int id) =>
      db.delete('bills', where: 'id = ?', whereArgs: [id]);

  /// When the oldest bill on this phone was made, or null with no bills.
  Future<DateTime?> firstCreatedAt() async {
    final rows = await db.rawQuery('SELECT MIN(created_at) AS first FROM bills');
    final millis = rows.first['first'] as int?;
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<Bill?> get(int id) async {
    final rows = await db.query('bills', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final row = rows.first;
    final lineRows = await db.query('bill_lines',
        where: 'bill_id = ?', whereArgs: [id], orderBy: 'position');
    return Bill(
      id: row['id'] as int,
      invoiceNo: row['invoice_no'] as String,
      invoiceDate: parseIsoDate(row['invoice_date'] as String),
      customerId: row['customer_id'] as int?,
      custPhone: row['cust_phone'] as String,
      custName: row['cust_name'] as String,
      custAddress: row['cust_address'] as String,
      custGstin: row['cust_gstin'] as String,
      site: row['site'] as String,
      poNo: row['po_no'] as String,
      poDate: tryParseIsoDate(row['po_date'] as String?),
      taxMode: taxModeFromName(row['tax_mode'] as String),
      taxModeManual: true,
      lines: [for (final l in lineRows) BillLine.fromJson(l)],
      shop: ShopProfile.fromJson(
          (jsonDecode(row['shop_json'] as String) as Map).cast<String, Object?>()),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    );
  }

  /// Newest first. [query] matches invoice number, customer name or phone.
  Future<List<BillSummary>> list({String query = '', int? customerId}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (customerId != null) {
      where.add('b.customer_id = ?');
      args.add(customerId);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add(r"(b.invoice_no LIKE ? ESCAPE '\' OR b.cust_name LIKE ? ESCAPE '\' "
          r"OR b.cust_phone LIKE ? ESCAPE '\')");
      final pattern = likeAnywhere(q);
      args.addAll([pattern, pattern, pattern]);
    }
    final rows = await db.rawQuery('''
      SELECT b.id, b.invoice_no, b.invoice_date, b.cust_name, b.cust_phone,
             b.total_paise,
             (SELECT COUNT(*) FROM bill_lines l WHERE l.bill_id = b.id) AS item_count
      FROM bills b
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY b.invoice_date DESC, b.id DESC
    ''', args);
    return [
      for (final row in rows)
        BillSummary(
          id: row['id'] as int,
          invoiceNo: row['invoice_no'] as String,
          invoiceDate: parseIsoDate(row['invoice_date'] as String),
          custName: row['cust_name'] as String,
          custPhone: row['cust_phone'] as String,
          totalPaise: row['total_paise'] as int,
          itemCount: row['item_count'] as int,
        ),
    ];
  }

  /// The bills-table columns for [bill], except its number, seller details
  /// and timestamps.
  static Map<String, Object?> rowOf(Bill bill) {
    final totals = bill.totals;
    return {
      'invoice_date': isoDate(bill.invoiceDate),
      'customer_id': bill.customerId,
      'cust_phone': bill.custPhone,
      'cust_name': bill.custName,
      'cust_address': bill.custAddress,
      'cust_gstin': bill.custGstin,
      'site': bill.site,
      'po_no': bill.poNo,
      'po_date': bill.poDate == null ? null : isoDate(bill.poDate!),
      'tax_mode': bill.taxMode.name,
      'subtotal_paise': totals.subtotal,
      'tax_paise': totals.tax,
      'round_off_paise': totals.roundOff,
      'total_paise': totals.grandTotal,
    };
  }

  /// Saves [lines] as the lines of bill [billId], in order.
  static Future<void> insertLines(
      DatabaseExecutor txn, int billId, List<BillLine> lines) async {
    final batch = txn.batch();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      batch.insert('bill_lines', {
        ...line.toJson(),
        'bill_id': billId,
        'position': i,
        'amount_paise': line.amountPaise,
      });
    }
    await batch.commit(noResult: true);
  }
}
