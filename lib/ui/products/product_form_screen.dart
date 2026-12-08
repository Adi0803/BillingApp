import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../data/product_repo.dart';
import '../../logic/money.dart';
import '../common.dart';

const commonUnits = [
  'PCS',
  'KG',
  'FEET',
  'METER',
  'LITRE',
  'BOX',
  'BAG',
  'COIL',
  'SET',
];

/// Add or edit a product. Pops with the saved [Product] (null if deleted or
/// cancelled). [prefill] is what was typed in a search, used as the code if
/// it looks like one and as the name otherwise.
class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.product, this.prefill = ''});

  final Product? product;
  final String prefill;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _size = TextEditingController(text: '1');
  final _unit = TextEditingController();
  final _rate = TextEditingController();
  final _hsn = TextEditingController();
  final _gst = TextEditingController(text: '18');
  late final _checks = FormChecks(fields: const ['code', 'name', 'size', 'unit', 'rate', 'gst'], check: _check);

  /// A code that Save found on another product.
  String? _takenCode;
  bool _saving = false;
  bool _done = false;
  late final String _initialSnapshot;

  bool get _isNew => widget.product == null;

  List<TextEditingController> get _all => [_code, _name, _size, _unit, _rate, _hsn, _gst];

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _code.text = p.code;
      _name.text = p.name;
      _size.text = '${p.unitSize}';
      _unit.text = p.unit;
      _rate.text = paiseToInput(p.ratePaise);
      _hsn.text = p.hsn;
      _gst.text = formatRate(p.gstBp);
    } else {
      final typed = widget.prefill.trim();
      if (RegExp(r'^[A-Za-z0-9]{1,10}$').hasMatch(typed)) {
        _code.text = typed.toUpperCase();
      } else {
        _name.text = typed;
      }
    }
    _initialSnapshot = _snapshot();
    for (final c in _all) {
      c.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    _checks.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  String _snapshot() => _all.map((c) => c.text).join('\u0000');

  bool get _dirty => _snapshot() != _initialSnapshot;

  String get _unitLabel {
    final unit = _unit.text.trim();
    if (unit.isEmpty) return 'unit';
    final size = int.tryParse(_size.text) ?? 1;
    return unitLabelOf(unit, size);
  }

  /// What is wrong with the form right now, field by field.
  Map<String, String> _check() {
    final code = _code.text.trim();
    final size = int.tryParse(_size.text.trim());
    return {
      if (code.isEmpty)
        'code': 'Enter a short code, e.g. BODR5'
      else if (code == _takenCode)
        'code': '$code is already used by another product',
      if (_name.text.trim().isEmpty) 'name': 'Enter the product name',
      if (size == null || size < 1) 'size': 'At least 1',
      if (_unit.text.trim().isEmpty) 'unit': 'Pick or type a unit',
      if (parseRupees(_rate.text) == null) 'rate': 'Enter the rate, e.g. 110 or 110.50',
      if (parseRate(_gst.text) == null) 'gst': 'e.g. 18',
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    final code = _code.text.trim();
    final products = context.read<ProductsModel>();
    if (code.isNotEmpty && await products.repo.codeTaken(code, exceptId: widget.product?.id)) {
      _takenCode = code;
    }
    if (!mounted) return;
    var ok = false;
    setState(() => ok = _checks.validate());
    if (!ok) return;

    final name = _name.text.trim();
    final size = int.tryParse(_size.text.trim());
    final unit = _unit.text.trim();
    final rate = parseRupees(_rate.text);
    final gst = parseRate(_gst.text);
    setState(() => _saving = true);
    final product = Product(
      id: widget.product?.id,
      code: code,
      name: name,
      unit: unit,
      unitSize: size!,
      ratePaise: rate!,
      hsn: _hsn.text.trim(),
      gstBp: gst!,
    );
    try {
      final saved = _isNew ? await products.add(product) : product;
      if (!_isNew) await products.save(product);
      if (!mounted) return;
      _done = true;
      Navigator.pop(context, saved);
    } on DuplicateCodeException {
      setState(() {
        _takenCode = code;
        _checks.validate();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final product = widget.product!;
    final ok = await confirm(
      context,
      title: 'Delete ${product.code}?',
      message: 'It will no longer be offered on new bills. Bills already made keep their copy of it.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<ProductsModel>().delete(product.id!);
    if (!mounted) return;
    _done = true;
    Navigator.pop(context);
  }

  Future<void> _confirmLeave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      message: _isNew ? 'This product will not be added.' : 'Your changes to ${widget.product!.code} will be lost.',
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
    return PopScope(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New product' : 'Edit product'),
          actions: [
            if (!_isNew)
              IconButton(
                tooltip: 'Delete product',
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete,
              ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              // Every field stays built, so a refused Save can scroll to any of them.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: _checks.key('code'),
                      focusNode: _checks.focus('code'),
                      controller: _code,
                      autofocus: _isNew && _code.text.isEmpty,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                        UpperCaseFormatter(),
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Code *',
                        helperText:
                            'Short code to find it fast on bills, e.g. BODR5',
                        errorText: _checks.error('code'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: _checks.key('name'),
                      focusNode: _checks.focus('name'),
                      controller: _name,
                      autofocus: _isNew && _code.text.isNotEmpty,
                      textCapitalization: TextCapitalization.words,
                      inputFormatters: [LengthLimitingTextInputFormatter(80)],
                      decoration: InputDecoration(
                        labelText: 'Name *',
                        hintText: 'e.g. Borewell Drilling 5" Inch',
                        errorText: _checks.error('name'),
                      ),
                    ),
                    const FormSection(
                      'Unit *',
                      subtitle: 'Keep it 1 where you can, e.g. 1 unit = 1 FEET',
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 16, right: 12),
                          child: Text('1 unit ='),
                        ),
                        SizedBox(
                          width: 76,
                          child: TextField(
                            key: _checks.key('size'),
                            focusNode: _checks.focus('size'),
                            controller: _size,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(5),
                            ],
                            textAlign: TextAlign.center,
                            decoration: InputDecoration(errorText: _checks.error('size')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: _checks.key('unit'),
                            focusNode: _checks.focus('unit'),
                            controller: _unit,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
                              UpperCaseFormatter(),
                              LengthLimitingTextInputFormatter(10),
                            ],
                            decoration: InputDecoration(
                              hintText: 'FEET',
                              errorText: _checks.error('unit'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 0,
                      children: [
                        for (final unit in commonUnits)
                          ChoiceChip(
                            label: Text(unit),
                            selected: _unit.text == unit,
                            onSelected: (_) => _unit.text = unit,
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      key: _checks.key('rate'),
                      focusNode: _checks.focus('rate'),
                      controller: _rate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [rupeeInput],
                      decoration: InputDecoration(
                        labelText: 'Rate *',
                        prefixText: '₹ ',
                        suffixText: 'per $_unitLabel',
                        errorText: _checks.error('rate'),
                      ),
                    ),
                    const FormSection('Tax'),
                    TextField(
                      controller: _hsn,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(8),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'HSN / SAC code',
                        hintText: 'e.g. 39172390',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 110,
                          child: TextField(
                            key: _checks.key('gst'),
                            focusNode: _checks.focus('gst'),
                            controller: _gst,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [rateInput],
                            decoration: InputDecoration(
                              labelText: 'GST',
                              suffixText: '%',
                              errorText: _checks.error('gst'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 6,
                              children: [
                                for (final rate in ['0', '5', '18'])
                                  ChoiceChip(
                                    label: Text('$rate%'),
                                    selected: _gst.text == rate,
                                    onSelected: (_) =>
                                        setState(() => _gst.text = rate),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!_isNew) ...[
                      const SizedBox(height: 24),
                      Text(
                        'Changes apply to new bills only. Bills already made keep the old details.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            BottomActionBar(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(_isNew ? 'Save product' : 'Save changes'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
