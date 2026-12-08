import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../logic/bill_editor_controller.dart';
import '../../logic/gstin.dart';
import '../../logic/money.dart';
import '../billing/customer_popup.dart';
import '../common.dart';
import 'bills_screen.dart';

/// One customer: their details (editable) and all their bills.
class CustomerPage extends StatefulWidget {
  const CustomerPage({super.key, required this.customerId});

  final int customerId;

  @override
  State<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends State<CustomerPage> {
  late final DataEvents _events;
  Customer? _customer;
  List<BillSummary>? _bills;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _events = context.read<DataEvents>()..addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _events.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final repos = context.read<AppRepos>();
    final customer = await repos.customers.byId(widget.customerId);
    final bills = await repos.bills.list(customerId: widget.customerId);
    if (!mounted) return;
    setState(() {
      _customer = customer;
      _missing = customer == null;
      _bills = bills;
    });
  }

  Future<void> _edit() async {
    final customer = _customer;
    if (customer == null) return;
    final updated = await showCustomerEditor(context, customer);
    if (updated == null || !mounted) return;
    context.read<DataEvents>().changed();
    showSnack(context, 'Customer details saved. Bills already made keep the old details.');
  }

  Future<void> _newBill() async {
    final customer = _customer;
    if (customer == null) return;
    final billing = context.read<BillEditorController>();
    final shell = context.read<ShellController>();
    if (!billing.bill.isBlank) {
      final ok = await confirm(
        context,
        title: 'Replace the bill in progress?',
        message: 'The bill you were making will be cleared and a new one started for ${customer.name}.',
        confirmLabel: 'Start new bill',
      );
      if (!ok || !mounted) return;
    }
    billing.reset(customer: customer);
    shell.go(Section.billing);
    Navigator.popUntil(context, (route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final customer = _customer;
    final bills = _bills;
    if (_missing) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.person_off_outlined, title: 'This customer no longer exists'),
      );
    }
    if (customer == null || bills == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    final total = bills.fold<int>(0, (sum, b) => sum + b.totalPaise);
    final state = gstinStateName(customer.gstin);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newBill,
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('New bill for this customer'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _edit,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(customer.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                            if (customer.address.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(customer.address, style: theme.textTheme.bodyMedium),
                            ],
                            const SizedBox(height: 4),
                            Text(customer.phone, style: muted),
                            if (customer.gstin.isNotEmpty)
                              Text('GSTIN ${customer.gstin}${state == null ? '' : ' · $state'}', style: muted),
                          ],
                        ),
                      ),
                      Icon(Icons.edit_outlined, size: 20, color: colors.primary),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              bills.isEmpty
                  ? 'No bills yet'
                  : '${bills.length == 1 ? '1 bill' : '${bills.length} bills'} · ${formatPaise(total, symbol: true)}',
              style: theme.textTheme.titleSmall?.copyWith(color: colors.primary),
            ),
          ),
          for (final bill in bills) BillRow(bill: bill, showCustomer: false),
        ],
      ),
    );
  }
}
