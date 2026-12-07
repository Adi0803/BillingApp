import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../data/backup.dart';
import 'invoice_files.dart' show writeShareFile;

/// Moves backup files in and out of the app through Android's own screens.
class BackupFiles {
  const BackupFiles();

  static const _mimeType = 'application/zip';

  /// Android's "Save as" screen: phone storage, a pendrive, Google Drive...
  /// True when the file was saved.
  Future<bool> save(String name, Uint8List bytes) async {
    final uri = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: _mimeType);
    return uri != null;
  }

  /// The share sheet (WhatsApp, Gmail, Drive...). True when an app was picked.
  Future<bool> share(String name, Uint8List bytes) async {
    final file = await writeShareFile(name, bytes);
    final result = await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: _mimeType)],
      subject: name,
      text: 'BillingApp backup. To restore it: Backup & restore, Import a backup.',
    ));
    return result.status == ShareResultStatus.success;
  }

  /// Lets the owner choose a backup file. Null when they cancel.
  Future<Uint8List?> pick() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return null;
    if ((file.lengthSync() ?? 0) > maxBackupBytes) throw BackupFormatException.tooBig;
    return file.readAsBytes();
  }
}
