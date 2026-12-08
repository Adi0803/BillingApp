import 'dart:typed_data';

import 'package:billing_app/app_state.dart';
import 'package:billing_app/data/models.dart';
import 'package:billing_app/data/settings_repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/harness.dart';

/// Two bills for one customer.
Future<void> addBills(AppState state) async {
  final customer = await state.repos.customers.saveByPhone(
    const Customer(phone: '9822012345', name: 'Ramesh Patil', address: 'Pune'),
  );
  final bodr5 = state.products.items.firstWhere((p) => p.code == 'BODR5');
  for (final qty in [740, 120]) {
    state.billing.reset(customer: customer);
    state.billing.addLine(BillLine.fromProduct(bodr5, qty));
    await state.repos.bills.create(state.billing.bill, state.shop.profile);
  }
  state.billing.reset();
  await state.shop.load();
}

void main() {
  setUpAll(loadRealFonts);

  testWidgets('back up, lose the bills, and import them back', (tester) async {
    usePhoneScreen(tester);
    realShadows(true);
    runBackgroundWorkInPlace();
    final files = FakeBackupFiles();
    final state = await openTestState(backupFiles: files);
    await addBills(state);
    await pumpApp(tester, state);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup & restore'));
    await tester.pumpAndSettle();
    expect(find.text('No backup yet'), findsOneWidget);
    await shot(tester, '23_backup_none');

    await tester.tap(find.text('Save backup file'));
    await tester.pumpAndSettle();
    expect(files.savedName, startsWith('BillingApp-backup-'));
    expect(find.textContaining('Last backup: '), findsOneWidget);
    expect(await state.repos.settings.getTime(kvLastBackupAt), isNotNull);
    await shot(tester, '24_backup_saved');
    await settleTimers(tester);

    // The phone loses its bills and customers.
    await state.repos.db.delete('bills');
    await state.repos.db.delete('customers');
    await state.reloadAll();

    files.toPick = files.saved;
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text('Add from this backup?'), findsOneWidget);
    expect(find.text('1 customer'), findsOneWidget);
    expect(find.text('2 bills'), findsOneWidget);
    expect(find.text('Shop details'), findsNothing, reason: 'the same shop is already here');
    await shot(tester, '25_import_preview');
    await tester.tap(find.text('Add missing'));
    await tester.pumpAndSettle();
    expect(find.text('Added 1 customer and 2 bills.'), findsOneWidget);
    expect(await state.repos.bills.list(), hasLength(2));
    await settleTimers(tester);

    // Importing again finds nothing missing.
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to add'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // A file that isn't a backup is refused.
    files.toPick = Uint8List.fromList([1, 2, 3]);
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text("Can't use this file"), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // The restored bills are listed again.
    await tester.pageBack();
    await tester.pumpAndSettle();
    state.shell.go(Section.bills);
    await tester.pumpAndSettle();
    expect(find.text('Ramesh Patil'), findsNWidgets(2));
    await settleTimers(tester);
    realShadows(false);
  });

  testWidgets('a week without a backup brings a reminder, once a day', (tester) async {
    usePhoneScreen(tester);
    realShadows(true);
    final state = await openTestState();
    await addBills(state);
    final tenDaysAgo = DateTime.now().subtract(const Duration(days: 10));
    await state.repos.db.update('bills', {'created_at': tenDaysAgo.millisecondsSinceEpoch});
    await pumpApp(tester, state);
    expect(find.text('No backup yet. Keep a copy of your bills off this phone.'), findsOneWidget);
    // It shows above the bill's total and "Generate bill", never over them.
    final reminder = tester.getRect(find.byType(SnackBar));
    final count = find.textContaining(RegExp(r'^(No items|1 item|\d+ items)$'));
    expect(reminder.bottom, lessThanOrEqualTo(tester.getRect(count).top));
    expect(reminder.bottom, lessThanOrEqualTo(tester.getRect(find.text('Generate bill')).top));
    await shot(tester, '26_backup_reminder');

    await tester.tap(find.text('Back up'));
    await tester.pumpAndSettle();
    expect(find.text('No backup yet'), findsOneWidget, reason: 'the backup screen opened');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Opened again the same day: no second reminder.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, state);
    expect(find.textContaining('No backup yet'), findsNothing);
    await settleTimers(tester);
    realShadows(false);
  });
}
