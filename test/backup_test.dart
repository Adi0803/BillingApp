import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:billing_app/app_state.dart';
import 'package:billing_app/data/backup.dart';
import 'package:billing_app/data/db.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/sample_data.dart';
import 'package:billing_app/logic/bill_math.dart';
import 'package:billing_app/logic/dates.dart';
import 'package:billing_app/services/file_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// One phone: its own database file and image folder.
class Phone {
  Phone(this.db, this.files) : repos = AppRepos(db);

  final Database db;
  final FileStore files;
  final AppRepos repos;

  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).first['n'] as int;

  Future<Customer> customer(String phone, String name) =>
      repos.customers.saveByPhone(Customer(phone: phone, name: name, address: 'Pune'));

  /// A generated bill for [customer] with [qty] of each product code.
  Future<Bill> bill(Customer customer, Map<String, int> qty) async {
    final products = await repos.products.all();
    final shop = await repos.settings.loadShop();
    return repos.bills.create(
      Bill(
        invoiceDate: DateTime(2026, 12, 1),
        customerId: customer.id,
        custPhone: customer.phone,
        custName: customer.name,
        custAddress: customer.address,
        site: 'Site A',
        lines: [
          for (final MapEntry(key: code, value: n) in qty.entries)
            BillLine.fromProduct(products.firstWhere((p) => p.code == code), n),
        ],
      ),
      shop,
    );
  }
}

Future<Phone> openPhone() async {
  final dir = Directory.systemTemp.createTempSync('billing_backup');
  final db = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(dir.path, 'billing.db'),
  );
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return Phone(db, FileStore(dir.path));
}

/// A phone with the sample products, a real shop with a letterhead, two
/// customers and three bills.
Future<Phone> openBusyPhone() async {
  final phone = await openPhone();
  await loadSampleData(phone.repos.products, phone.repos.settings);
  final letterhead = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 2)));
  final header = await phone.files.saveImage('header', letterhead, 'png');
  await phone.repos.settings.saveShop(ShopProfile(
    name: 'KAMDHENU TEST BOREWELLS',
    gstin: '27ABCDE1234F1Z0',
    invoicePrefix: 'KB',
    headerImagePath: header,
  ));
  await phone.repos.settings.setNextInvoiceNumber(399);
  final ramesh = await phone.customer('9822012345', 'Ramesh Patil');
  final shree = await phone.customer('9890011122', 'Shree Traders');
  await phone.bill(ramesh, {'BODR5': 740, 'PVC140': 140});
  await phone.bill(shree, {'BODR6': 300});
  await phone.bill(ramesh, {'METALKG': 200});
  return phone;
}

Future<BackupContents> backupOf(Phone phone) async =>
    parseBackup(await createBackup(phone.db, phone.files, now: DateTime(2026, 12, 7, 10, 15)));

