// What testing on a real phone (an OPPO A76 with Android 13) found, each
// checked here so it stays fixed.
import 'dart:async';

import 'package:billing_app/app_state.dart';
import 'package:billing_app/data/db.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/settings_repo.dart';
import 'package:billing_app/logic/bill_editor_controller.dart';
import 'package:billing_app/ui/billing/bill_preview_screen.dart';
import 'package:billing_app/ui/settings/shop_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/harness.dart';

Finder field(String label) => find.widgetWithText(TextField, label);

/// The cursor's place in the text field found by [finder].
FocusNode focusOf(WidgetTester tester, Finder finder) =>
    tester.widget<EditableText>(find.descendant(of: finder, matching: find.byType(EditableText))).focusNode;

/// Android's Back button, as the system sends it.
Future<void> pressBack(WidgetTester tester) async {
  final message = const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute'));
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', message, (_) {});
  await tester.pumpAndSettle();
}

/// True when all of [finder]'s widget is in the visible part of the
/// scrolling page around it.
bool inView(WidgetTester tester, Finder finder) {
  final page = tester.getRect(find.ancestor(of: finder, matching: find.byType(Scrollable)).first);
  final rect = tester.getRect(finder);
  return rect.top >= page.top && rect.bottom <= page.bottom;
}

/// True when the text found by [finder] shows in full, with no "…".
bool shownInFull(WidgetTester tester, Finder finder) =>
    !tester.renderObject<RenderParagraph>(finder).didExceedMaxLines;

/// Holds every draft write until [release], like a slow phone, and notes the
/// quantity each write had.
class SlowSettings extends SettingsRepo {
  SlowSettings(super.db);

  final written = <int?>[];
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<void> saveDraft(Bill? draft) async {
    written.add(draft?.lines.single.qty);
    await _gate.future;
  }
}

