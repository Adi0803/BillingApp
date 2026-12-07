// Makes a big backup file for trying the app with about a year of bills:
// 2,000 bills, 300 customers and 30 products, all made up. Import it into
// "BillingApp Test" (see README), never into the real app, to check that the
// lists, search and import stay quick on a phone.
//   flutter test tool/big_backup_test.dart
// Writes build/phone-test/BillingApp-TEST-backup-2000-bills.zip.
import 'dart:io';
import 'dart:math';

import 'package:billing_app/data/backup.dart';
import 'package:billing_app/data/bill_repo.dart';
import 'package:billing_app/data/customer_repo.dart';
import 'package:billing_app/data/db.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/product_repo.dart';
import 'package:billing_app/data/sample_data.dart';
import 'package:billing_app/data/settings_repo.dart';
import 'package:billing_app/logic/bill_editor_controller.dart' show autoTaxMode;
import 'package:billing_app/logic/dates.dart';
import 'package:billing_app/logic/gstin.dart';
import 'package:billing_app/services/file_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _out = 'build/phone-test/BillingApp-TEST-backup-2000-bills.zip';
const _billCount = 2000;
const _customerCount = 300;

/// The backup's date. The bills cover the year before it.
final _madeAt = DateTime(2026, 12, 7, 10);

/// Products besides the 7 sample ones: code, name, unit, rupees, HSN, GST %.
const _moreProducts = [
  ('GIP1', 'GI Pipe 1 inch', 'FEET', 90, '7306', 18),
  ('GIP125', 'GI Pipe 1.25 inch', 'FEET', 115, '7306', 18),
  ('HDPE32', 'HDPE Pipe 32 mm', 'METER', 65, '3917', 18),
  ('CABLE4', 'Submersible Cable 4 sq mm', 'METER', 78, '8544', 18),
  ('CABLE6', 'Submersible Cable 6 sq mm', 'METER', 112, '8544', 18),
  ('ROPE', 'Safety Rope', 'METER', 15, '5607', 18),
  ('PANEL1', 'Starter Panel 1 HP', 'PCS', 4500, '8537', 18),
  ('PANEL2', 'Starter Panel 2 HP', 'PCS', 6200, '8537', 18),
  ('PUMP15', 'Submersible Pump 1.5 HP', 'PCS', 16500, '8413', 18),
  ('PUMP2HP', 'Submersible Pump 2 HP', 'PCS', 21000, '8413', 18),
  ('CAP140', 'PVC End Cap 140 mm', 'PCS', 450, '3917', 18),
  ('CAP180', 'PVC End Cap 180 mm', 'PCS', 600, '3917', 18),
  ('CLAMP', 'Borewell Clamp', 'PCS', 850, '7326', 18),
  ('VALVE1', 'Non-Return Valve 1 inch', 'PCS', 320, '8481', 18),
  ('COLLAR', 'PVC Collar 140 mm', 'PCS', 300, '3917', 18),
  ('FLUSH', 'Borewell Flushing', 'PCS', 3500, '998719', 18),
  ('EARTH', 'Earthing Pit Installation', 'PCS', 4500, '998719', 18),
  ('RWH', 'Rain Water Harvesting Setup', 'PCS', 18000, '998719', 18),
  ('YIELD', 'Water Yield Test', 'PCS', 1500, '998719', 18),
  ('TRANS', 'Machine Transport', 'PCS', 5000, '996511', 18),
  ('LABOUR', 'Labour Charges', 'PCS', 800, '998719', 18),
  ('GRAVEL', 'Gravel Packing', 'BAG', 250, '2517', 5),
  ('CEMENT', 'Cement', 'BAG', 420, '2523', 18),
];

