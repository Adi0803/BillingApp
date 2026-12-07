import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'logic/bill_editor_controller.dart';
import 'services/file_store.dart';
import 'services/invoice_files.dart';
import 'ui/billing/billing_screen.dart';
import 'ui/bills/bills_screen.dart';
import 'ui/common.dart';
import 'ui/products/products_screen.dart';

class BillingApp extends StatelessWidget {
  const BillingApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppState>.value(value: state),
        Provider<AppRepos>.value(value: state.repos),
        Provider<FileStore>.value(value: state.files),
        Provider<InvoiceFiles>.value(value: state.invoices),
        ChangeNotifierProvider<ProductsModel>.value(value: state.products),
        ChangeNotifierProvider<ShopModel>.value(value: state.shop),
        ChangeNotifierProvider<BillEditorController>.value(value: state.billing),
        ChangeNotifierProvider<ShellController>.value(value: state.shell),
        ChangeNotifierProvider<DataEvents>.value(value: state.events),
      ],
      child: MaterialApp(
        title: 'BillingApp',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: const HomeShell(),
      ),
    );
  }
}

/// Shows the drawer section that is selected. Back from Products or Bills
/// returns to Billing; back on Billing leaves the app (the bill in progress
/// is already saved).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _saveDraft,
      onPause: _saveDraft,
      onDetach: _saveDraft,
    );
  }

  void _saveDraft() => context.read<BillEditorController>().flush();

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final section = context.watch<ShellController>().section;
    return PopScope(
      canPop: section == Section.billing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.read<ShellController>().go(Section.billing);
      },
      child: switch (section) {
        Section.billing => const BillingScreen(),
        Section.products => const ProductsScreen(),
        Section.bills => const BillsScreen(),
      },
    );
  }
}
