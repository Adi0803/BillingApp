import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart' show PdfRaster, PdfRasterImage;
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../pdf/invoice_pdf.dart' show invoiceFileName;
import '../../services/invoice_files.dart';
import '../common.dart';
import 'bill_view.dart';
import 'billing_screen.dart';

/// A generated bill: the invoice as it will look, and Share / Save / Print /
/// Edit. Shown right after generating and when a bill is opened from Bills.
class BillScreen extends StatefulWidget {
  const BillScreen({super.key, required this.billId, this.justGenerated = false});

  final int billId;
  final bool justGenerated;

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  Bill? _bill;
  bool _missing = false;
  Future<Uint8List>? _pdf;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bill = await context.read<AppRepos>().bills.get(widget.billId);
    if (!mounted) return;
    setState(() {
      _bill = bill;
      _missing = bill == null;
      _pdf = bill == null ? null : context.read<InvoiceFiles>().pdf(bill);
    });
  }

  Future<void> _run(Future<void> Function(Bill bill, Uint8List pdf) action) async {
    final bill = _bill;
    final pdf = _pdf;
    if (bill == null || pdf == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(bill, await pdf);
    } on Object catch (e) {
      if (mounted) showSnack(context, 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() => _run((bill, pdf) async {
        await context.read<InvoiceFiles>().share(bill, pdf);
      });

  Future<void> _save() => _run((bill, pdf) async {
        final saved = await context.read<InvoiceFiles>().saveToPhone(bill, pdf);
        if (saved && mounted) showSnack(context, 'Saved ${invoiceFileName(bill)}');
      });

  Future<void> _print() => _run((bill, pdf) => context.read<InvoiceFiles>().printPdf(bill, pdf));

  Future<void> _edit() async {
    final bill = _bill;
    if (bill == null) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BillEditScreen(bill: bill)),
    );
    if (saved == true && mounted) {
      showSnack(context, 'Changes saved');
      await _load();
    }
  }

  Future<void> _delete() async {
    final bill = _bill;
    if (bill == null) return;
    final ok = await confirm(
      context,
      title: 'Delete bill ${bill.invoiceNo}?',
      message: 'It will be removed from Bills and from the customer\'s history. '
          'Its number is not used again.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final repos = context.read<AppRepos>();
    final events = context.read<DataEvents>();
    final messenger = ScaffoldMessenger.of(context);
    await repos.bills.delete(bill.id!);
    events.changed();
    if (!mounted) return;
    Navigator.pop(context);
    snackOn(messenger, 'Bill ${bill.invoiceNo} deleted');
  }

  @override
  Widget build(BuildContext context) {
    final bill = _bill;
    if (_missing) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.receipt_long_outlined, title: 'This bill no longer exists'),
      );
    }
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          // Short enough to fit beside the buttons, even with large text.
          title: bill == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(bill.invoiceNo!),
                    if (widget.justGenerated)
                      Text(
                        'Saved, ready to share',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
          actions: [
            IconButton(
              tooltip: 'Edit bill',
              icon: const Icon(Icons.edit_outlined),
              onPressed: bill == null ? null : _edit,
            ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'delete') _delete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'delete', child: Text('Delete bill')),
              ],
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Invoice'), Tab(text: 'Details')]),
        ),
        body: bill == null
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _PdfPages(pdf: _pdf!, key: ValueKey(_pdf)),
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    child: BillView(bill: bill, invoiceNo: bill.invoiceNo ?? '', shopGstin: bill.shop?.gstin ?? ''),
                  ),
                ],
              ),
        bottomNavigationBar: bill == null
            ? null
            : Material(
                color: theme.colorScheme.surfaceContainer,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                    child: Row(
                      children: [
                        _BarButton(icon: Icons.download_outlined, label: 'Save', onPressed: _busy ? null : _save),
                        _BarButton(icon: Icons.print_outlined, label: 'Print', onPressed: _busy ? null : _print),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _share,
                            icon: const Icon(Icons.share),
                            label: const Text('Share'),
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon), const SizedBox(height: 2), Text(label)],
      ),
    );
  }
}

/// The invoice pages drawn as images. Pinch to zoom.
class _PdfPages extends StatefulWidget {
  const _PdfPages({super.key, required this.pdf});

  final Future<Uint8List> pdf;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> with AutomaticKeepAliveClientMixin {
  final _pages = <PdfRaster>[];
  Object? _error;
  bool _done = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pages.isEmpty && !_done && _error == null) _render();
  }

  Future<void> _render() async {
    final view = View.of(context);
    final physicalWidth = view.physicalSize.width;
    // Sharp at the phone's own resolution, with room to zoom in.
    final dpi = (physicalWidth / 8.27 * 1.6).clamp(110.0, 260.0);
    final invoices = context.read<InvoiceFiles>();
    try {
      final bytes = await widget.pdf;
      final pages = invoices.rasterize(bytes, dpi: dpi).timeout(const Duration(seconds: 20));
      await for (final page in pages) {
        if (!mounted) return;
        setState(() => _pages.add(page));
      }
      if (mounted) setState(() => _done = true);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    if ((_error != null || _done) && _pages.isEmpty) {
      return EmptyState(
        icon: Icons.picture_as_pdf_outlined,
        title: "The preview couldn't be drawn",
        message: 'The PDF itself is fine: Share, Save and Print still work.',
      );
    }
    if (_pages.isEmpty) return const Center(child: CircularProgressIndicator());
    return LayoutBuilder(
      builder: (context, constraints) => ColoredBox(
        color: theme.colorScheme.surfaceContainerHighest,
        child: InteractiveViewer(
          // The pages are taller than the screen: dragging moves through
          // them, pinching zooms in.
          constrained: false,
          minScale: 1,
          maxScale: 4,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (final page in _pages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AspectRatio(
                        aspectRatio: page.width / page.height,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
                          ),
                          child: Image(
                            image: PdfRasterImage(page),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                    ),
                  if (!_done) const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
