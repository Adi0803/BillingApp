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
  final _errors = <String, String>{};
  bool _saving = false;

  bool get _isNew => widget.product == null;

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
    for (final c in [_size, _unit]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _size, _unit, _rate, _hsn, _gst]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _unitLabel {
    final unit = _unit.text.trim();
    if (unit.isEmpty) return 'unit';
    final size = int.tryParse(_size.text) ?? 1;
    return unitLabelOf(unit, size);
  }

  Future<void> _save() async {
    if (_saving) return;
    final code = _code.text.trim();
    final name = _name.text.trim();
    final size = int.tryParse(_size.text.trim());
    final unit = _unit.text.trim();
    final rate = parseRupees(_rate.text);
    final gst = parseRate(_gst.text);
    final errors = <String, String>{
      if (code.isEmpty) 'code': 'Enter a short code, e.g. BODR5',
      if (name.isEmpty) 'name': 'Enter the product name',
      if (size == null || size < 1) 'size': 'At least 1',
      if (unit.isEmpty) 'unit': 'Pick or type a unit',
      if (rate == null) 'rate': 'Enter the rate, e.g. 110 or 110.50',
      if (gst == null) 'gst': 'e.g. 18',
    };
    final products = context.read<ProductsModel>();
    if (code.isNotEmpty &&
        await products.repo.codeTaken(code, exceptId: widget.product?.id)) {
      errors['code'] = '$code is already used by another product';
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
    });
    if (errors.isNotEmpty) return;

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
      if (mounted) Navigator.pop(context, saved);
    } on DuplicateCodeException {
      setState(
        () => _errors['code'] = '$code is already used by another product',
      );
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
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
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
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                TextField(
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
                    errorText: _errors['code'],
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  autofocus: _isNew && _code.text.isNotEmpty,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(80)],
                  decoration: InputDecoration(
                    labelText: 'Name *',
                    hintText: 'e.g. Borewell Drilling 5" Inch',
                    errorText: _errors['name'],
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
                        controller: _size,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(5),
                        ],
                        textAlign: TextAlign.center,
                        decoration: InputDecoration(errorText: _errors['size']),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _unit,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
                          UpperCaseFormatter(),
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: InputDecoration(
                          hintText: 'FEET',
                          errorText: _errors['unit'],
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
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [rupeeInput],
                  decoration: InputDecoration(
                    labelText: 'Rate *',
                    prefixText: '₹ ',
                    suffixText: 'per $_unitLabel',
                    errorText: _errors['rate'],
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
                        controller: _gst,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [rateInput],
                        decoration: InputDecoration(
                          labelText: 'GST',
                          suffixText: '%',
                          errorText: _errors['gst'],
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
    );
  }
}
