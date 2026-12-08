import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/backup.dart';
import '../../data/settings_repo.dart';
import '../../logic/dates.dart';
import '../common.dart';

enum _Task { saving, sharing, importing }

/// Back up everything to one file, and import a backup (adds only what is
/// missing on this phone).
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  DateTime? _lastBackup;
  bool _loaded = false;
  _Task? _task;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final last = await context.read<AppRepos>().settings.getTime(kvLastBackupAt);
    if (!mounted) return;
    setState(() {
      _lastBackup = last;
      _loaded = true;
    });
  }

  Future<void> _backUp({required bool share}) async {
    final state = context.read<AppState>();
    setState(() => _task = share ? _Task.sharing : _Task.saving);
    try {
      final now = DateTime.now();
      final bytes = await createBackup(state.repos.db, state.files, now: now);
      final name = backupFileName(now);
      final done = share
          ? await state.backupFiles.share(name, bytes)
          : await state.backupFiles.save(name, bytes);
      if (!done) return;
      await state.repos.settings.setTime(kvLastBackupAt, now);
      if (!mounted) return;
      setState(() => _lastBackup = now);
      showSnack(context, share ? 'Backup sent' : 'Backup saved as $name');
    } on Object catch (error, stack) {
      debugPrint('Backup failed: $error\n$stack');
      if (mounted) showSnack(context, "The backup couldn't be made. Please try again.");
    } finally {
      if (mounted) setState(() => _task = null);
    }
  }

  /// Shows the spinner only while the app works, not while a question or
  /// Android's file screen is open.
  void _working(bool on) {
    if (mounted) setState(() => _task = on ? _Task.importing : null);
  }

  Future<void> _import() async {
    final state = context.read<AppState>();
    try {
      final bytes = await state.backupFiles.pick();
      if (bytes == null || !mounted) return;
      _working(true);
      final contents = await readBackup(bytes);
      final plan = await planImport(state.repos.db, contents);
      _working(false);
      if (!mounted) return;
      final go = await showImportPreview(context, plan);
      if (!go || !mounted) return;
      _working(true);
      final result = await importBackup(state.repos.db, state.files, contents);
      await state.reloadAll();
      _working(false);
      if (!mounted) return;
      await showImportResult(context, result);
    } on BackupFormatException catch (error) {
      _working(false);
      if (mounted) await _problem(error.message);
    } on Object catch (error, stack) {
      debugPrint('Import failed: $error\n$stack');
      _working(false);
      if (mounted) {
        await _problem("The backup couldn't be imported. Nothing on this phone was changed.");
      }
    } finally {
      _working(false);
    }
  }

  Future<void> _problem(String message) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Can't use this file"),
          content: Text(message),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final busy = _task != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_loaded) _BackupStatus(lastBackup: _lastBackup),
          const FormSection('Back up'),
          Text(
            'One file with all your products, customers, bills, shop details and images. '
            'Keep it off this phone: on a pendrive, a computer or Google Drive.',
            style: muted,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: busy ? null : () => _backUp(share: false),
            icon: _task == _Task.saving ? const _Spinner() : const Icon(Icons.save_alt),
            label: const Text('Save backup file'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _backUp(share: true),
            icon: _task == _Task.sharing ? const _Spinner() : const Icon(Icons.share_outlined),
            label: const Text('Send backup by WhatsApp, email…'),
          ),
          const SizedBox(height: 8),
          Text(
            'Save shows Android’s save screen: choose Drive to keep it in Google Drive, '
            'or your pendrive to save it there.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          const Divider(height: 32),
          const FormSection('Restore'),
          Text(
            'Adds what this phone is missing from a backup file. '
            'Nothing already on this phone is changed or removed.',
            style: muted,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: busy ? null : _import,
            icon: _task == _Task.importing ? const _Spinner() : const Icon(Icons.restore),
            label: const Text('Import a backup'),
          ),
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

/// "Last backup: 7 Dec 2026 (3 days ago)", in red once it is over a week old.
class _BackupStatus extends StatelessWidget {
  const _BackupStatus({required this.lastBackup});

  final DateTime? lastBackup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final last = lastBackup;
    final now = DateTime.now();
    final overdue = last == null || now.difference(last) > backupInterval;
    final (String title, String detail) = last == null
        ? ('No backup yet', 'Your bills are only on this phone.')
        : (
            'Last backup: ${friendlyDate(last)}',
            '${_capitalised(daysAgo(last, now))}, ${friendlyTime(last)}'
                '${overdue ? '. Time for a new one.' : ''}',
          );
    return Card(
      color: overdue ? colors.errorContainer : colors.secondaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              overdue ? Icons.warning_amber_rounded : Icons.cloud_done_outlined,
              color: overdue ? colors.onErrorContainer : colors.onSecondaryContainer,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: overdue ? colors.onErrorContainer : colors.onSecondaryContainer,
                    ),
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: overdue ? colors.onErrorContainer : colors.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _capitalised(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';

/// "KB000401, KB000402 and 3 more".
String _numberList(List<String> numbers, {int show = 6}) {
  if (numbers.length <= show) return numbers.join(', ');
  return '${numbers.take(show).join(', ')} and ${numbers.length - show} more';
}

/// The summary shown before anything changes. True when the owner chose to
/// add what is missing.
Future<bool> showImportPreview(BuildContext context, ImportPlan plan) async {
  final backup = plan.backup;
  final theme = Theme.of(context);
  final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
  final adds = [
    if (plan.products.isNotEmpty) _count(plan.products.length, 'product', 'products'),
    if (plan.customers.isNotEmpty) _count(plan.customers.length, 'customer', 'customers'),
    if (plan.bills.isNotEmpty) _count(plan.bills.length, 'bill', 'bills'),
    if (plan.copiesShop) 'Shop details',
  ];
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(plan.addsAnything ? 'Add from this backup?' : 'Nothing to add'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Backup of ${friendlyDate(backup.createdAt)}, ${friendlyTime(backup.createdAt)}',
            style: theme.textTheme.titleSmall,
          ),
          Text(
            joinDetails([
              _count(backup.products.length, 'product', 'products'),
              _count(backup.customers.length, 'customer', 'customers'),
              _count(backup.bills.length, 'bill', 'bills'),
            ]),
            style: muted,
          ),
          const SizedBox(height: 16),
          if (adds.isEmpty)
            const Text('Everything in this backup is already on this phone.')
          else ...[
            Text('Not on this phone yet:', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final line in adds)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(line),
                  ],
                ),
              ),
          ],
          if (plan.clashes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              '${_count(plan.clashes.length, 'bill', 'bills')} will be left out, because '
              '${plan.clashes.length == 1 ? 'its number is' : 'their numbers are'} used by '
              'other bills on this phone: ${_numberList(plan.clashes)}.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          if (adds.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Nothing already on this phone is changed.', style: muted),
          ],
        ],
      ),
      actions: plan.addsAnything
          ? [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add missing')),
            ]
          : [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('OK')),
            ],
    ),
  );
  return result ?? false;
}

/// What the import added; a dialog when bills were left out, else a message.
Future<void> showImportResult(BuildContext context, ImportResult result) async {
  final added = [
    if (result.products > 0) _count(result.products, 'product', 'products'),
    if (result.customers > 0) _count(result.customers, 'customer', 'customers'),
    if (result.bills > 0) _count(result.bills, 'bill', 'bills'),
    if (result.shopCopied) 'the shop details',
  ];
  final next = result.nextInvoiceNo;
  final summary = [
    added.isEmpty
        ? 'Nothing was missing.'
        : 'Added ${added.length == 1 ? added.single : '${added.take(added.length - 1).join(', ')} and ${added.last}'}.',
    // Otherwise the jump in numbers (e.g. KB000004 to KB003001) looks odd.
    if (next != null) 'Your next bill is $next, after the bills you imported.',
  ].join(' ');
  if (result.clashes.isEmpty) {
    showSnack(context, summary, duration: next == null ? null : const Duration(seconds: 8));
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Backup imported'),
      content: Text(
        '$summary\n\nLeft out, because the numbers are used by other bills on this phone: '
        '${result.clashes.join(', ')}.',
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
}