Future<void> openProducts(WidgetTester tester, AppState state) async {
  await pumpApp(tester, state);
  state.shell.go(Section.products);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadRealFonts);

  testWidgets('customer pop-up: each message goes as soon as its field is right', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await pumpApp(tester, state);
    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();

    await tester.enterText(field('Phone number *'), '987654321');
    await tester.enterText(field('GSTIN (optional)'), '27ABCDE1234F1Z1');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the 10-digit mobile number'), findsOneWidget);
    expect(find.text('Enter the customer or company name'), findsOneWidget);
    expect(find.textContaining("Last character doesn't match"), findsOneWidget);

    await tester.enterText(field('Phone number *'), '9876543210');
    await tester.pumpAndSettle();
    expect(find.text('Enter the 10-digit mobile number'), findsNothing);
    await tester.enterText(field('Name *'), 'Test Customer One');
    await tester.pumpAndSettle();
    expect(find.text('Enter the customer or company name'), findsNothing);
    await tester.enterText(field('GSTIN (optional)'), '29TESTA1234B1Z6');
    await tester.pumpAndSettle();
    expect(find.textContaining("Last character doesn't match"), findsNothing);
    expect(find.text('Karnataka'), findsOneWidget, reason: 'the state shows once the GSTIN is right');

    // A field that failed is checked as it changes: breaking it again shows
    // its message straight away.
    await tester.enterText(field('Name *'), '');
    await tester.pumpAndSettle();
    expect(find.text('Enter the customer or company name'), findsOneWidget);
    await tester.enterText(field('Name *'), 'Test Customer One');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing, reason: 'the pop-up closed');
    expect(state.billing.bill.custName, 'Test Customer One');
    expect(state.billing.bill.custGstin, '29TESTA1234B1Z6');
    await settleTimers(tester);
  });

  test('each change to the bill in progress is written at once, one write at a time', () async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    addTearDown(db.close);
    final slow = SlowSettings(db);
    final billing = BillEditorController.draft(settings: slow, shopGstin: () => '');
    const item = BillLine(code: 'BODR5', name: 'Drilling', unit: 'FEET', qty: 10, ratePaise: 11000, gstBp: 1800);

    billing.addLine(item);
    expect(slow.written, [10], reason: 'written straight away: Android may close the app at any moment');
    billing.replaceLine(0, item.withQty(15));
    billing.replaceLine(0, item.withQty(20));
    expect(slow.written, [10], reason: 'never two writes at once');
    slow.release();
    await billing.flush();
    expect(slow.written, [10, 20], reason: 'then the newest bill');
  });

  testWidgets('a refused Save shows why: the product code is already used', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await openProducts(tester, state);
    await tester.tap(find.text('Add product'));
    await tester.pumpAndSettle();

    showKeyboard(tester);
    await tester.pumpAndSettle();
    await tester.enterText(field('Code *'), 'BODR5');
    await tester.enterText(field('Name *'), 'Test Product One');
    await tester.ensureVisible(find.text('PCS'));
    await tester.tap(find.text('PCS'));
    await tester.enterText(field('Rate *'), '100');
    await tester.pumpAndSettle();
    // As on the phone: the form is scrolled down to its last fields.
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -800));
    await tester.pumpAndSettle();
    final message = find.text('BODR5 is already used by another product');

    await tester.tap(find.text('Save product'));
    await tester.pumpAndSettle();
    expect(message, findsOneWidget);
    expect(inView(tester, message), isTrue, reason: 'the form scrolls up to the message');
    expect(focusOf(tester, field('Code *')).hasFocus, isTrue, reason: 'the cursor waits in the field to fix');

    await tester.enterText(field('Code *'), 'TEST1');
    await tester.pumpAndSettle();
    expect(message, findsNothing, reason: 'the message goes as soon as the code changes');
    await tester.tap(find.text('Save product'));
    await tester.pumpAndSettle();
    expect(find.text('New product'), findsNothing, reason: 'saved and closed');
    expect(state.products.items.where((p) => p.code == 'TEST1'), hasLength(1));
    showKeyboard(tester, open: false);
    await settleTimers(tester);
  });

  testWidgets('Back with the side menu open only closes the menu', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    final exits = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await openProducts(tester, state);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDrawer), findsOneWidget);
    await pressBack(tester);
    expect(find.byType(NavigationDrawer), findsNothing);
    expect(state.shell.section, Section.products, reason: 'still on Products');

    await pressBack(tester);
    expect(state.shell.section, Section.billing);

    // On Billing too, Back closes the menu instead of leaving the app.
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await pressBack(tester);
    expect(find.byType(NavigationDrawer), findsNothing);
    expect(exits, isEmpty);
    await pressBack(tester);
    expect(exits, ['SystemNavigator.pop'], reason: 'with the menu closed, Back leaves the app');
    await settleTimers(tester);
  });

  testWidgets('leaving a product form asks before throwing away what was typed', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await openProducts(tester, state);

    // Nothing typed: Back just closes it.
    await tester.tap(find.text('Add product'));
    await tester.pumpAndSettle();
    await pressBack(tester);
    expect(find.text('New product'), findsNothing);

    await tester.tap(find.text('Add product'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Code *'), 'TEST1');
    await tester.pump();
    await pressBack(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('New product'), findsOneWidget, reason: 'Cancel keeps the form');
    expect(find.text('TEST1'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('New product'), findsNothing);
    expect(state.products.items.where((p) => p.code == 'TEST1'), isEmpty);

    // The same for changes to a saved product.
    final rateBefore = state.products.items.firstWhere((p) => p.code == 'METALKG').ratePaise;
    await tester.tap(find.text('Metal Chunks'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Rate *'), '999');
    await tester.pump();
    await pressBack(tester);
    expect(find.text('Your changes to METALKG will be lost.'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit product'), findsNothing);
    expect(state.products.items.firstWhere((p) => p.code == 'METALKG').ratePaise, rateBefore);
    await settleTimers(tester);
  });

  testWidgets("a line's quantity is selected, so typing replaces it", (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    final bodr5 = state.products.items.firstWhere((p) => p.code == 'BODR5');
    state.billing.addLine(BillLine.fromProduct(bodr5, 740));
    await pumpApp(tester, state);

    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    final qty = tester.widget<EditableText>(find.byType(EditableText));
    expect(qty.focusNode.hasFocus, isTrue);
    expect(qty.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 3));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await settleTimers(tester);
  });

  testWidgets('coming back to a list does not bring the keyboard up', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await openProducts(tester, state);
    final search = find.byType(TextField);

    await tester.tap(search);
    await tester.enterText(search, 'metal');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(focusOf(tester, search).hasFocus, isTrue, reason: 'as on the phone: searched, then cleared');

    await tester.tap(find.text('Metal Chunks'));
    await tester.pumpAndSettle();
    expect(find.text('Edit product'), findsOneWidget);
    await pressBack(tester);
    expect(focusOf(tester, search).hasFocus, isFalse);
    await settleTimers(tester);
  });

  testWidgets('large text (1.3): hints, names and titles show in full', (tester) async {
    usePhoneScreen(tester);
    realShadows(true);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = await openTestState();
    const longName = 'Submersible Pump 1 HP with Control Panel and Cable';
    final pump = await state.products.add(const Product(
      code: 'PUMPSET1',
      name: longName,
      unit: 'SET',
      ratePaise: 1850000,
      hsn: '84137010',
    ));
    state.billing.addLine(BillLine.fromProduct(pump, 1));
    await pumpApp(tester, state);
    await shot(tester, 'large_01_billing');

    // The bill number to come and "given on generate" stay together.
    final header = tester.renderObject<RenderParagraph>(find.textContaining('given', findRichText: true));
    final text = header.text.toPlainText();
    final phrase = header.getBoxesForSelection(
      TextSelection(baseOffset: text.indexOf('given'), extentOffset: text.length),
    );
    expect({for (final box in phrase) box.top}, hasLength(1), reason: '"given on generate" is never split');

    await tester.tap(find.text(longName));
    await tester.pumpAndSettle();
    await shot(tester, 'large_02_line_popup');
    expect(shownInFull(tester, find.descendant(of: find.byType(BottomSheet), matching: find.text(longName))), isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    state.shell.go(Section.products);
    await tester.pumpAndSettle();
    await shot(tester, 'large_03_products');
    expect(shownInFull(tester, find.text('Search by code or name')), isTrue);

    state.shell.go(Section.bills);
    await tester.pumpAndSettle();
    await shot(tester, 'large_04_bills');
    expect(shownInFull(tester, find.text('Invoice no., name or phone')), isTrue);

    // A bill just made: its number, and a line that says it is ready.
    final customer = await state.repos.customers.saveByPhone(
      const Customer(phone: '9876543210', name: 'Test Customer One'),
    );
    state.billing.setCustomer(customer);
    final bill = await state.repos.bills.create(state.billing.bill, state.shop.profile);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => BillScreen(billId: bill.id!, justGenerated: true)),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'large_05_preview');
    final title = find.descendant(of: find.byType(AppBar), matching: find.text('DB000001'));
    expect(shownInFull(tester, title), isTrue);
    expect(shownInFull(tester, find.text('Saved, ready to share')), isTrue);
    await settleTimers(tester);
    realShadows(false);
  });

  // Found on the phone in round 2.

  testWidgets("a refused Save shows the field's label too, not just its message", (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await pumpApp(tester, state);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => const ShopScreen()),
    );
    await tester.pumpAndSettle();
    await tester.enterText(field('IFSC'), 'SBIN123');
    // As on the phone: scrolled down to Save, with IFSC above the screen.
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    final label = find.text('IFSC');
    expect(inView(tester, label), isFalse);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(inView(tester, find.text('Should look like SBIN0001234 (11 characters)')), isTrue);
    expect(inView(tester, label), isTrue, reason: 'the label sits half above the field: it is not cut off');
    await shot(tester, 'round2_01_ifsc');

    // Fixed and saved: the page closes, and its message shows on the one below.
    await tester.enterText(field('IFSC'), '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Shop details'), findsNothing);
    expect(find.text('Shop details saved'), findsOneWidget);
    await settleTimers(tester);
  });

  testWidgets('the note under a saved phone number shows in full', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await state.repos.customers.saveByPhone(const Customer(phone: '9876500001', name: 'Test Customer One'));
    await pumpApp(tester, state);
    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Phone number *'), '9876500001');
    await tester.pumpAndSettle();
    final note = find.text('Saved customer: details filled in, you can still change them');
    expect(note, findsOneWidget);
    expect(shownInFull(tester, note), isTrue);
    await shot(tester, 'round2_02_saved_customer');

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(shownInFull(tester, note), isTrue, reason: 'with large text too');
    await settleTimers(tester);
  });

  // Found on the phone in round 3.

  /// Adds BODR5 to the bill in progress, then deletes it with the line's
  /// pop-up, which leaves "Removed BODR5 from line 1" with UNDO.
  Future<void> addThenDelete(WidgetTester tester, AppState state) async {
    state.billing.addLine(BillLine.fromProduct(state.products.items.firstWhere((p) => p.code == 'BODR5'), 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borewell Drilling 5" Inch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Removed BODR5 from line 1'), findsOneWidget);
  }

  testWidgets('UNDO goes by itself after 5 seconds', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await pumpApp(tester, state);
    await addThenDelete(tester, state);

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('UNDO'), findsOneWidget, reason: 'there is time to use it');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('UNDO'), findsNothing, reason: 'then it goes, like every other message');
    expect(state.billing.bill.lines, isEmpty);
    await settleTimers(tester);
  });

  testWidgets('the backup reminder goes by itself after 10 seconds', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    final customer = await state.repos.customers.saveByPhone(
      const Customer(phone: '9822012345', name: 'Ramesh Patil'),
    );
    state.billing.reset(customer: customer);
    state.billing.addLine(BillLine.fromProduct(state.products.items.firstWhere((p) => p.code == 'BODR5'), 10));
    await state.repos.bills.create(state.billing.bill, state.shop.profile);
    state.billing.reset();
    final tenDaysAgo = DateTime.now().subtract(const Duration(days: 10));
    await state.repos.db.update('bills', {'created_at': tenDaysAgo.millisecondsSinceEpoch});
    await pumpApp(tester, state);
    final reminder = find.text('No backup yet. Keep a copy of your bills off this phone.');
    expect(reminder, findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    expect(reminder, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(reminder, findsNothing);
    await settleTimers(tester);
  });

  testWidgets('a message stays on the screen it appeared on', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    await pumpApp(tester, state);

    // As on the phone: UNDO was still up over the customer pop-up's Done.
    await addThenDelete(tester, state);
    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();
    expect(find.text('UNDO'), findsNothing, reason: 'opening a pop-up takes it away');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('UNDO'), findsNothing, reason: 'and it does not come back');

    // Going to another part of the app takes it away too.
    await addThenDelete(tester, state);
    state.shell.go(Section.products);
    await tester.pumpAndSettle();
    expect(find.text('UNDO'), findsNothing);
    expect(state.billing.bill.lines, isEmpty);
    await settleTimers(tester);
  });

  testWidgets('closing a bill being edited asks only if it really changed', (tester) async {
    usePhoneScreen(tester);
    final state = await openTestState();
    final customer = await state.repos.customers.saveByPhone(
      const Customer(phone: '9876543210', name: 'Test Customer One'),
    );
    state.billing.setCustomer(customer);
    for (final code in ['BODR5', 'PVC140']) {
      state.billing.addLine(BillLine.fromProduct(state.products.items.firstWhere((p) => p.code == code), 10));
    }
    final bill = await state.repos.bills.create(state.billing.bill, state.shop.profile);
    state.billing.reset();
    await pumpApp(tester, state);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => BillScreen(billId: bill.id!)),
    );
    await tester.pumpAndSettle();
    const pvc = '140 MM PVC Casing Pipe (Jay Kisan) 6 KG';
    Future<void> deleteLine2() async {
      await tester.tap(find.text(pvc));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Removed PVC140 from line 2'), findsOneWidget);
    }

    // Delete a line, then UNDO: the bill is as it was, so it just closes.
    await tester.tap(find.byTooltip('Edit bill'));
    await tester.pumpAndSettle();
    await deleteLine2();
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    await pressBack(tester);
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Editing ${bill.invoiceNo}'), findsNothing, reason: 'closed with no question');

    // A real change still asks first. Its UNDO goes with the edit.
    await tester.tap(find.byTooltip('Edit bill'));
    await tester.pumpAndSettle();
    await deleteLine2();
    await pressBack(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Editing ${bill.invoiceNo}'), findsNothing);
    expect(find.text('UNDO'), findsNothing, reason: 'it would act on the closed edit');
    expect((await state.repos.bills.get(bill.id!))!.lines, hasLength(2), reason: 'nothing was saved');

    // Saved: the edit closes, and its message shows on the bill below.
    await tester.tap(find.byTooltip('Edit bill'));
    await tester.pumpAndSettle();
    await deleteLine2();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Editing ${bill.invoiceNo}'), findsNothing);
    expect(find.text('Changes saved'), findsOneWidget);
    expect((await state.repos.bills.get(bill.id!))!.lines, hasLength(1));
    await settleTimers(tester);
  });
}
