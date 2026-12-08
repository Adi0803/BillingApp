import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/customer_repo.dart';
import '../../data/models.dart';
import '../../logic/dates.dart';
import '../../logic/gstin.dart';
import '../common.dart';

const addressLimit = 150;

/// The customer chosen for a bill, with the details that belong to this bill
/// only.
class CustomerChoice {
  const CustomerChoice({
    required this.customer,
    this.site = '',
    this.poNo = '',
    this.poDate,
  });

  final Customer customer;
  final String site;
  final String poNo;
  final DateTime? poDate;
}

/// Full-screen form for the bill's customer: phone first, with suggestions
/// from saved customers. Done saves the details against the phone number.
Future<CustomerChoice?> showCustomerPopup(
  BuildContext context, {
  required Bill bill,
  bool forGenerate = false,
}) {
  return Navigator.push<CustomerChoice>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CustomerPopup(bill: bill, forGenerate: forGenerate),
    ),
  );
}

/// Edits a saved customer (from their page). Pops with the updated customer.
Future<Customer?> showCustomerEditor(BuildContext context, Customer customer) {
  return Navigator.push<Customer>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CustomerPopup(customer: customer),
    ),
  );
}

class CustomerPopup extends StatefulWidget {
  /// For a bill, pass [bill]; to edit a saved customer, pass [customer].
  const CustomerPopup({super.key, this.bill, this.customer, this.forGenerate = false})
      : assert((bill == null) != (customer == null));

  final Bill? bill;
  final Customer? customer;
  final bool forGenerate;

  @override
  State<CustomerPopup> createState() => _CustomerPopupState();
}

