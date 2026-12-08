import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../logic/money.dart';
import '../../logic/product_search.dart';
import '../common.dart';
import '../products/product_form_screen.dart';

/// What the item pop-up asked for.
sealed class ItemPopupResult {
  const ItemPopupResult();
}

class ItemAdded extends ItemPopupResult {
  const ItemAdded(this.line);
  final BillLine line;
}

class ItemModified extends ItemPopupResult {
  const ItemModified(this.line);
  final BillLine line;
}

class ItemDeleted extends ItemPopupResult {
  const ItemDeleted();
}

/// Opens the pop-up that adds a line ([editIndex] null) or changes line
/// [editIndex] of [lines]. ✕, a tap outside or Back closes it with no change
/// (null).
Future<ItemPopupResult?> showItemPopup(
  BuildContext context, {
  required List<BillLine> lines,
  int? editIndex,
}) {
  return showModalBottomSheet<ItemPopupResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => ItemPopup(lines: lines, editIndex: editIndex),
  );
}

class ItemPopup extends StatefulWidget {
  const ItemPopup({super.key, required this.lines, this.editIndex});

  final List<BillLine> lines;
  final int? editIndex;

  @override
  State<ItemPopup> createState() => _ItemPopupState();
}

class _ItemPopupState extends State<ItemPopup> {
  final _search = TextEditingController();
  final _qty = TextEditingController();
  String _query = '';

  /// The item being added or changed. Null while searching.
  BillLine? _item;
  bool _searching = true;
  String? _qtyError;

  bool get _editing => widget.editIndex != null;

  @override
  void initState() {
    super.initState();
    final index = widget.editIndex;
    if (index != null) {
      _item = widget.lines[index];
      // Selected, so typing a new quantity replaces the old one.
      final qty = '${_item!.qty}';
      _qty.value = TextEditingValue(text: qty, selection: TextSelection(baseOffset: 0, extentOffset: qty.length));
      _searching = false;
    }
    _qty.addListener(() => setState(() => _qtyError = null));
  }

  @override
  void dispose() {
    _search.dispose();
    _qty.dispose();
    super.dispose();
  }

  int? get _qtyValue {
    final value = int.tryParse(_qty.text.trim());
    return value == null || value < 1 ? null : value;
  }

  void _pick(Product product) {
    setState(() {
      _item = BillLine.fromProduct(product, _qtyValue ?? 1);
      _searching = false;
    });
  }

  Future<void> _newProduct() async {
    final created = await Navigator.push<Product>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormScreen(prefill: _query)),
    );
    if (created != null && mounted) _pick(created);
  }

  void _submit() {
    final item = _item;
    if (item == null) return;
    final qty = _qtyValue;
    if (qty == null) {
      setState(() => _qtyError = _qty.text.trim().isEmpty ? 'Enter the quantity' : 'At least 1');
      return;
    }
    final line = item.withQty(qty);
    Navigator.pop(context, _editing ? ItemModified(line) : ItemAdded(line));
  }

  /// "Already on line 3" when the same item is on the bill elsewhere.
  String? _duplicateHint(BillLine item) {
    for (var i = 0; i < widget.lines.length; i++) {
      if (i == widget.editIndex) continue;
      if (widget.lines[i].sameItemAs(item)) {
        return _editing ? 'Also on line ${i + 1}' : 'Already on line ${i + 1}. Adding it again makes a new line.';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = _editing ? 'Line ${widget.editIndex! + 1}' : 'Add item';
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            if (_searching) ..._searchPart(context) else ..._quantityPart(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _searchPart(BuildContext context) {
    final theme = Theme.of(context);
    final products = context.watch<ProductsModel>().items;
    final results = searchProducts(products, _query);
    final onBill = <String, int>{};
    for (var i = 0; i < widget.lines.length; i++) {
      onBill.putIfAbsent(widget.lines[i].code, () => i);
    }

    if (products.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            children: [
              Icon(Icons.inventory_2_outlined, size: 40, color: theme.colorScheme.outline),
              const SizedBox(height: 8),
              Text('No products yet', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Add the items you sell first. Each one gets a short code, a unit and a rate.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _newProduct,
                    icon: const Icon(Icons.add),
                    label: const Text('Add product'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final added = await context.read<AppState>().loadSampleData();
                      if (context.mounted) showSnack(context, 'Added $added sample products');
                    },
                    child: const Text('Load sample data'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ];
    }

    final typed = _query.trim();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SearchField(
          controller: _search,
          hint: 'Code or name, e.g. bodr5',
          autofocus: true,
          onChanged: (value) => setState(() => _query = value),
          onSubmitted: (_) {
            if (results.length == 1) _pick(results.single);
          },
        ),
      ),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            for (final product in results)
              ListTile(
                leading: CodeBadge(product.code),
                title: Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  joinDetails([
                    '${formatPaise(product.ratePaise, symbol: true)} per ${product.unitLabel}',
                    if (onBill[product.code] != null) 'on line ${onBill[product.code]! + 1}',
                  ]),
                ),
                onTap: () => _pick(product),
              ),
            if (results.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(
                  'No product matches "$typed".',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ListTile(
              leading: SizedBox(
                width: 78,
                child: Icon(Icons.add_circle_outline, color: theme.colorScheme.primary),
              ),
              title: Text(
                typed.isEmpty ? 'New product' : 'New product "$typed"',
                style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w500),
              ),
              onTap: _newProduct,
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _quantityPart(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = _item!;
    final qty = _qtyValue;
    final hint = _duplicateHint(item);
    return [
      // The details scroll on very small screens; the buttons below always
      // stay in view above the keyboard.
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      CodeBadge(item.code, width: 72),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // In full, even with large text: it is how the
                            // right item is recognised.
                            Text(
                              item.name,
                              style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                            ),
                            Text(
                              joinDetails([
                                '${formatPaise(item.ratePaise, symbol: true)} per ${item.unitLabel}',
                                'GST ${formatRate(item.gstBp)}%',
                              ]),
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _searching = true;
                          _search.clear();
                          _query = '';
                        }),
                        child: const Text('Change'),
                      ),
                    ],
                  ),
                ),
              ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 16, color: colors.tertiary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: colors.tertiary)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              TextField(
                controller: _qty,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                style: theme.textTheme.titleLarge,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: item.unitSize == 1 ? item.unit : 'units of ${item.unitLabel}',
                  errorText: _qtyError,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  qty == null
                      ? 'Amount appears as you type'
                      : '$qty × ${formatPaise(item.ratePaise, symbol: true)} = '
                          '${formatPaise(item.withQty(qty).amountPaise, symbol: true)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: qty == null ? colors.onSurfaceVariant : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: _editing
            ? Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, const ItemDeleted()),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        side: BorderSide(color: colors.error.withValues(alpha: 0.6)),
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: const Text('Modify'),
                    ),
                  ),
                ],
              )
            : FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.add),
                label: const Text('Add to bill'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
      ),
    ];
  }
}
