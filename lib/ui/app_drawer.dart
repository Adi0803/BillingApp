import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import 'settings/backup_screen.dart';
import 'settings/shop_screen.dart';

/// The side menu opened from ☰.
class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<ShellController>();
    final shop = context.watch<ShopModel>().profile;
    final theme = Theme.of(context);
    return NavigationDrawer(
      selectedIndex: shell.section.index,
      onDestinationSelected: (index) {
        Navigator.pop(context);
        if (index < Section.values.length) {
          shell.go(Section.values[index]);
          return;
        }
        final Widget page = index == Section.values.length ? const ShopScreen() : const BackupScreen();
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('BillingApp', style: theme.textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(
                shop.isSet ? shop.name : 'Shop details not set yet',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: Text('Billing'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: Text('Products'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history),
          label: Text('Bills & customers'),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8),
          child: Divider(),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.storefront_outlined),
          label: Text('Shop details'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.settings_backup_restore),
          label: Text('Backup & restore'),
        ),
      ],
    );
  }
}
