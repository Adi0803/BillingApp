import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'data/backup.dart';
import 'data/settings_repo.dart';
import 'logic/bill_editor_controller.dart';
import 'logic/dates.dart';
import 'services/file_store.dart';
import 'services/invoice_files.dart';
import 'ui/billing/billing_screen.dart';
import 'ui/bills/bills_screen.dart';
import 'ui/common.dart';
import 'ui/products/products_screen.dart';
import 'ui/settings/backup_screen.dart';

class BillingApp extends StatelessWidget {
  BillingApp({super.key, required this.state});

  final AppState state;
  final _messages = MessagesStayOnTheirScreen();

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
        navigatorObservers: [_messages],
        home: const HomeShell(),
      ),
    );
  }
}

/// Shows the drawer section that is selected. Back from Products or Bills
/// returns to Billing; back on Billing leaves the app (the bill in progress
/// is already saved). With the side menu open, Back only closes the menu.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final AppLifecycleListener _lifecycle;
  late final ShellController _shell;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _saveDraft,
      onPause: _saveDraft,
      onDetach: _saveDraft,
    );
    _shell = context.read<ShellController>()..addListener(_clearMessages);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRemindBackup());
  }

  /// A message belongs to the section it appeared on, such as UNDO on Billing.
  void _clearMessages() => ScaffoldMessenger.of(context).clearSnackBars();

  void _saveDraft() => context.read<BillEditorController>().flush();

  /// Once the newest backup is over a week old, a reminder shows when the app
  /// opens, at most once a day.
  Future<void> _maybeRemindBackup() async {
    final repos = context.read<AppRepos>();
    final now = DateTime.now();
    final lastBackup = await repos.settings.getTime(kvLastBackupAt);
    final remind = shouldRemindBackup(
      now: now,
      lastBackup: lastBackup,
      firstBill: await repos.bills.firstCreatedAt(),
      lastReminder: await repos.settings.getTime(kvBackupReminderAt),
    );
    if (!remind || !mounted) return;
    await repos.settings.setTime(kvBackupReminderAt, now);
    if (!mounted) return;
    showSnack(
      context,
      lastBackup == null
          ? 'No backup yet. Keep a copy of your bills off this phone.'
          : 'Last backup was ${daysAgo(lastBackup, now)}. Time for a new one.',
      action: SnackBarAction(
        label: 'Back up',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
        ),
      ),
      duration: const Duration(seconds: 10),
    );
  }

  @override
  void dispose() {
    _shell.removeListener(_clearMessages);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final section = context.watch<ShellController>().section;
    // While the side menu is open, Back only closes it: the route closes
    // the menu itself when it is allowed to pop. (This also rebuilds the
    // shell as the menu opens and closes.)
    final menuOpen = ModalRoute.of(context)?.willHandlePopInternally ?? false;
    return PopScope(
      canPop: section == Section.billing || menuOpen,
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