const _firstNames = [
  'Ramesh', 'Suresh', 'Mahesh', 'Ganesh', 'Sunil', 'Anil', 'Vijay', 'Sanjay', 'Prakash', 'Dinesh',
  'Rajesh', 'Santosh', 'Amit', 'Rahul', 'Sachin', 'Nitin', 'Kiran', 'Vikas', 'Manoj', 'Ashok',
  'Sunita', 'Anita', 'Kavita', 'Rekha', 'Meena', 'Priya', 'Pooja', 'Asha', 'Shobha', 'Lata',
];
const _surnames = [
  'Patil', 'Pawar', 'Jadhav', 'Shinde', 'Kulkarni', 'Deshmukh', 'Joshi', 'More', 'Gaikwad', 'Kale',
  'Chavan', 'Bhosale', 'Kadam', 'Salunkhe', 'Sawant', 'Thorat', 'Mane', 'Shah', 'Rao', 'Naik',
];
const _businessNames = [
  'Shree Ganesh', 'Sai', 'Om', 'Jai Malhar', 'Mauli', 'Krishna', 'Laxmi', 'Siddhi', 'Navkar',
  'Sahyadri', 'Gurukrupa', 'Samarth', 'Vighnaharta', 'Shivam', 'Balaji',
];
const _businessKinds = [
  'Traders', 'Agro Farms', 'Builders', 'Developers', 'Constructions', 'Industries', 'Enterprises',
  'Dairy', 'Nursery', 'Hotels', 'Housing Society', 'Engineering Works', 'Poultry Farm',
  'Textiles', 'Cold Storage',
];
const _areas = [
  'Hadapsar', 'Wagholi', 'Kharadi', 'Hinjawadi', 'Wakad', 'Baner', 'Chakan', 'Talegaon',
  'Uruli Kanchan', 'Saswad', 'Shirur', 'Daund', 'Baramati', 'Bhor', 'Lonavala', 'Manchar',
  'Narayangaon', 'Junnar', 'Indapur', 'Jejuri',
];

/// GST state code: the city and the start of its PIN code.
const _cities = {
  '27': ('Pune', '411'),
  '29': ('Belagavi', '590'),
  '24': ('Surat', '395'),
  '30': ('Panaji', '403'),
};

T _pick<T>(Random random, List<T> from) => from[random.nextInt(from.length)];

/// A made-up GSTIN for [state] whose check digit is right.
String _gstin(Random random, String state) {
  const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  String some(String from, int n) => List.generate(n, (_) => from[random.nextInt(from.length)]).join();
  final first14 = '$state${some(letters, 5)}${some('0123456789', 4)}${some(letters, 1)}1Z';
  for (final check in '0123456789$letters'.split('')) {
    if (checkGstin('$first14$check') == GstinStatus.valid) return '$first14$check';
  }
  throw StateError('No check digit fits $first14');
}

/// A quantity that suits the unit: hundreds of feet, a pump or two.
int _qty(Random random, String unit) => switch (unit) {
      'FEET' => 50 + random.nextInt(850),
      'METER' => 10 + random.nextInt(290),
      'KG' => 5 + random.nextInt(195),
      'BAG' => 1 + random.nextInt(20),
      _ => 1 + random.nextInt(3),
    };

