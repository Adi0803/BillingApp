import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../logic/bill_math.dart';
import '../../logic/dates.dart';
import '../../logic/gstin.dart';
import '../../logic/money.dart';

/// "740 FEET × ₹110.00", or "10 units of 2 METER × ₹180.00" when one unit
/// holds more than one of something.
String lineQuantityText(BillLine line) {
  final rate = formatPaise(line.ratePaise, symbol: true);
  if (line.unitSize == 1) return '${line.qty} ${line.unit} × $rate';
  return '${line.qty} ${line.qty == 1 ? 'unit' : 'units'} of ${line.unitLabel} × $rate';
}

/// The bill laid out for a phone: invoice number and date, the customer box,
/// two-row item lines and the totals. Used by the billing screen (with tap
/// handlers) and read-only in the bill details.
class BillView extends StatelessWidget {
  const BillView({
    super.key,
    required this.bill,
    required this.invoiceNo,
    this.invoicePending = false,
    this.shopGstin = '',
    this.onTapDate,
    this.onTapCustomer,
    this.onTapLine,
    this.onTaxModeChanged,
    this.lineKeys,
    this.flashIndex,
    this.flashToken = 0,
  });

  final Bill bill;
  final String invoiceNo;

  /// True for a bill in progress: the number is only given when generated.
  final bool invoicePending;
  final String shopGstin;
  final VoidCallback? onTapDate;
  final VoidCallback? onTapCustomer;
  final ValueChanged<int>? onTapLine;
  final ValueChanged<TaxMode>? onTaxModeChanged;

  /// Keys for the line rows, so the screen can scroll to a line.
  final GlobalKey Function(int index)? lineKeys;
  final int? flashIndex;
  final int flashToken;

  bool get _editable => onTapLine != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = bill.totals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InvoiceHeader(
          invoiceNo: invoiceNo,
          pending: invoicePending,
          date: bill.invoiceDate,
          onTapDate: onTapDate,
        ),
        const SizedBox(height: 12),
        _CustomerBox(bill: bill, onTap: onTapCustomer),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            bill.lines.isEmpty ? 'Items' : 'Items (${bill.lines.length})',
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
          ),
        ),
        const SizedBox(height: 4),
        if (bill.lines.isEmpty)
          _NoItems(editable: _editable)
        else
          for (var i = 0; i < bill.lines.length; i++)
            _LineRow(
              key: lineKeys?.call(i),
              index: i,
              line: bill.lines[i],
              onTap: onTapLine == null ? null : () => onTapLine!(i),
              flash: flashIndex == i,
              flashToken: flashToken,
            ),
        if (bill.lines.isNotEmpty) ...[
          const Divider(height: 24),
          _TotalsBlock(
            bill: bill,
            totals: totals,
            shopGstin: shopGstin,
            onTaxModeChanged: onTaxModeChanged,
          ),
        ],
      ],
    );
  }
}

class _InvoiceHeader extends StatelessWidget {
  const _InvoiceHeader({
    required this.invoiceNo,
    required this.pending,
    required this.date,
    required this.onTapDate,
  });