class _CustomerPopupState extends State<CustomerPopup> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _site = TextEditingController();
  final _poNo = TextEditingController();
  DateTime? _poDate;

  late final _checks = FormChecks(fields: const ['phone', 'name', 'gstin'], check: _check);

  /// A number that Done found saved for another customer, and their name.
  ({String phone, String owner})? _phoneTaken;
  List<Customer> _suggestions = const [];
  int _lookup = 0;
  bool _saving = false;
  bool _done = false;

  /// The saved customer whose details are in the form right now, and those
  /// details as they were filled in. While the form still shows exactly
  /// them, changing the phone number swaps or clears them.
  Customer? _filledFrom;
  bool _autoFilled = false;
  late String _initialSnapshot;

  bool get _forBill => widget.bill != null;
  FocusNode get _phoneFocus => _checks.focus('phone');
  CustomerRepo get _repo => context.read<AppRepos>().customers;

  @override
  void initState() {
    super.initState();
    final bill = widget.bill;
    final customer = widget.customer;
    if (bill != null) {
      _phone.text = bill.custPhone;
      _name.text = bill.custName;
      _address.text = bill.custAddress;
      _gstin.text = bill.custGstin;
      _site.text = bill.site;
      _poNo.text = bill.poNo;
      _poDate = bill.poDate;
      if (bill.hasCustomer) {
        _filledFrom = Customer(
          id: bill.customerId,
          phone: bill.custPhone,
          name: bill.custName,
          address: bill.custAddress,
          gstin: bill.custGstin,
        );
      }
    } else if (customer != null) {
      _phone.text = customer.phone;
      _name.text = customer.name;
      _address.text = customer.address;
      _gstin.text = customer.gstin;
    }
    _initialSnapshot = _snapshot();
    for (final c in [_phone, _name, _address, _gstin, _site, _poNo]) {
      c.addListener(_changed);
    }
    _phoneFocus.addListener(_changed);
    if (_forBill) _refreshSuggestions();
  }

  @override
  void dispose() {
    for (final c in [_phone, _name, _address, _gstin, _site, _poNo]) {
      c.dispose();
    }
    _checks.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  String _snapshot() => [
        _phone.text, _name.text, _address.text, _gstin.text, //
        _site.text, _poNo.text, _poDate?.toIso8601String() ?? '',
      ].join('\u0000');

  bool get _dirty => _snapshot() != _initialSnapshot;

  /// True while name, address and GSTIN are exactly what was filled in from
  /// [_filledFrom] (nothing typed over them).
  bool get _untouchedSinceFill {
    final from = _filledFrom;
    if (from == null) return false;
    return _name.text == from.name && _address.text == from.address && _gstin.text == from.gstin;
  }

  bool get _detailsEmpty => _name.text.isEmpty && _address.text.isEmpty && _gstin.text.isEmpty;

  void _fill(Customer customer) {
    _name.text = customer.name;
    _address.text = customer.address;
    _gstin.text = customer.gstin;
    _filledFrom = customer;
    _autoFilled = true;
  }

  Future<void> _onPhoneChanged(String digits) async {
    if (!_forBill) return;
    final request = ++_lookup;
    if (digits.length == 10) {
      final known = await _repo.byPhone(digits);
      if (!mounted || request != _lookup) return;
      setState(() {
        _suggestions = const [];
        if (known != null) {
          if ((_detailsEmpty || _untouchedSinceFill) && _filledFrom?.id != known.id) _fill(known);
        } else if (_untouchedSinceFill) {
          // The details on screen belong to another number: a new number
          // starts empty.
          _name.clear();
          _address.clear();
          _gstin.clear();
          _filledFrom = null;
        }
      });
      return;
    }
    if (_untouchedSinceFill && _filledFrom?.phone != digits) {
      setState(() {
        _name.clear();
        _address.clear();
        _gstin.clear();
        _filledFrom = null;
      });
    }
    await _refreshSuggestions(request: request);
  }

  Future<void> _refreshSuggestions({int? request}) async {
    final id = request ?? ++_lookup;
    final found = await _repo.suggest(_phone.text);
    if (!mounted || id != _lookup) return;
    setState(() => _suggestions = found);
  }

  void _pickSuggestion(Customer customer) {
    _lookup++;
    setState(() {
      _phone.text = customer.phone;
      _fill(customer);
      _suggestions = const [];
    });
    _phoneFocus.unfocus();
  }

  Future<void> _pickPoDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _poDate ?? widget.bill?.invoiceDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'PO date',
    );
    if (picked != null) setState(() => _poDate = dateOnly(picked));
  }

  /// What is wrong with the form right now, field by field.
  Map<String, String> _check() {
    final phone = _phone.text.trim();
    final taken = _phoneTaken;
    return {
      if (phone.length != 10)
        'phone': 'Enter the 10-digit mobile number'
      else if (taken != null && taken.phone == phone)
        'phone': 'This number is already saved for ${taken.owner}',
      if (_name.text.trim().isEmpty) 'name': 'Enter the customer or company name',
      'gstin': ?gstinError(normalizeGstin(_gstin.text)),
    };
  }

  Future<void> _submit() async {
    if (_saving) return;
    var ok = false;
    setState(() => ok = _checks.validate());
    if (!ok) return;

    final phone = _phone.text.trim();
    final name = _name.text.trim();
    final gstin = normalizeGstin(_gstin.text);
    setState(() => _saving = true);
    final details = Customer(
      id: widget.customer?.id,
      phone: phone,
      name: name,
      address: _address.text.trim(),
      gstin: gstin,
    );
    try {
      if (_forBill) {
        final saved = await _repo.saveByPhone(details);
        if (!mounted) return;
        _done = true;
        Navigator.pop(
          context,
          CustomerChoice(
            customer: saved,
            site: _site.text.trim(),
            poNo: _poNo.text.trim(),
            poDate: _poDate,
          ),
        );
      } else {
        await _repo.update(details);
        if (!mounted) return;
        _done = true;
        Navigator.pop(context, details);
      }
    } on PhoneTakenException catch (e) {
      setState(() {
        _phoneTaken = (phone: phone, owner: e.owner.name);
        _checks.validate();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmLeave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      message: 'What you typed here will be lost.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (!discard || !mounted) return;
    setState(() => _done = true);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final digits = _phone.text;
    final showSuggestions =
        _forBill && _phoneFocus.hasFocus && digits.length < 10 && _suggestions.isNotEmpty;
    final state = gstinStateName(_gstin.text);
    final left = addressLimit - _address.text.length;

    return PopScope(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_forBill ? 'Customer' : 'Edit customer'),
        ),
        body: Column(
          children: [
            Expanded(
              // Every field stays built, so a refused Done can scroll to any of them.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.forGenerate)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Add the customer to generate the bill.',
                          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    TextField(
                      key: _checks.key('phone'),
                      controller: _phone,
                      focusNode: _phoneFocus,
                      autofocus: _phone.text.isEmpty,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      onChanged: _onPhoneChanged,
                      style: theme.textTheme.titleMedium,
                      decoration: InputDecoration(
                        labelText: 'Phone number *',
                        prefixIcon: const Icon(Icons.phone_outlined),
                        errorText: _checks.error('phone'),
                        helperText: _autoFilled && digits.length == 10 && _filledFrom?.phone == digits
                            ? 'Saved customer: details filled in, you can still change them'
                            : null,
                      ),
                    ),
                    if (showSuggestions) _Suggestions(
                      title: digits.isEmpty ? 'Recent customers' : 'Saved customers',
                      customers: _suggestions,
                      typed: digits,
                      onPick: _pickSuggestion,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: _checks.key('name'),
                      focusNode: _checks.focus('name'),
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [LengthLimitingTextInputFormatter(80)],
                      decoration: InputDecoration(
                        labelText: 'Name *',
                        hintText: 'e.g. M/s Greenenviro Biosciences',
                        errorText: _checks.error('name'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _address,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: addressLimit,
                      buildCounter: (context, {required currentLength, required isFocused, maxLength}) => Text(
                        left == 1 ? '1 character left' : '$left characters left',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: left <= 15 ? colors.error : colors.onSurfaceVariant,
                        ),
                      ),
                      decoration: const InputDecoration(labelText: 'Address', alignLabelWithHint: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: _checks.key('gstin'),
                      focusNode: _checks.focus('gstin'),
                      controller: _gstin,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                        UpperCaseFormatter(),
                        LengthLimitingTextInputFormatter(15),
                      ],
                      decoration: InputDecoration(
                        labelText: 'GSTIN (optional)',
                        hintText: 'e.g. 27ABCDE1234F1Z0',
                        helperText: state,
                        errorText: _checks.error('gstin'),
                        errorMaxLines: 2,
                      ),
                    ),
                    if (_forBill) ...[
                      const FormSection('This bill only (optional)', subtitle: 'Not saved with the customer'),
                      TextField(
                        controller: _site,
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: [LengthLimitingTextInputFormatter(60)],
                        decoration: const InputDecoration(labelText: 'Site / Location', hintText: 'e.g. TCS-Dighi, Pune'),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _poNo,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(labelText: 'PO No.'),
                              inputFormatters: [LengthLimitingTextInputFormatter(30)],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: _pickPoDate,
                              borderRadius: BorderRadius.circular(4),
                              child: InputDecorator(
                                decoration: InputDecoration(
                                  labelText: 'PO date',
                                  suffixIcon: _poDate == null
                                      ? const Icon(Icons.calendar_today_outlined, size: 20)
                                      : IconButton(
                                          tooltip: 'Clear PO date',
                                          icon: const Icon(Icons.close, size: 20),
                                          onPressed: () => setState(() => _poDate = null),
                                        ),
                                ),
                                isEmpty: _poDate == null,
                                child: Text(_poDate == null ? '' : slashDate(_poDate!)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            BottomActionBar(
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: Text(widget.forGenerate ? 'Done, generate bill' : 'Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({
    required this.title,
    required this.customers,
    required this.typed,
    required this.onPick,
  });

  final String title;
  final List<Customer> customers;
  final String typed;
  final ValueChanged<Customer> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 6),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
            child: Text(title, style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)),
          ),
          for (final customer in customers)
            ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: colors.secondaryContainer,
                child: Text(
                  customer.name.isEmpty ? '?' : customer.name.trim()[0].toUpperCase(),
                  style: TextStyle(color: colors.onSecondaryContainer),
                ),
              ),
              title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: _highlighted(customer.phone, typed, theme),
              onTap: () => onPick(customer),
            ),
        ],
      ),
    );
  }

  /// The phone number with the typed digits in bold.
  Widget _highlighted(String phone, String typed, ThemeData theme) {
    final at = typed.isEmpty ? -1 : phone.indexOf(typed);
    if (at < 0) return Text(phone);
    return Text.rich(TextSpan(children: [
      TextSpan(text: phone.substring(0, at)),
      TextSpan(
        text: typed,
        style: TextStyle(fontWeight: FontWeight.w700, color: theme.colorScheme.primary),
      ),
      TextSpan(text: phone.substring(at + typed.length)),
    ]));
  }
}
