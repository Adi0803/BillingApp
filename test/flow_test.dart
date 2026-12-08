import 'package:billing_app/data/models.dart';
import 'package:billing_app/logic/bill_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/harness.dart';

Finder field(String label) => find.widgetWithText(TextField, label);

/// Scrolls the page's list (not a text field's) until [target] is built.
Future<void> scrollTo(WidgetTester tester, Finder target) => tester.scrollUntilVisible(
      target,
      120,
      scrollable: find
          .byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
          .first,
    );

void main() {
  testWidgets('add, modify, cancel, delete and undo a bill line', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await pumpApp(tester, state);

    expect(find.text('Add item to bill'), findsOneWidget);
    expect(find.text('Add customer'), findsOneWidget);

    // 1. Add item, type bodr5, pick it, quantity 740, add.
    await tester.tap(find.text('Add item to bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bodr5');
    await tester.pumpAndSettle();
    expect(find.text('Borewell Drilling 6" Inch'), findsNothing, reason: 'only the exact code matches');
    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Quantity'), '740');
    await tester.pump();
    expect(find.text('740 × ₹110.00 = ₹81,400.00'), findsOneWidget);
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();
    expect(find.text('Add to bill'), findsNothing, reason: 'the pop-up closed');
    expect(state.billing.bill.lines.single.qty, 740);
    expect(find.text('BODR5 · 740 FEET × ₹110.00'), findsOneWidget);

    // 2. Tap the line, change the quantity, Modify.
    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    expect(find.text('Line 1'), findsOneWidget);
    await tester.enterText(field('Quantity'), '750');
    await tester.tap(find.text('Modify'));
    await tester.pumpAndSettle();
    expect(state.billing.bill.lines.single.qty, 750);

    // 3. Tap the line, type, then tap outside: nothing changes.
    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Quantity'), '9');
    await tester.tapAt(const Offset(180, 30));
    await tester.pumpAndSettle();
    expect(find.text('Line 1'), findsNothing);
    expect(state.billing.bill.lines.single.qty, 750);

    // 4. Delete, then UNDO.
    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(state.billing.bill.lines, isEmpty);
    expect(find.text('No items yet.\nTap "Add item to bill" above.'), findsOneWidget);
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(state.billing.bill.lines.single.qty, 750);

    // The bill in progress was saved for the next app start.
    await settleTimers(tester);
    final draft = await state.repos.settings.loadDraft();
    expect(draft?.lines.single.qty, 750);
  });

  testWidgets('generate asks for the customer, suggests saved ones and shows the bill', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    final customers = state.repos.customers;
    await customers.saveByPhone(const Customer(
      phone: '9108351732',
      name: 'Greenenviro Biosciences',
      address: '203, 1 BC, East of NGEF, Bengaluru',
      gstin: '29AEDPB9029H1ZI',
    ));
    for (final (phone, name) in [
      ('9108412233', 'Ramesh Patil'),
      ('9108999900', 'Shree Traders'),
      ('9108000001', 'Fourth Customer'),
    ]) {
      await customers.saveByPhone(Customer(phone: phone, name: name));
    }
    final bodr5 = state.products.items.firstWhere((p) => p.code == 'BODR5');
    state.billing.addLine(BillLine.fromProduct(bodr5, 740));
    await pumpApp(tester, state);

    await tester.tap(find.text('Generate bill'));
    await tester.pumpAndSettle();
    expect(find.text('Done, generate bill'), findsOneWidget, reason: 'the customer pop-up opened');

    // At most 3 suggestions, newest first.
    await tester.enterText(field('Phone number *'), '9108');
    await tester.pumpAndSettle();
    expect(find.text('Fourth Customer'), findsOneWidget);
    expect(find.text('Shree Traders'), findsOneWidget);
    expect(find.text('Ramesh Patil'), findsOneWidget);
    expect(find.text('Greenenviro Biosciences'), findsNothing);

    // Typing a saved number in full fills in the details.
    await tester.enterText(field('Phone number *'), '9108351732');
    await tester.pumpAndSettle();
    expect(find.text('Greenenviro Biosciences'), findsOneWidget);
    expect(find.text('29AEDPB9029H1ZI'), findsOneWidget);

    await scrollTo(tester, field('Site / Location'));
    await tester.enterText(field('Site / Location'), 'TCS-Dighi, Pune');
    await tester.tap(find.text('Done, generate bill'));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(AppBar), matching: find.text('DB000001')), findsOneWidget);
    expect(find.text('Saved, ready to share'), findsOneWidget);
    final saved = await state.repos.bills.list();
    expect(saved.single.invoiceNo, 'DB000001');
    expect(saved.single.custName, 'Greenenviro Biosciences');
    final bill = (await state.repos.bills.get(saved.single.id))!;
    expect(bill.site, 'TCS-Dighi, Pune');
    expect(bill.taxMode, TaxMode.inter, reason: 'Karnataka customer, Maharashtra shop');
    expect(bill.totals.grandTotal, 9605200);
    expect(state.billing.bill.isBlank, isTrue, reason: 'a fresh bill waits behind the preview');

    // Back from the preview: a new, empty bill.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Add customer'), findsOneWidget);
    expect(find.textContaining('DB000002'), findsOneWidget);
    await settleTimers(tester);
  });

  testWidgets('a new number starts empty after a saved customer was filled in', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await state.repos.customers.saveByPhone(const Customer(phone: '9876543210', name: 'Saved Person'));
    await pumpApp(tester, state);

    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Phone number *'), '9876543210');
    await tester.pumpAndSettle();
    expect(find.text('Saved Person'), findsOneWidget);

    await tester.enterText(field('Phone number *'), '9876543219');
    await tester.pumpAndSettle();
    expect(find.text('Saved Person'), findsNothing);

    // Done without a name shows what is missing.
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the customer or company name'), findsOneWidget);
    await settleTimers(tester);
  });
}
