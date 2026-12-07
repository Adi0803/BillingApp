import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../data/models.dart';
import '../../data/settings_repo.dart';
import '../../logic/bill_editor_controller.dart';
import '../../logic/gstin.dart';
import '../../services/file_store.dart';
import '../../services/images.dart';
import '../common.dart';

final _ifscPattern = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');
final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _prefixPattern = RegExp(r'^[A-Z0-9]{1,6}$');

/// Details printed on every bill, entered once.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final _name = TextEditingController();
  final _phones = TextEditingController();
  final _address = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _gstin = TextEditingController();
  final _bankName = TextEditingController();
  final _accountNo = TextEditingController();
  final _ifsc = TextEditingController();
  final _branch = TextEditingController();
  final _prefix = TextEditingController();
  final _nextNo = TextEditingController();
  final _footer = TextEditingController();

  late final ShopProfile _initial;
  late final int _initialNext;
  String? _headerImage;
  String? _stampImage;
  final _errors = <String, String>{};
  bool _saving = false;
  bool _done = false;
  String? _loadingImage;

  List<TextEditingController> get _all => [
        _name, _phones, _address, _email, _website, _gstin, _bankName, //
        _accountNo, _ifsc, _branch, _prefix, _nextNo, _footer,
      ];

  @override
  void initState() {
    super.initState();
    final shop = context.read<ShopModel>();
    _initial = shop.profile;
    _initialNext = shop.nextNumber;
    final s = _initial;
    _name.text = s.name;
    _phones.text = s.phones;
    _address.text = s.address;
    _email.text = s.email;
    _website.text = s.website;
    _gstin.text = s.gstin;
    _bankName.text = s.bankName;
    _accountNo.text = s.accountNo;
    _ifsc.text = s.ifsc;
    _branch.text = s.branch;
    _prefix.text = s.invoicePrefix;
    _nextNo.text = '$_initialNext';
    _footer.text = s.footer;
    _headerImage = s.headerImagePath;
    _stampImage = s.stampImagePath;
    for (final c in _all) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  ShopProfile get _current => ShopProfile(
        name: _name.text.trim(),
        phones: _phones.text.trim(),
        address: _address.text.trim(),
        email: _email.text.trim(),
        website: _website.text.trim(),
        gstin: normalizeGstin(_gstin.text),
        bankName: _bankName.text.trim(),
        accountNo: _accountNo.text.trim(),
        ifsc: _ifsc.text.trim(),
        branch: _branch.text.trim(),
        invoicePrefix: _prefix.text.trim(),
        footer: _footer.text.trim(),
        headerImagePath: _headerImage,
        stampImagePath: _stampImage,
      );

  bool get _dirty =>
      !mapEquals(_current.toJson(), _initial.toJson()) || _nextNo.text.trim() != '$_initialNext';

  Future<void> _save() async {
    if (_saving) return;
    final profile = _current;
    final next = int.tryParse(_nextNo.text.trim());
    final errors = <String, String>{
      if (profile.name.isEmpty) 'name': 'Enter the shop name; it is printed at the top of every bill',
      'gstin': ?gstinError(profile.gstin),
      if (profile.ifsc.isNotEmpty && !_ifscPattern.hasMatch(profile.ifsc))
        'ifsc': 'Should look like SBIN0001234 (11 characters)',
      if (profile.email.isNotEmpty && !_emailPattern.hasMatch(profile.email)) 'email': 'Check the email address',
      if (!_prefixPattern.hasMatch(profile.invoicePrefix)) 'prefix': 'Letters or digits, e.g. KB',
      if (next == null || next < 1) 'next': 'From 1 to 999999',
    };
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
    });
    if (errors.isNotEmpty) {
      showSnack(context, errors.length == 1 ? 'Please fix the field marked in red' : 'Please fix the fields marked in red');
      return;
    }
    setState(() => _saving = true);
    final shop = context.read<ShopModel>();
    final billing = context.read<BillEditorController>();
    final messenger = ScaffoldMessenger.of(context);
    await shop.save(profile, next!);
    billing.refreshAutoTaxMode();
    if (!mounted) return;
    setState(() => _done = true);
    Navigator.pop(context, true);
    snackOn(messenger, 'Shop details saved');
  }

  Future<void> _pickImage(String kind) async {
    if (_loadingImage != null) return;
    final files = context.read<FileStore>();
    setState(() => _loadingImage = kind);
    try {
      final picked = await FilePicker.pickFile(type: FileType.image);
      if (picked == null || !mounted) return;
      final prepared = await prepareImage(await picked.readAsBytes());
      if (!mounted) return;
      if (prepared == null) {
        showSnack(context, 'Please choose a PNG or JPG image');
        return;
      }
      final path = await files.saveImage(kind, prepared.bytes, prepared.extension);
      if (!mounted) return;
      setState(() {
        if (kind == 'header') {
          _headerImage = path;
        } else {
          _stampImage = path;
        }
      });
    } on Object {
      if (mounted) showSnack(context, "Couldn't use that image. Please try another one.");
    } finally {
      if (mounted) setState(() => _loadingImage = null);
    }
  }

  Future<void> _confirmLeave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      message: 'Your changes to the shop details will be lost.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (!discard || !mounted) return;
    setState(() => _done = true);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = int.tryParse(_nextNo.text.trim());
    final prefix = _prefix.text.trim();
    final state = gstinStateName(_gstin.text);
    return PopScope(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Shop details')),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    'Printed on every bill. Bills already made keep the details they were made with.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const FormSection('Shop'),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [LengthLimitingTextInputFormatter(60)],
                    decoration: InputDecoration(labelText: 'Shop name *', errorText: _errors['name']),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _phones,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [LengthLimitingTextInputFormatter(60)],
                    decoration: const InputDecoration(
                      labelText: 'Phone numbers',
                      hintText: 'e.g. 98220 12345, 020 2712 3456',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _address,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 2,
                    maxLines: 4,
                    inputFormatters: [LengthLimitingTextInputFormatter(200)],
                    decoration: const InputDecoration(labelText: 'Address', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    inputFormatters: [LengthLimitingTextInputFormatter(80)],
                    decoration: InputDecoration(labelText: 'Email', errorText: _errors['email']),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _website,
                    keyboardType: TextInputType.url,
                    inputFormatters: [LengthLimitingTextInputFormatter(80)],
                    decoration: const InputDecoration(labelText: 'Website'),
                  ),
                  const FormSection('GST'),
                  TextField(
                    controller: _gstin,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      UpperCaseFormatter(),
                      LengthLimitingTextInputFormatter(15),
                    ],
                    decoration: InputDecoration(
                      labelText: 'GSTIN',
                      hintText: '27ABCDE1234F1Z0',
                      helperText: state == null
                          ? 'Decides CGST + SGST or IGST on each bill'
                          : '$state: CGST + SGST for customers in $state, IGST for other states',
                      helperMaxLines: 2,
                      errorText: _errors['gstin'],
                      errorMaxLines: 2,
                    ),
                  ),
                  const FormSection('Bank details', subtitle: 'Printed so customers can pay you'),
                  TextField(
                    controller: _bankName,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Bank name'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _accountNo,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      LengthLimitingTextInputFormatter(20),
                    ],
                    decoration: const InputDecoration(labelText: 'Account number'),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ifsc,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                            UpperCaseFormatter(),
                            LengthLimitingTextInputFormatter(11),
                          ],
                          decoration: InputDecoration(
                            labelText: 'IFSC',
                            errorText: _errors['ifsc'],
                            errorMaxLines: 3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _branch,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(labelText: 'Branch'),
                        ),
                      ),
                    ],
                  ),
                  const FormSection('Invoice numbers'),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _prefix,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                            UpperCaseFormatter(),
                            LengthLimitingTextInputFormatter(6),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Prefix',
                            errorText: _errors['prefix'],
                            errorMaxLines: 2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _nextNo,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Next number',
                            errorText: _errors['next'],
                            helperText: next != null && next > 0 && _prefixPattern.hasMatch(prefix)
                                ? 'Next bill: ${formatInvoiceNo(prefix, next)}'
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const FormSection(
                    'Letterhead and stamp (optional)',
                    subtitle: 'PNG or JPG. Big photos are made smaller automatically.',
                  ),
                  _ImageField(
                    title: 'Letterhead banner',
                    hint: 'Printed across the top of the bill instead of the shop name and address. '
                        'A wide image works best.',
                    path: _headerImage,
                    loading: _loadingImage == 'header',
                    onPick: () => _pickImage('header'),
                    onRemove: () => setState(() => _headerImage = null),
                  ),
                  const SizedBox(height: 12),
                  _ImageField(
                    title: 'Stamp or signature',
                    hint: 'Printed above "Authorised Signatory". A PNG with a see-through background looks best.',
                    path: _stampImage,
                    loading: _loadingImage == 'stamp',
                    onPick: () => _pickImage('stamp'),
                    onRemove: () => setState(() => _stampImage = null),
                  ),
                  const FormSection('Footer', subtitle: 'A line at the bottom of the bill, e.g. your services'),
                  TextField(
                    controller: _footer,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 2,
                    maxLines: 4,
                    inputFormatters: [LengthLimitingTextInputFormatter(200)],
                    decoration: const InputDecoration(
                      hintText: 'e.g. Borewell drilling · Pump installation · Repairs',
                    ),
                  ),
                ],
              ),
            ),
            BottomActionBar(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageField extends StatelessWidget {
  const _ImageField({
    required this.title,
    required this.hint,
    required this.path,
    required this.loading,
    required this.onPick,
    required this.onRemove,
  });

  final String title;
  final String hint;
  final String? path;
  final bool loading;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final file = context.read<FileStore>().file(path);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              hint,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Container(
              height: 84,
              width: double.infinity,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              alignment: Alignment.center,
              child: loading
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : file == null
                      ? Text('No image', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline))
                      : Padding(
                          padding: const EdgeInsets.all(6),
                          child: Image.file(file, fit: BoxFit.contain),
                        ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (file != null)
                  TextButton(onPressed: loading ? null : onRemove, child: const Text('Remove')),
                TextButton.icon(
                  onPressed: loading ? null : onPick,
                  icon: const Icon(Icons.image_outlined),
                  label: Text(file == null ? 'Choose image' : 'Change'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
