import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../logic/money.dart';
import '../../logic/product_search.dart';
import '../app_drawer.dart';
import '../common.dart';
import 'product_form_screen.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _open([Product? product]) async {
    await Navigator.push<Product>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: product)),
    );
  }

  Future<void> _loadSamples() async {
    final added = await context.read<AppState>().loadSampleData();
    if (!mounted) return;
    showSnack(context, added == 0 ? 'Sample products are already in the list' : 'Added $added sample products');
  }

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductsModel>().items;
    final results = searchProducts(products, _query);
    return Scaffold(
      appBar: AppBar(title: const Text('Products')),
      drawer: const AppDrawer(),
      floatingActionButton: products.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _open,
              icon: const Icon(Icons.add),
              label: const Text('Add product'),
            ),
      body: products.isEmpty
          ? EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No products yet',
              message: 'Add the items you sell with their code, unit and rate. '
                  'Bills are made from this list.',
              actions: [
                FilledButton.icon(
                  onPressed: _open,
                  icon: const Icon(Icons.add),
                  label: const Text('Add product'),
                ),
                OutlinedButton(onPressed: _loadSamples, child: const Text('Load sample data')),
              ],
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: SearchField(
                    controller: _search,
                    hint: 'Search by code or name',
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                Expanded(
                  child: results.isEmpty
                      ? EmptyState(icon: Icons.search_off, title: 'Nothing matches "$_query"')
                      : ListView.separated(
                          padding: const EdgeInsets.only(bottom: 96),
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
                          itemBuilder: (context, i) => ProductTile(
                            product: results[i],
                            onTap: () => _open(results[i]),
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}

class ProductTile extends StatelessWidget {
  const ProductTile({super.key, required this.product, required this.onTap, this.trailing});

  final Product product;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final details = joinDetails([
      '${formatPaise(p.ratePaise, symbol: true)} per ${p.unitLabel}',
      if (p.hsn.isNotEmpty) 'HSN ${p.hsn}',
      'GST ${formatRate(p.gstBp)}%',
    ]);
    return ListTile(
      onTap: onTap,
      leading: CodeBadge(p.code),
      title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(details),
      trailing: trailing,
    );
  }
}
