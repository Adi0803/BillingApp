import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/settings_repo.dart';
import 'bill_math.dart';
import 'dates.dart';
import 'gstin.dart';

/// Picks CGST+SGST or IGST by comparing the state codes of the two GSTINs.
/// Without both numbers the bill is treated as within the state.
TaxMode autoTaxMode(String shopGstin, String customerGstin) {
  final shopState = gstinStateCode(shopGstin);
  final customerState = gstinStateCode(customerGstin);
  if (shopState != null && customerState != null && shopState != customerState) {
    return TaxMode.inter;
  }
  return TaxMode.intra;
}

/// Holds the bill on the billing screen: the bill in progress (saved
/// automatically) or a generated bill being edited.
class BillEditorController extends ChangeNotifier {
  /// The bill in progress. It is saved to [settings] shortly after every
  /// change, so closing the app never loses it.
  BillEditorController.draft({
    required SettingsRepo this.settings,
    required this.shopGstin,
    Bill? initial,
  })  : editing = false,
        _bill = initial ?? Bill.empty();

  /// A generated bill opened for changes. Nothing is saved until the screen
  /// saves it.
  BillEditorController.existing({required Bill bill, required this.shopGstin})
      : editing = true,
        settings = null,
        // ignore: prefer_initializing_formals
        _bill = bill;

  final SettingsRepo? settings;
  final String Function() shopGstin;
  final bool editing;

  Bill _bill;
  Bill get bill => _bill;

  bool _dirty = false;

  /// True once anything was changed (used to ask before discarding edits).
  bool get isDirty => _dirty;

  /// Index of the line to highlight briefly, and a counter that changes on
  /// every highlight so the same line can flash twice.
  int? flashIndex;
  int flashToken = 0;

  ({int index, BillLine line})? _deleted;

  Timer? _saveTimer;
  static const saveDelay = Duration(milliseconds: 400);

  void addLine(BillLine line) {
    _bill = _bill.copyWith(lines: [..._bill.lines, line]);
    _flash(_bill.lines.length - 1);
    _changed();
  }

  void replaceLine(int index, BillLine line) {
    final lines = [..._bill.lines];
    lines[index] = line;
    _bill = _bill.copyWith(lines: lines);
    _flash(index);
    _changed();
  }

  /// Removes a line. [undoDelete] puts it back.
  BillLine deleteLine(int index) {
    final lines = [..._bill.lines];
    final removed = lines.removeAt(index);
    _deleted = (index: index, line: removed);
    _bill = _bill.copyWith(lines: lines);
    flashIndex = null;
    _changed();
    return removed;
  }

  bool get canUndoDelete => _deleted != null;

  void undoDelete() {
    final deleted = _deleted;
    if (deleted == null) return;
    _deleted = null;
    final lines = [..._bill.lines];
    final index = deleted.index.clamp(0, lines.length);
    lines.insert(index, deleted.line);
    _bill = _bill.copyWith(lines: lines);
    _flash(index);
    _changed();
  }

  void setCustomer(
    Customer customer, {
    String site = '',
    String poNo = '',
    DateTime? poDate,
  }) {
    // A customer in another state usually means the other kind of GST, so a
    // choice made by hand is dropped when the customer's state changes.
    final stateChanged =
        gstinStateCode(_bill.custGstin) != gstinStateCode(customer.gstin);
    _bill = _bill.copyWith(
      customerId: customer.id,
      custPhone: customer.phone,
      custName: customer.name,
      custAddress: customer.address,
      custGstin: customer.gstin,
      site: site,
      poNo: poNo,
      poDate: poDate,
      taxModeManual: stateChanged ? false : null,
    );
    _applyAutoTaxMode();
    _changed();
  }

  void setDate(DateTime date) {
    _bill = _bill.copyWith(invoiceDate: dateOnly(date));
    _changed();
  }

  /// A choice made by hand sticks for this bill.
  void setTaxMode(TaxMode mode) {
    _bill = _bill.copyWith(taxMode: mode, taxModeManual: true);
    _changed();
  }

  /// Re-applies the automatic tax choice, e.g. after the shop GSTIN changed.
  void refreshAutoTaxMode() {
    final before = _bill.taxMode;
    _applyAutoTaxMode();
    if (_bill.taxMode != before) _changed();
  }

  /// Starts a fresh bill (optionally for [customer]).
  void reset({Customer? customer}) {
    _bill = Bill.empty();
    _deleted = null;
    flashIndex = null;
    if (customer != null) {
      setCustomer(customer);
      return;
    }
    _changed();
  }

  void _applyAutoTaxMode() {
    if (_bill.taxModeManual) return;
    _bill = _bill.copyWith(taxMode: autoTaxMode(shopGstin(), _bill.custGstin));
  }

  void _flash(int index) {
    flashIndex = index;
    flashToken++;
  }

  void _changed() {
    _dirty = true;
    notifyListeners();
    if (settings != null) {
      _saveTimer?.cancel();
      _saveTimer = Timer(saveDelay, flush);
    }
  }

  /// Writes the bill in progress now (also called when the app goes to the
  /// background).
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final repo = settings;
    if (repo == null) return;
    await repo.saveDraft(_bill.isBlank ? null : _bill);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}
