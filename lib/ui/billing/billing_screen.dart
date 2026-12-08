import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../logic/bill_editor_controller.dart';
import '../../logic/dates.dart';
import '../../logic/money.dart';
import '../app_drawer.dart';
import '../common.dart';
import '../settings/shop_screen.dart';
import 'bill_preview_screen.dart';
import 'bill_view.dart';
import 'customer_popup.dart';
import 'item_popup.dart';

/// Home screen: the bill in progress. It saves itself as it changes.
class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  bool _generating = false;

  Future<void> _newBill() async {
    final billing = context.read<BillEditorController>();
    if (billing.bill.isBlank) return;
    final ok = await confirm(
      context,
      title: 'Start a new bill?',
      message: 'The items and customer on this bill will be cleared.',
      confirmLabel: 'Clear bill',
      destructive: true,
    );
    if (ok) billing.reset();
  }

  Future<void> _generate() async {
    if (_generating) return;
    final billing = context.read<BillEditorController>();
    final shop = context.read<ShopModel>();
    if (billing.bill.lines.isEmpty) {
      showSnack(context, 'Add at least one item to the bill first');
      return;
    }
    if (!shop.profile.isSet) {
      final open = await confirm(
        context,
        title: 'Add your shop details first',
        message: 'Your shop name, address and GSTIN are printed at the top of every bill.',
        confirmLabel: 'Open shop details',
      );
      if (open && mounted) {
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ShopScreen()));
      }
      return;
    }
    if (!billing.bill.hasCustomer) {
      final choice = await showCustomerPopup(context, bill: billing.bill, forGenerate: true);
      if (choice == null || !mounted) return;
      billing.setCustomer(choice.customer, site: choice.site, poNo: choice.poNo, poDate: choice.poDate);
    }

    setState(() => _generating = true);
    final repos = context.read<AppRepos>();
    final events = context.read<DataEvents>();
    try {
      final saved = await repos.bills.create(billing.bill, shop.profile);
      billing.reset();
      await billing.flush();
      await shop.load();
      events.changed();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => BillScreen(billId: saved.id!, justGenerated: true)),
      );
    } on Object catch (e) {
      if (mounted) showSnack(context, "Couldn't save the bill: $e");
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillEditorController>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('New bill'),
        actions: [
          TextButton.icon(
            onPressed: billing.bill.isBlank ? null : _newBill,
            icon: const Icon(Icons.note_add_outlined),
            label: const Text('New bill'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      drawer: const AppDrawer(),
      body: const BillEditorBody(),
      bottomNavigationBar: _BillTotalBar(
        actionLabel: 'Generate bill',
        busy: _generating,
        onAction: _generate,
      ),
    );
  }
}

/// A generated bill opened for changes. It keeps its invoice number; nothing
/// is saved until "Save changes". Pops with true when saved.
class BillEditScreen extends StatefulWidget {
  const BillEditScreen({super.key, required this.bill});

  final Bill bill;

  @override
  State<BillEditScreen> createState() => _BillEditScreenState();
}

class _BillEditScreenState extends State<BillEditScreen> {
  late final BillEditorController _controller;
  bool _saving = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final shop = context.read<ShopModel>();
    _controller = BillEditorController.existing(
      bill: widget.bill,
      shopGstin: () => widget.bill.shop?.gstin ?? shop.profile.gstin,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final bill = _controller.bill;
    if (bill.lines.isEmpty) {
      showSnack(context, 'A bill needs at least one item. To remove the whole bill, delete it instead.');
      return;
    }
    if (!bill.hasCustomer) {
      showSnack(context, 'Add the customer first');
      return;
    }
    setState(() => _saving = true);
    final repos = context.read<AppRepos>();
    final events = context.read<DataEvents>();
    try {
      await repos.bills.update(bill);
      events.changed();
      if (!mounted) return;
      _done = true;
      Navigator.pop(context, true);
    } on Object catch (e) {
      if (mounted) showSnack(context, "Couldn't save the changes: $e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmLeave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      message: 'Bill ${widget.bill.invoiceNo} stays as it was.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (!discard || !mounted) return;
    setState(() => _done = true);
    Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ChangeNotifierProvider<BillEditorController>.value(
      value: _controller,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => PopScope(
          canPop: _done || !_controller.isDirty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: colors.tertiaryContainer,
              foregroundColor: colors.onTertiaryContainer,
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.maybePop(context),
              ),
              title: Text('Editing ${widget.bill.invoiceNo}'),
            ),
            body: const BillEditorBody(),
            bottomNavigationBar: _BillTotalBar(
              actionLabel: 'Save changes',
              busy: _saving,
              onAction: _save,
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Add item" button and the scrollable bill, for the nearest
/// [BillEditorController]. The page puts the total bar below it.
class BillEditorBody extends StatefulWidget {
  const BillEditorBody({super.key});

  @override
  State<BillEditorBody> createState() => _BillEditorBodyState();
}

class _BillEditorBodyState extends State<BillEditorBody> {
  final _scroll = ScrollController();
  final _lineKeys = <int, GlobalKey>{};
  int _seenFlash = 0;
  late BillEditorController _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = context.read<BillEditorController>();
    _seenFlash = _controller.flashToken;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) => _lineKeys.putIfAbsent(index, GlobalKey.new);

  /// Brings a newly added or changed line into view.
  void _scrollToFlash(BillEditorController billing) {
    if (billing.flashToken == _seenFlash) return;
    _seenFlash = billing.flashToken;
    final index = billing.flashIndex;
    if (index == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _lineKeys[index]?.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
    });
  }

  Future<void> _addItem() async {
    final billing = context.read<BillEditorController>();
    final result = await showItemPopup(context, lines: billing.bill.lines);
    if (result is ItemAdded) billing.addLine(result.line);
  }

  Future<void> _editLine(int index) async {
    final billing = context.read<BillEditorController>();
    final result = await showItemPopup(context, lines: billing.bill.lines, editIndex: index);
    if (!mounted) return;
    switch (result) {
      case ItemModified(:final line):
        billing.replaceLine(index, line);
      case ItemDeleted():
        final removed = billing.deleteLine(index);
        showSnack(
          context,
          'Removed ${removed.code} from line ${index + 1}',
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'UNDO', onPressed: billing.undoDelete),
        );
      case ItemAdded() || null:
        break;
    }
  }

  Future<void> _editCustomer() async {
    final billing = context.read<BillEditorController>();
    final choice = await showCustomerPopup(context, bill: billing.bill);
    if (choice == null) return;
    billing.setCustomer(choice.customer, site: choice.site, poNo: choice.poNo, poDate: choice.poDate);
  }

  Future<void> _pickDate() async {
    final billing = context.read<BillEditorController>();
    final now = DateTime.now();
    final current = billing.bill.invoiceDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: 'Invoice date',
    );
    if (picked != null && dateOnly(picked) != current) billing.setDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillEditorController>();
    final shop = context.watch<ShopModel>();
    _scrollToFlash(billing);
    final bill = billing.bill;
    final theme = Theme.of(context);
    final invoiceNo = billing.editing ? bill.invoiceNo ?? '' : shop.nextInvoiceNo;
    final shopGstin = billing.editing ? bill.shop?.gstin ?? shop.profile.gstin : shop.profile.gstin;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: FilledButton.tonalIcon(
            onPressed: _addItem,
            icon: const Icon(Icons.add),
            label: const Text('Add item to bill'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              textStyle: theme.textTheme.titleMedium,
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
            child: BillView(
              bill: bill,
              invoiceNo: invoiceNo,
              invoicePending: !billing.editing,
              shopGstin: shopGstin,
              onTapDate: _pickDate,
              onTapCustomer: _editCustomer,
              onTapLine: _editLine,
              onTaxModeChanged: billing.setTaxMode,
              lineKeys: _keyFor,
              flashIndex: billing.flashIndex,
              flashToken: billing.flashToken,
            ),
          ),
        ),
      ],
    );
  }
}

/// The item count and grand total, with the bill's main button. It is the
/// page's bottom bar, so messages such as "Removed BODR5 … UNDO" or the
/// backup reminder show above it and never cover the button.
class _BillTotalBar extends StatelessWidget {
  const _BillTotalBar({required this.actionLabel, required this.onAction, required this.busy});

  final String actionLabel;
  final VoidCallback onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bill = context.watch<BillEditorController>().bill;
    final theme = Theme.of(context);
    final totals = bill.totals;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      bill.lines.isEmpty
                          ? 'No items'
                          : bill.lines.length == 1
                              ? '1 item'
                              : '${bill.lines.length} items',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatPaise(totals.grandTotal, symbol: true),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: busy ? null : onAction,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                child: busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
