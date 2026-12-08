import 'package:billing_app/data/bill_repo.dart';
import 'package:billing_app/data/customer_repo.dart';
import 'package:billing_app/data/db.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/product_repo.dart';
import 'package:billing_app/data/sample_data.dart';
import 'package:billing_app/data/settings_repo.dart';
import 'package:billing_app/logic/bill_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late ProductRepo products;
  late CustomerRepo customers;
  late BillRepo bills;
  late SettingsRepo settings;

  setUp(() async {
    db = await AppDatabase.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    products = ProductRepo(db);
    customers = CustomerRepo(db);
    bills = BillRepo(db);
    settings = SettingsRepo(db);
  });

  tearDown(() => db.close());

  const shop = ShopProfile(name: 'Test Shop', invoicePrefix: 'KB');

  Bill draftWith(List<BillLine> lines, {Customer? customer}) => Bill(
        invoiceDate: DateTime(2026, 11, 23),
        customerId: customer?.id,
        custPhone: customer?.phone ?? '9108351732',
        custName: customer?.name ?? 'Greenenviro Biosciences',
        lines: lines,
        taxMode: TaxMode.inter,
      );

  test('invoice numbers follow on from the series and never repeat', () async {
    await settings.setNextInvoiceNumber(399);
    final line = BillLine.fromProduct(sampleProducts.first, 740);
    final first = await bills.create(draftWith([line]), shop);
    final second = await bills.create(draftWith([line]), shop);
    expect(first.invoiceNo, 'KB000399');
    expect(second.invoiceNo, 'KB000400');
    expect(await settings.nextInvoiceNumber(), 401);

    // Pointing the series back at used numbers skips them.
    await settings.setNextInvoiceNumber(399);
    final third = await bills.create(draftWith([line]), shop);
    expect(third.invoiceNo, 'KB000401');
  });

  test('a saved bill stores totals and comes back intact', () async {
    final saved = await bills.create(
        draftWith([
          BillLine.fromProduct(sampleProducts[0], 740),
          BillLine.fromProduct(sampleProducts[2], 140),
        ]).copyWith(site: 'TCS-Dighi, Pune', poNo: 'NA'),
        shop);
    final loaded = (await bills.get(saved.id!))!;
    expect(loaded.invoiceNo, saved.invoiceNo);
    expect(loaded.lines.map((l) => l.code), ['BODR5', 'PVC140']);
    expect(loaded.lines.first.qty, 740);
    expect(loaded.site, 'TCS-Dighi, Pune');
    expect(loaded.taxMode, TaxMode.inter);
    expect(loaded.shop?.name, 'Test Shop');
    expect(loaded.totals.grandTotal, saved.totals.grandTotal);

    final listed = await bills.list();
    expect(listed.single.totalPaise, saved.totals.grandTotal);
    expect(listed.single.itemCount, 2);
  });

  test('editing or deleting a product never changes past bills', () async {
    final product = await products.insert(sampleProducts.first);
    final saved = await bills.create(
        draftWith([BillLine.fromProduct(product, 10)]), shop);

    await products.update(const Product(
            code: 'BODR5', name: 'Renamed', unit: 'FEET', ratePaise: 99900)
        .copyWith(id: product.id));
    var loaded = (await bills.get(saved.id!))!;
    expect(loaded.lines.single.name, 'Borewell Drilling 5" Inch');
    expect(loaded.lines.single.ratePaise, 11000);

    await products.delete(product.id!);
    loaded = (await bills.get(saved.id!))!;
    expect(loaded.lines.single.code, 'BODR5');
    expect(loaded.lines.single.productId, isNull);
  });

  test('editing a generated bill keeps its number', () async {
    final saved = await bills.create(
        draftWith([BillLine.fromProduct(sampleProducts.first, 10)]), shop);
    await bills.update(saved.copyWith(
        lines: [BillLine.fromProduct(sampleProducts.first, 20)]));
    final loaded = (await bills.get(saved.id!))!;
    expect(loaded.invoiceNo, saved.invoiceNo);
    expect(loaded.lines.single.qty, 20);
    expect((await bills.list()).single.totalPaise, loaded.totals.grandTotal);
  });

  test('deleting a bill removes its lines', () async {
    final saved = await bills.create(
        draftWith([BillLine.fromProduct(sampleProducts.first, 10)]), shop);
    await bills.delete(saved.id!);
    expect(await bills.list(), isEmpty);
    final remaining = await db.rawQuery('SELECT COUNT(*) AS n FROM bill_lines');
    expect(remaining.first['n'], 0);
  });

  test('customers are saved against their phone number', () async {
    final created = await customers.saveByPhone(const Customer(
        phone: '9108351732', name: 'Greenenviro', address: 'Old address'));
    final updated = await customers.saveByPhone(const Customer(
        phone: '9108351732', name: 'Greenenviro', address: 'New address'));
    expect(updated.id, created.id);
    expect((await customers.byPhone('9108351732'))!.address, 'New address');

    await customers.saveByPhone(
        const Customer(phone: '9108412233', name: 'Ramesh Patil'));
    await customers.saveByPhone(
        const Customer(phone: '9108999900', name: 'Shree Traders'));
    await customers.saveByPhone(
        const Customer(phone: '9108000011', name: 'Fourth'));
    await customers.saveByPhone(
        const Customer(phone: '7000000000', name: 'Other'));

    final suggestions = await customers.suggest('9108');
    expect(suggestions, hasLength(3));
    expect(suggestions.first.name, 'Fourth');
    expect((await customers.suggest('8412')).single.name, 'Ramesh Patil');
    expect(await customers.suggest('5555'), isEmpty);
  });

  test('changing a customer to a number that belongs to someone else fails',
      () async {
    final a = await customers
        .saveByPhone(const Customer(phone: '9000000001', name: 'A'));
    await customers.saveByPhone(const Customer(phone: '9000000002', name: 'B'));
    expect(
        () => customers.update(Customer(id: a.id, phone: '9000000002', name: 'A')),
        throwsA(isA<PhoneTakenException>()));
    await customers.update(Customer(id: a.id, phone: '9000000003', name: 'A2'));
    expect((await customers.byId(a.id!))!.phone, '9000000003');
  });

  test('customer summaries count their bills', () async {
    final c = await customers.saveByPhone(
        const Customer(phone: '9108351732', name: 'Greenenviro'));
    await customers.saveByPhone(const Customer(phone: '9000000002', name: 'B'));
    final line = BillLine.fromProduct(sampleProducts.first, 10); // 1,100.00
    await bills.create(draftWith([line], customer: c), shop);
    await bills.create(draftWith([line], customer: c), shop);

    final summaries = await customers.summaries();
    final green = summaries.firstWhere((s) => s.customer.id == c.id);
    expect(green.billCount, 2);
    expect(green.totalPaise, 2 * 129800); // 1,100 + 18% IGST, twice
    expect(green.lastBillDate, DateTime(2026, 11, 23));
    expect(summaries.first.customer.id, c.id); // most recent activity first

    expect((await customers.summaries(query: 'green')).single.customer.id, c.id);
    expect(await bills.list(customerId: c.id), hasLength(2));
    expect(await bills.list(query: 'KB000001'), hasLength(1));
    expect(await bills.list(query: '9108'), hasLength(2));
  });

  test('customers are listed by their latest bill, then those with no bills', () async {
    final older = await customers.saveByPhone(const Customer(phone: '9000000001', name: 'Older bill'));
    final newer = await customers.saveByPhone(const Customer(phone: '9000000002', name: 'Newer bill'));
    final line = BillLine.fromProduct(sampleProducts.first, 1);
    await bills.create(draftWith([line], customer: older).copyWith(invoiceDate: DateTime(2026, 11, 1)), shop);
    await bills.create(draftWith([line], customer: newer).copyWith(invoiceDate: DateTime(2026, 11, 20)), shop);
    // Added last, but with no bills: it goes after everyone who has bills.
    await customers.saveByPhone(const Customer(phone: '9000000003', name: 'No bills'));
    // A bill made today but dated earlier still counts by its date.
    await bills.create(draftWith([line], customer: older).copyWith(invoiceDate: DateTime(2026, 10, 1)), shop);

    final names = [for (final s in await customers.summaries()) s.customer.name];
    expect(names, ['Newer bill', 'Older bill', 'No bills']);
  });

  test('product codes are unique, ignoring case', () async {
    await products.insert(sampleProducts.first);
    expect(
        () => products.insert(const Product(
            code: 'bodr5', name: 'Copy', unit: 'FEET', ratePaise: 1)),
        throwsA(isA<DuplicateCodeException>()));
    expect(await products.codeTaken('BODR5'), isTrue);
  });

  test('the bill in progress is saved and restored', () async {
    final draft = draftWith([BillLine.fromProduct(sampleProducts[4], 10)])
        .copyWith(site: 'Dighi', poDate: DateTime(2026, 11, 5));
    await settings.saveDraft(draft);
    final restored = (await settings.loadDraft())!;
    expect(restored.lines.single.unitLabel, '2 METER');
    expect(restored.site, 'Dighi');
    expect(restored.poDate, DateTime(2026, 11, 5));
    expect(restored.taxMode, TaxMode.inter);

    await settings.saveDraft(null);
    expect(await settings.loadDraft(), isNull);

    await settings.set(kvDraft, '{not json');
    expect(await settings.loadDraft(), isNull);
  });

  test('sample data loads once', () async {
    expect(await loadSampleData(products, settings), sampleProducts.length);
    expect(await loadSampleData(products, settings), 0);
    expect((await settings.loadShop()).name, sampleShop.name);
  });
}
