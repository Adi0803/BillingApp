import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stored image paths look like `images/header_1765100000000.png`.
final _imagePath = RegExp(r'^images/[A-Za-z0-9_.-]{1,80}$');

/// True for a relative image path this app could have written. Anything else
/// (for example `../x` inside a backup file) is refused.
bool isStoredImagePath(String path) => _imagePath.hasMatch(path) && !path.contains('..');

/// The app's own files: the letterhead and stamp images. They live in the
/// app's private folder and are referred to by a path relative to it, so a
/// backup made on one phone works on another.
class FileStore {
  FileStore(this.root);

  /// Absolute path of the app's private documents folder.
  final String root;

  static Future<FileStore> open() async =>
      FileStore((await getApplicationDocumentsDirectory()).path);

  String absolute(String relativePath) => p.join(root, relativePath);

  /// The stored file, or null when there is none or it has gone missing.
  File? file(String? relativePath) {
    if (relativePath == null || !isStoredImagePath(relativePath)) return null;
    final file = File(absolute(relativePath));
    return file.existsSync() ? file : null;
  }

  Future<Uint8List?> read(String? relativePath) async {
    final found = file(relativePath);
    return found?.readAsBytes();
  }

  /// Saves [bytes] as a new image and returns its relative path. Older images
  /// are kept, because bills made earlier still point at them.
  Future<String> saveImage(String kind, Uint8List bytes, String extension) async {
    final relative = 'images/${kind}_${DateTime.now().microsecondsSinceEpoch}.$extension';
    final target = File(absolute(relative));
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes, flush: true);
    return relative;
  }

  /// Relative paths of every stored image (for backups).
  List<String> listImages() {
    final dir = Directory(absolute('images'));
    if (!dir.existsSync()) return const [];
    return [
      for (final entity in dir.listSync())
        if (entity is File) 'images/${p.basename(entity.path)}',
    ].where(isStoredImagePath).toList()
      ..sort();
  }

  /// Writes an image from a backup unless one with that name is already
  /// there. Returns true when the file was written.
  Future<bool> restoreImage(String relativePath, Uint8List bytes) async {
    if (!isStoredImagePath(relativePath)) return false;
    final target = File(absolute(relativePath));
    if (target.existsSync()) return false;
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes, flush: true);
    return true;
  }
}