Uint8List zipOf(Map<String, Object?> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.addFile(value is String ? ArchiveFile.string(key, value) : ArchiveFile.bytes(key, value! as List<int>));
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  sqfliteFfiInit();

  test('a backup restored on an empty phone gives back everything', () async {
    final oldPhone = await openBusyPhone();
    final backup = await backupOf(oldPhone);
    expect(backup.createdAt, DateTime(2026, 12, 7, 10, 15));
    expect(backup.bills, hasLength(3));

    final newPhone = await openPhone();
    final plan = await planImport(newPhone.db, backup);
    expect(plan.products, hasLength(sampleProducts.length));
    expect(plan.customers, hasLength(2));
    expect(plan.bills, hasLength(3));
    expect(plan.copiesShop, isTrue);
    expect(plan.clashes, isEmpty);

    final result = await importBackup(newPhone.db, newPhone.files, backup);
    expect(result.bills, 3);
    expect(result.shopCopied, isTrue);
    expect(result.nextInvoiceNo, 'KB000402', reason: 'the import says where numbering goes on');

    // Products, customers and the shop are identical.
    final productsBefore = [for (final p in await oldPhone.repos.products.all()) p.toMap()];
    final productsAfter = [for (final p in await newPhone.repos.products.all()) p.toMap()];
    expect(productsAfter, productsBefore);
    final customersBefore = await oldPhone.db.query('customers', orderBy: 'phone');
    final customersAfter = await newPhone.db.query('customers', orderBy: 'phone');
    expect(
      [for (final c in customersAfter) {...c}..remove('id')],
      [for (final c in customersBefore) {...c}..remove('id')],
    );
    final shop = await newPhone.repos.settings.loadShop();
    expect(jsonEncode(shop.toJson()), jsonEncode((await oldPhone.repos.settings.loadShop()).toJson()));
    expect(await newPhone.repos.settings.nextInvoiceNumber(), 402);

    // Every bill, line for line, linked to the right customer.
    for (final summary in await oldPhone.repos.bills.list()) {
      final before = (await oldPhone.repos.bills.get(summary.id))!;
      final match = (await newPhone.repos.bills.list(query: summary.invoiceNo)).single;
      final after = (await newPhone.repos.bills.get(match.id))!;
      expect(after.invoiceNo, before.invoiceNo);
      expect(after.invoiceDate, before.invoiceDate);
      expect(after.custName, before.custName);
      expect(after.site, 'Site A');
      expect(after.createdAt, before.createdAt);
      expect(after.totals.grandTotal, before.totals.grandTotal);
      expect(jsonEncode(after.shop!.toJson()), jsonEncode(before.shop!.toJson()));
      expect(
        [for (final l in after.lines) (l.code, l.qty, l.ratePaise)],
        [for (final l in before.lines) (l.code, l.qty, l.ratePaise)],
      );
      final customer = await newPhone.repos.customers.byId(after.customerId!);
      expect(customer!.phone, before.custPhone);
      final product = await newPhone.repos.products.byId(after.lines.first.productId!);
      expect(product!.code, after.lines.first.code);
    }

    // The letterhead came along.
    expect(await newPhone.files.read(shop.headerImagePath), await oldPhone.files.read(shop.headerImagePath));

    // A second import finds nothing missing.
    final again = await planImport(newPhone.db, backup);
    expect(again.addsAnything, isFalse);
    expect(again.clashes, isEmpty);
  });

  test('import only adds what is missing and keeps changes made on this phone', () async {
    final phone = await openBusyPhone();
    final backup = await backupOf(phone);

    // After the backup: a price, a customer and a bill change, a bill is
    // deleted and a product is added.
    final bodr5 = (await phone.repos.products.all()).firstWhere((p) => p.code == 'BODR5');
    await phone.db.update('products', {'rate_paise': 12000}, where: 'id = ?', whereArgs: [bodr5.id]);
    await phone.db.update('customers', {'name': 'Ramesh Patil & Sons'}, where: 'phone = ?', whereArgs: ['9822012345']);
    final bills = await phone.repos.bills.list();
    final edited = (await phone.repos.bills.get(bills.firstWhere((b) => b.invoiceNo == 'KB000399').id))!;
    await phone.repos.bills.update(edited.copyWith(lines: [edited.lines.first.withQty(800)]));
    await phone.repos.bills.delete(bills.firstWhere((b) => b.invoiceNo == 'KB000400').id);
    await phone.repos.products.insert(const Product(code: 'NEW1', name: 'New item', unit: 'PCS', ratePaise: 100));

    final plan = await planImport(phone.db, backup);
    expect(plan.products, isEmpty);
    expect(plan.customers, isEmpty);
    expect([for (final b in plan.bills) b.invoiceNo], ['KB000400'], reason: 'the deleted bill comes back');
    expect(plan.clashes, isEmpty, reason: 'an edited bill is still the same bill');
    expect(plan.copiesShop, isFalse);

    final result = await importBackup(phone.db, phone.files, backup);
    expect(result.bills, 1);
    expect(result.nextInvoiceNo, isNull, reason: 'numbering was already past the backup');

    final after = await phone.repos.products.all();
    expect(after.firstWhere((p) => p.code == 'BODR5').ratePaise, 12000);
    expect(after.any((p) => p.code == 'NEW1'), isTrue);
    expect((await phone.repos.customers.byPhone('9822012345'))!.name, 'Ramesh Patil & Sons');
    final kept = await phone.repos.bills.list(query: 'KB000399');
    expect((await phone.repos.bills.get(kept.single.id))!.lines.single.qty, 800);
    final back = (await phone.repos.bills.get((await phone.repos.bills.list(query: 'KB000400')).single.id))!;
    expect(back.custName, 'Shree Traders');
    expect(back.lines.single.qty, 300);
    expect(await phone.repos.settings.nextInvoiceNumber(), 402);
  });

  test('a bill whose number is taken by a different bill is left out and reported', () async {
    final a = await openPhone();
    final b = await openPhone();
    for (final phone in [a, b]) {
      await loadSampleData(phone.repos.products, phone.repos.settings);
    }
    final x = await a.customer('9000000001', 'Customer X');
    await a.bill(x, {'BODR5': 100}); // DB000001
    await a.bill(x, {'BODR6': 50}); // DB000002
    // Bills made at the same millisecond count as the same bill.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final z = await b.customer('9000000009', 'Customer Z');
    await b.bill(z, {'PVC140': 10}); // DB000001, a different bill

    final backup = await backupOf(a);
    final plan = await planImport(b.db, backup);
    expect(plan.clashes, ['DB000001']);
    expect([for (final bill in plan.bills) bill.invoiceNo], ['DB000002']);

    final result = await importBackup(b.db, b.files, backup);
    expect(result.clashes, ['DB000001']);
    expect(result.nextInvoiceNo, 'DB000003');
    final mine = (await b.repos.bills.list(query: 'DB000001')).single;
    expect(mine.custName, 'Customer Z', reason: "this phone's bill is untouched");
    expect(await b.repos.settings.nextInvoiceNumber(), 3, reason: 'past DB000002');
    final next = await b.bill(z, {'BODR5': 1});
    expect(next.invoiceNo, 'DB000003');
  });

  test('shop details are copied only onto a phone without its own', () async {
    final source = await openBusyPhone();
    final backup = await backupOf(source);

    final withSampleShop = await openPhone();
    await loadSampleData(withSampleShop.repos.products, withSampleShop.repos.settings);
    expect((await planImport(withSampleShop.db, backup)).copiesShop, isTrue,
        reason: 'the untouched demo shop does not count');

    final withOwnShop = await openPhone();
    await withOwnShop.repos.settings.saveShop(const ShopProfile(name: 'Other Shop', invoicePrefix: 'OS'));
    await withOwnShop.repos.settings.setNextInvoiceNumber(7);
    expect((await planImport(withOwnShop.db, backup)).copiesShop, isFalse);
    await importBackup(withOwnShop.db, withOwnShop.files, backup);
    expect((await withOwnShop.repos.settings.loadShop()).name, 'Other Shop');
    expect(await withOwnShop.repos.settings.nextInvoiceNumber(), 7,
        reason: 'bills from another series do not move this one');
    expect(await withOwnShop.count('bills'), 3);
  });

  test('a failed import changes nothing', () async {
    final phone = await openPhone();
    await loadSampleData(phone.repos.products, phone.repos.settings);
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 1, height: 1)));
    // Two customers with one phone number can't both be saved.
    final broken = BackupContents(
      createdAt: DateTime(2026, 12, 7),
      shop: null,
      nextInvoiceNo: 1,
      products: [(item: const Product(code: 'ZZ1', name: 'Z', unit: 'PCS', ratePaise: 1), createdAt: 0, updatedAt: 0)],
      customers: [
        (item: const Customer(phone: '9111111111', name: 'One'), createdAt: 0, updatedAt: 0),
        (item: const Customer(phone: '9111111111', name: 'Two'), createdAt: 0, updatedAt: 0),
      ],
      bills: const [],
      images: {'images/stamp_1.png': png},
    );
    await expectLater(importBackup(phone.db, phone.files, broken), throwsA(isA<DatabaseException>()));
    expect(await phone.count('products'), sampleProducts.length);
    expect(await phone.count('customers'), 0);
    expect(phone.files.listImages(), isEmpty, reason: 'images written for the import are removed again');
  });

  group('files that are not usable backups are refused', () {
    BackupFormatException? problem(Uint8List bytes) {
      try {
        parseBackup(bytes);
        return null;
      } on BackupFormatException catch (e) {
        return e;
      }
    }

    late Map<String, Object?> good;
    setUp(() async {
      final phone = await openPhone();
      await loadSampleData(phone.repos.products, phone.repos.settings);
      final customer = await phone.customer('9822012345', 'Ramesh Patil');
      await phone.bill(customer, {'BODR5': 10});
      good = await backupData(phone.db, now: DateTime(2026, 12, 7));
    });

    Uint8List withJson(Map<String, Object?> json) => zipOf({'backup.json': jsonEncode(json)});

    test('not a zip, or a zip without the backup inside', () {
      expect(problem(Uint8List.fromList(utf8.encode('hello'))), BackupFormatException.notBackup);
      expect(problem(zipOf({'notes.txt': 'hi'})), BackupFormatException.notBackup);
      expect(problem(withJson({...good, 'app': 'OtherApp'})), BackupFormatException.notBackup);
    });

    test('from a newer version of the app', () {
      expect(problem(withJson({...good, 'format': 2})), BackupFormatException.tooNew);
    });

    test('damaged contents', () {
      expect(problem(zipOf({'backup.json': '{"app": "BillingApp", "format": 1, '})), BackupFormatException.damaged);
      expect(problem(withJson({...good}..remove('products'))), BackupFormatException.damaged);
      final bills = good['bills']! as List;
      expect(problem(withJson({...good, 'bills': [...bills, ...bills]})), BackupFormatException.damaged,
          reason: 'one invoice number twice');
      final line = {...(((bills.first as Map)['lines'] as List).first as Map), 'qty': 0};
      expect(problem(withJson({...good, 'bills': [{...bills.first as Map, 'lines': [line]}]})),
          BackupFormatException.damaged);
    });

    test('a good file passes, and stray or unsafe files inside are ignored', () {
      final png = img.encodePng(img.Image(width: 1, height: 1));
      final contents = parseBackup(zipOf({
        'backup.json': jsonEncode(good),
        'images/stamp_1.png': png,
        '../escape.png': png,
        'images/not_an_image.png': 'text',
      }));
      expect(contents.bills.single.invoiceNo, 'DB000001');
      expect(contents.images.keys, ['images/stamp_1.png']);
    });
  });

  test('the next invoice number moves past imported bills of the same series', () {
    BackupContents withBills(List<String> numbers, {String prefix = 'KB', int next = 1}) => BackupContents(
          createdAt: DateTime(2026),
          shop: ShopProfile(name: 'S', invoicePrefix: prefix),
          nextInvoiceNo: next,
          products: const [],
          customers: const [],
          bills: [
            for (final no in numbers)
              BackupBill(
                bill: Bill(invoiceNo: no, invoiceDate: DateTime(2026), createdAt: DateTime(2026), taxMode: TaxMode.intra),
                customerPhone: null,
                productCodes: const [],
                updatedAt: 0,
              ),
          ],
          images: const {},
        );
    expect(nextNumberAfterImport(current: 10, prefix: 'KB', backup: withBills(['KB000400', 'KB000398'])), 401);
    expect(nextNumberAfterImport(current: 500, prefix: 'KB', backup: withBills(['KB000400'])), 500);
    expect(nextNumberAfterImport(current: 10, prefix: 'KB', backup: withBills([], next: 450)), 450);
    expect(nextNumberAfterImport(current: 10, prefix: 'OS', backup: withBills(['KB000400'], next: 450)), 10);
    expect(invoiceNumberOf('KB000400', 'KB'), 400);
    expect(invoiceNumberOf('KB1234567', 'KB'), 1234567);
    expect(invoiceNumberOf('KB000400', 'K'), isNull);
    expect(invoiceNumberOf('KB0400', 'KB'), isNull);
  });

  test('the backup reminder comes once a week, at most once a day', () {
    final now = DateTime(2026, 12, 7, 9);
    bool remind({DateTime? last, DateTime? first, DateTime? reminded}) =>
        shouldRemindBackup(now: now, lastBackup: last, firstBill: first, lastReminder: reminded);
    expect(remind(), isFalse, reason: 'no bills, nothing to lose');
    expect(remind(first: DateTime(2026, 12, 4)), isFalse);
    expect(remind(first: DateTime(2026, 11, 28)), isTrue);
    expect(remind(first: DateTime(2026, 11, 1), last: DateTime(2026, 12, 2)), isFalse);
    expect(remind(first: DateTime(2026, 11, 1), last: DateTime(2026, 11, 29)), isTrue);
    expect(remind(first: DateTime(2026, 11, 1), reminded: DateTime(2026, 12, 7, 8)), isFalse);
    expect(remind(first: DateTime(2026, 11, 1), reminded: DateTime(2026, 12, 6, 20)), isTrue);
    expect(backupFileName(now), 'BillingApp-backup-2026-12-07.zip');
    expect(daysAgo(DateTime(2026, 12, 4, 23), now), '3 days ago');
    expect(daysAgo(DateTime(2026, 12, 6, 23), now), 'yesterday');
    expect(friendlyTime(DateTime(2026, 12, 7, 0, 5)), '12:05 AM');
    expect(friendlyTime(DateTime(2026, 12, 7, 13, 30)), '1:30 PM');
  });
}