void main() {
  test('big test backup', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('big_backup');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: '${dir.path}/maker.db');
    addTearDown(db.close);
    final productRepo = ProductRepo(db);
    final customerRepo = CustomerRepo(db);
    final billRepo = BillRepo(db);
    final settings = SettingsRepo(db);
    final random = Random(2026);

    await loadSampleData(productRepo, settings);
    for (final (code, name, unit, rupees, hsn, gst) in _moreProducts) {
      await productRepo.insert(
          Product(code: code, name: name, unit: unit, ratePaise: rupees * 100, hsn: hsn, gstBp: gst * 100));
    }
    final products = await productRepo.all();

    // A third are businesses with a GSTIN, mostly in Maharashtra like the shop.
    final customers = <Customer>[];
    for (var i = 0; i < _customerCount; i++) {
      final business = i % 3 == 0;
      final state = !business || random.nextInt(10) < 7 ? '27' : _pick(random, ['29', '24', '30']);
      final (city, pin) = _cities[state]!;
      customers.add(await customerRepo.saveByPhone(Customer(
        phone: '${9000000000 + i * 104729}',
        name: business
            ? '${_pick(random, _businessNames)} ${_pick(random, _businessKinds)}'
            : '${_pick(random, _firstNames)} ${_pick(random, _surnames)}',
        address: 'Plot ${1 + random.nextInt(250)}, ${_pick(random, _areas)}, '
            '$city - $pin${random.nextInt(1000).toString().padLeft(3, '0')}',
        gstin: business ? _gstin(random, state) : '',
      )));
    }

    // Bills in date order, so the numbers go up with the dates. A few
    // customers get most of the bills, like in a real shop.
    final shop = await settings.loadShop();
    await settings.setNextInvoiceNumber(1001);
    final firstDay = dateOnly(_madeAt).subtract(const Duration(days: 365));
    final days = List.generate(_billCount, (_) => firstDay.add(Duration(days: random.nextInt(365))))..sort();
    for (final day in days) {
      final customer = customers[(pow(random.nextDouble(), 2.5) * customers.length).floor()];
      final lineCount = 1 + random.nextInt(random.nextBool() ? 3 : 8);
      final withPo = random.nextInt(5) == 0;
      await billRepo.create(
        Bill(
          invoiceDate: day,
          customerId: customer.id,
          custPhone: customer.phone,
          custName: customer.name,
          custAddress: customer.address,
          custGstin: customer.gstin,
          site: random.nextInt(3) == 0 ? '${_pick(random, _areas)} site' : '',
          poNo: withPo ? 'PO/${day.year}/${100 + random.nextInt(900)}' : '',
          poDate: withPo ? day.subtract(Duration(days: random.nextInt(10))) : null,
          taxMode: autoTaxMode(shop.gstin, customer.gstin),
          lines: [
            for (final product in List.generate(lineCount, (_) => _pick(random, products)))
              BillLine.fromProduct(product, _qty(random, product.unit)),
          ],
        ),
        shop,
      );
    }

    // Made during shop hours on the bill's own day, not all just now.
    final batch = db.batch();
    for (final row in await db.query('bills', columns: ['id', 'invoice_date'])) {
      final day = parseIsoDate(row['invoice_date'] as String);
      final at = day.add(Duration(minutes: 9 * 60 + random.nextInt(10 * 60))).millisecondsSinceEpoch;
      batch.update('bills', {'created_at': at, 'updated_at': at}, where: 'id = ?', whereArgs: [row['id']]);
    }
    await batch.commit(noResult: true);

    final bytes = await createBackup(db, FileStore(dir.path), now: _madeAt);
    File(_out)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);

    // Check it the way the phone will use it: into a test app that has the
    // sample data and a few bills of its own, nothing should clash.
    final backup = parseBackup(bytes);
    expect(backup.products, hasLength(30));
    expect(backup.customers, hasLength(_customerCount));
    expect(backup.bills, hasLength(_billCount));
    final phone = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: '${dir.path}/phone.db');
    addTearDown(phone.close);
    final phoneSettings = SettingsRepo(phone);
    await loadSampleData(ProductRepo(phone), phoneSettings);
    final ownBill = await BillRepo(phone).create(
      Bill(
        invoiceDate: dateOnly(_madeAt),
        custPhone: '9999999999',
        custName: 'Walk-in customer',
        lines: [BillLine.fromProduct(sampleProducts.first, 100)],
      ),
      await phoneSettings.loadShop(),
    );
    expect(ownBill.invoiceNo, 'DB000001');
    final plan = await planImport(phone, backup);
    expect(plan.products, hasLength(_moreProducts.length));
    expect(plan.customers, hasLength(_customerCount));
    expect(plan.bills, hasLength(_billCount));
    expect(plan.clashes, isEmpty);
    expect(plan.copiesShop, isFalse);
    final watch = Stopwatch()..start();
    final result = await importBackup(phone, FileStore(dir.path), backup);
    final importMs = watch.elapsedMilliseconds;
    expect(result.bills, _billCount);
    expect(await BillRepo(phone).list(), hasLength(_billCount + 1));
    expect(await phoneSettings.nextInvoiceNumber(), 1001 + _billCount);

    final totalPaise = backup.bills.fold<int>(0, (sum, b) => sum + b.bill.totals.grandTotal);
    debugPrint('Wrote $_out: ${(bytes.length / 1024).round()} KB, '
        '${backup.bills.length} bills (${backup.bills.first.bill.invoiceNo} to '
        '${backup.bills.last.bill.invoiceNo}), ${backup.customers.length} customers, '
        '${backup.products.length} products, ₹${totalPaise ~/ 100} in all. '
        'Import here took $importMs ms.');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