  final String invoiceNo;
  final bool pending;
  final DateTime date;
  final VoidCallback? onTapDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Invoice', style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: invoiceNo,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: pending ? muted : null,
                      ),
                    ),
                    if (pending)
                      TextSpan(
                        // Kept together: with large text the whole phrase
                        // moves under the number instead of splitting.
                        text: '  given\u00A0on\u00A0generate',
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                  ]),
                ),
              ],
            ),
          ),
        ),
        InkWell(
          onTap: onTapDate,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Date', style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(slashDate(date), style: theme.textTheme.titleMedium),
                    if (onTapDate != null) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.edit_calendar_outlined, size: 18, color: theme.colorScheme.primary),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CustomerBox extends StatelessWidget {
  const _CustomerBox({required this.bill, required this.onTap});

  final Bill bill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (!bill.hasCustomer) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Row(
              children: [
                Icon(Icons.person_add_alt_1_outlined, color: colors.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Add customer', style: theme.textTheme.titleMedium?.copyWith(color: colors.primary)),
                      Text(
                        'Phone, name, address, GSTIN',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final state = gstinStateName(bill.custGstin);
    final details = <String>[
      if (bill.site.isNotEmpty) 'Site: ${bill.site}',
      if (bill.poNo.isNotEmpty) 'PO: ${bill.poNo}',
      if (bill.poDate != null) 'PO date: ${slashDate(bill.poDate!)}',
    ];
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bill to', style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    Text(bill.custName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (bill.custAddress.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(bill.custAddress, style: theme.textTheme.bodyMedium),
                    ],
                    const SizedBox(height: 4),
                    Text(bill.custPhone, style: muted),
                    if (bill.custGstin.isNotEmpty)
                      Text('GSTIN ${bill.custGstin}${state == null ? '' : ' · $state'}', style: muted),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(details.join(' · '), style: muted),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(Icons.edit_outlined, size: 20, color: colors.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoItems extends StatelessWidget {
  const _NoItems({required this.editable});

  final bool editable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        editable ? 'No items yet.\nTap "Add item to bill" above.' : 'No items',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class _LineRow extends StatefulWidget {
  const _LineRow({
    super.key,
    required this.index,
    required this.line,
    required this.onTap,
    required this.flash,
    required this.flashToken,
  });

  final int index;
  final BillLine line;
  final VoidCallback? onTap;
  final bool flash;
  final int flashToken;

  @override
  State<_LineRow> createState() => _LineRowState();
}

class _LineRowState extends State<_LineRow> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
    value: 0,
  );

  @override
  void initState() {
    super.initState();
    if (widget.flash) _glow.forward(from: 0);
  }

  @override
  void didUpdateWidget(_LineRow old) {
    super.didUpdateWidget(old);
    if (widget.flash && widget.flashToken != old.flashToken) _glow.forward(from: 0);
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final line = widget.line;
    final figures = const [FontFeature.tabularFigures()];
    return AnimatedBuilder(
      animation: _glow,
      builder: (context, child) {
        // Bright at first, fading out: shows where the change landed.
        final strength = _glow.isAnimating ? 1 - Curves.easeIn.transform(_glow.value) : 0.0;
        return Material(
          color: Color.lerp(Colors.transparent, colors.primaryContainer, strength),
          borderRadius: BorderRadius.circular(10),
          child: child,
        );
      },
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '${widget.index + 1}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(line.name, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                    const SizedBox(height: 2),
                    Text(
                      '${line.code} · ${lineQuantityText(line)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: figures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatPaise(line.amountPaise),
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                  fontFeatures: figures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TotalsBlock extends StatelessWidget {
  const _TotalsBlock({
    required this.bill,
    required this.totals,
    required this.shopGstin,
    required this.onTaxModeChanged,
  });

  final Bill bill;
  final BillTotals totals;
  final String shopGstin;
  final ValueChanged<TaxMode>? onTaxModeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const figures = [FontFeature.tabularFigures()];
    final body = theme.textTheme.bodyLarge?.copyWith(fontFeatures: figures);

    Widget row(String label, int paise, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Row(
            children: [
              Expanded(child: Text(label, style: style ?? body)),
              Text(formatPaise(paise), style: style ?? body),
            ],
          ),
        );

    final customerState = gstinStateName(bill.custGstin);
    String? taxNote;
    if (!bill.taxModeManual && customerState != null && gstinStateCode(shopGstin) != null) {
      taxNote = bill.taxMode == TaxMode.inter
          ? 'Customer is in $customerState, another state: IGST'
          : 'Customer is in $customerState, same state: CGST + SGST';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row('Subtotal', totals.subtotal),
        if (totals.taxable && onTaxModeChanged != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text('GST', style: body),
                const SizedBox(width: 12),
                Expanded(
                  child: SegmentedButton<TaxMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: TaxMode.intra, label: Text('CGST + SGST')),
                      ButtonSegment(value: TaxMode.inter, label: Text('IGST')),
                    ],
                    selected: {bill.taxMode},
                    onSelectionChanged: (selection) => onTaxModeChanged!(selection.first),
                  ),
                ),
              ],
            ),
          ),
          if (taxNote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
              child: Text(taxNote, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ),
          const SizedBox(height: 6),
        ],
        if (totals.taxable && totals.mode == TaxMode.intra) ...[
          row(totals.cgstLabel, totals.cgst),
          row(totals.sgstLabel, totals.sgst),
        ],
        if (totals.taxable && totals.mode == TaxMode.inter) row(totals.igstLabel, totals.igst),
        if (!totals.taxable)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Text('No GST on these items', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          ),
        row('Round off', totals.roundOff),
        const Divider(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(child: Text('Grand total', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              Text(
                formatPaise(totals.grandTotal, symbol: true),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: figures),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            amountInWords(totals.grandTotal),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, fontStyle: FontStyle.italic),
          ),
        ),
      ],
    );
  }
}
