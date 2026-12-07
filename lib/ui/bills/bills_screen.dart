import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../logic/dates.dart';
import '../../logic/money.dart';
import '../app_drawer.dart';
import '../billing/bill_preview_screen.dart';
import '../common.dart';
import 'customer_page.dart';

/// Every bill, and every customer with their bills, in two tabs.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final _search = TextEditingController();
  late final DataEvents _events;
  String _query = '';
  List<BillSummary>? _bills;
  List<CustomerSummary>? _customers;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _events = context.read<DataEvents>()..addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _events.removeListener(_reload);
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final request = ++_request;
    final repos = context.read<AppRepos>();
    final results = await Future.wait([
      repos.bills.list(query: _query),
      repos.customers.summaries(query: _query),
    ]);
    if (!mounted || request != _request) return;
    setState(() {
      _bills = results[0] as List<BillSummary>;
      _customers = results[1] as List<CustomerSummary>;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bills = _bills;
    final customers = _customers;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Bills & customers'),
          bottom: TabBar(
            tabs: [
              Tab(text: bills == null ? 'All bills' : 'All bills (${bills.length})'),
              Tab(text: customers == null ? 'Customers' : 'Customers (${customers.length})'),
            ],
          ),
        ),
        drawer: const AppDrawer(),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: SearchField(
                controller: _search,
                hint: 'Invoice no., name or phone',
                onChanged: (value) {
                  _query = value;
                  _reload();
                },
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _list(
                    items: bills,
                    empty: _query.trim().isEmpty
                        ? EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'No bills yet',
                            message: 'Bills you generate appear here, newest first.',
                            actions: [
                              FilledButton(
                                onPressed: () => context.read<ShellController>().go(Section.billing),
                                child: const Text('Make a bill'),
                              ),
                            ],
                          )
                        : EmptyState(icon: Icons.search_off, title: 'No bill matches "${_query.trim()}"'),
                    row: (bill) => BillRow(bill: bill),
                  ),
                  _list(
                    items: customers,
                    empty: _query.trim().isEmpty
                        ? const EmptyState(
                            icon: Icons.people_outline,
                            title: 'No customers yet',
                            message: 'Customers are saved when you add them to a bill.',
                          )
                        : EmptyState(icon: Icons.search_off, title: 'No customer matches "${_query.trim()}"'),
                    row: (summary) => CustomerRow(summary: summary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list<T>({required List<T>? items, required Widget empty, required Widget Function(T) row}) {
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return empty;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, i) => row(items[i]),
    );
  }
}

/// One bill in a list: number, total, customer and date.
class BillRow extends StatelessWidget {
  const BillRow({super.key, required this.bill, this.showCustomer = true});

  final BillSummary bill;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final items = bill.itemCount == 1 ? '1 item' : '${bill.itemCount} items';
    return ListTile(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => BillScreen(billId: bill.id)),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              showCustomer ? bill.custName : bill.invoiceNo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatPaise(bill.totalPaise, symbol: true),
            style: theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      subtitle: Text(
        joinDetails([
          if (showCustomer) bill.invoiceNo,
          friendlyDate(bill.invoiceDate),
          items,
        ]),
        style: muted,
      ),
    );
  }
}

/// One customer in a list: name, phone and their bills so far.
class CustomerRow extends StatelessWidget {
  const CustomerRow({super.key, required this.summary});

  final CustomerSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = summary.customer;
    final now = DateTime.now();
    final last = summary.lastBillDate;
    final history = [
      if (summary.billCount == 0) 'no bills yet',
      if (summary.billCount > 0) summary.billCount == 1 ? '1 bill' : '${summary.billCount} bills',
      if (summary.billCount > 0 && last != null) 'last ${friendlyDate(last, withYear: last.year != now.year)}',
    ];
    return ListTile(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => CustomerPage(customerId: c.id!)),
      ),
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        child: Text(
          c.name.trim().isEmpty ? '?' : c.name.trim()[0].toUpperCase(),
          style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
          ),
          if (summary.billCount > 0) ...[
            const SizedBox(width: 12),
            Text(
              formatPaiseShort(summary.totalPaise),
              style: theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ],
      ),
      subtitle: Text(
        joinDetails([c.phone, ...history]),
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
