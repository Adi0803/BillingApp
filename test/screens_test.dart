// Walks through every screen on a 360 x 640 phone with real fonts, so text
// that doesn't fit fails the test. With SCREENSHOTS=1 it also saves a
// picture of each screen to build/screens/.
import 'dart:io';

import 'package:billing_app/app_state.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/ui/settings/shop_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/harness.dart';

Future<void> shot(WidgetTester tester, String name) async {
  if (Platform.environment['SCREENSHOTS'] == '1') await screenshot(tester, name);
}

/// Tests draw shadows as solid black lines; the pictures should show real
/// ones. Must be undone before the test ends.
void realShadows(bool on) => debugDisableShadows = !on;

Finder field(String label) => find.widgetWithText(TextField, label);

Future<void> scrollPage(WidgetTester tester, Finder target) => tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
    );

Future<void> addSampleLines(AppState state) async {
  Product product(String code) => state.products.items.firstWhere((p) => p.code == code);
  for (final (code, qty) in [('BODR5', 740), ('PVC140', 140), ('BODR6', 300), ('WIRE2M', 25), ('METALKG', 200)]) {
    state.billing.addLine(BillLine.fromProduct(product(code), qty));
  }
}

const greenenviro = Customer(
  phone: '9108351732',
  name: 'M/s Greenenviro Biosciences',
  address: '203, 1 BC, East of NGEF Layout, Kasturi Nagar, Bengaluru, Karnataka 560043',
  gstin: '29AEDPB9029H1ZI',
);

void main() {
  setUpAll(loadRealFonts);

  testWidgets('billing screen, item pop-ups and customer pop-up', (tester) async {
    usePhoneScreen(tester);
    realShadows(true);
    final state = await openTestState();
    for (final (phone, name) in [
      ('9822012345', 'Ramesh Patil'),
      ('9890011122', 'Shree Traders'),
      ('9922334455', 'Sai Agro Farms'),
    ]) {
      await state.repos.customers.saveByPhone(Customer(phone: phone, name: name, address: 'Pune'));
    }
    await pumpApp(tester, state);
    await shot(tester, '01_billing_empty');

    showKeyboard(tester);
    await tester.tap(find.text('Add item to bill'));
    await tester.pumpAndSettle();
    await shot(tester, '02_add_item_open');
    await tester.enterText(find.byType(TextField), 'pvc');
    await tester.pumpAndSettle();
    await shot(tester, '03_add_item_search');
    await tester.tap(find.text('140 MM PVC Casing Pipe (Jay Kisan) 6 KG'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Quantity'), '140');
    await tester.pumpAndSettle();
    await shot(tester, '04_add_item_quantity');
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();
    showKeyboard(tester, open: false);
    await tester.pumpAndSettle();

    await addSampleLines(state);
    final saved = await state.repos.customers.saveByPhone(greenenviro);
    state.billing.setCustomer(saved, site: 'TCS-Dighi, Pune', poNo: 'NA');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    await shot(tester, '05_billing_full_top');
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await shot(tester, '06_billing_full_totals');

    await tester.tap(find.text('Copper Wire Spool'));
    await tester.pumpAndSettle();
    await shot(tester, '07_edit_line');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M/s Greenenviro Biosciences'));
    await tester.pumpAndSettle();
    await shot(tester, '08_customer_filled');
    await scrollPage(tester, field('Site / Location'));
    await tester.pumpAndSettle();
    await shot(tester, '09_customer_bill_only');
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    // A fresh bill: the pop-up with suggestions and the keyboard open.
    state.billing.reset();
    await tester.pumpAndSettle();
    showKeyboard(tester);
    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();
    await shot(tester, '10_customer_recent');
    await tester.enterText(field('Phone number *'), '98');
    await tester.pumpAndSettle();
    await shot(tester, '11_customer_suggestions');
    showKeyboard(tester, open: false);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget, reason: 'a typed number is not lost by accident');
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    await settleTimers(tester);
    realShadows(false);
  });

  testWidgets('products, bills, customer page, preview, shop details and drawer', (tester) async {
    usePhoneScreen(tester);
    realShadows(true);
    final state = await openTestState();
    final customer = await state.repos.customers.saveByPhone(greenenviro);
    await addSampleLines(state);
    state.billing.setCustomer(customer, site: 'TCS-Dighi, Pune');
    final first = await state.repos.bills.create(state.billing.bill, state.shop.profile);
    final other = await state.repos.customers.saveByPhone(
      const Customer(phone: '9822012345', name: 'Ramesh Patil', address: 'Hadapsar, Pune'),
    );
    state.billing.reset(customer: other);
    state.billing.addLine(BillLine.fromProduct(state.products.items.first, 120));
    await state.repos.bills.create(state.billing.bill, state.shop.profile);
    state.billing.reset();
    await state.shop.load();
    await pumpApp(tester, state);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await shot(tester, '12_drawer');
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    await shot(tester, '13_products');
    await tester.tap(find.text('Metal Chunks'));
    await tester.pumpAndSettle();
    await shot(tester, '14_product_form');
    await tester.pageBack();
    await tester.pumpAndSettle();

    state.shell.go(Section.bills);
    await tester.pumpAndSettle();
    await shot(tester, '15_bills_all');
    await tester.tap(find.textContaining('Customers ('));
    await tester.pumpAndSettle();
    await shot(tester, '16_bills_customers');
    await tester.tap(find.text('M/s Greenenviro Biosciences'));
    await tester.pumpAndSettle();
    await shot(tester, '17_customer_page');

    await tester.tap(find.text(first.invoiceNo!));
    await tester.pumpAndSettle();
    await shot(tester, '18_bill_preview');
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    await shot(tester, '19_bill_details');
    await tester.tap(find.byTooltip('Edit bill'));
    await tester.pumpAndSettle();
    await shot(tester, '20_bill_editing');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(builder: (_) => const ShopScreen()));
    await tester.pumpAndSettle();
    await shot(tester, '21_shop_top');
    await scrollPage(tester, find.text('Stamp or signature'));
    await tester.pumpAndSettle();
    await shot(tester, '22_shop_images');
    await settleTimers(tester);
    realShadows(false);
  });
}
