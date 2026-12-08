import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

enum ImageFormat { png, jpeg }

/// Recognises PNG and JPEG files by their first bytes, which is what the PDF
/// can embed. Returns null for anything else (HEIC, WebP, PDF...).
ImageFormat? sniffImage(Uint8List bytes) {
  if (bytes.length > 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return ImageFormat.png;
  }
  if (bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return ImageFormat.jpeg;
  }
  return null;
}

class PreparedImage {
  const PreparedImage(this.bytes, this.extension);
  final Uint8List bytes;
  final String extension;
}

/// Files up to this size are kept exactly as picked.
const keepImagesUnder = 700 * 1024;

/// Longest side of a shrunk image, in pixels: sharp enough for an A4 banner.
const maxImageSide = 1800;

/// Checks a picked letterhead or stamp image. Big phone photos are scaled
/// down so every shared bill stays small; transparent PNGs stay PNG so a
/// stamp keeps its see-through background. Returns null when the file is not
/// a PNG or JPEG image.
Future<PreparedImage?> prepareImage(Uint8List bytes) async {
  final format = sniffImage(bytes);
  if (format == null) return null;
  if (bytes.length <= keepImagesUnder) {
    return PreparedImage(bytes, format == ImageFormat.png ? 'png' : 'jpg');
  }
  return compute(_shrink, bytes);
}

PreparedImage? _shrink(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > maxImageSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxImageSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: maxImageSide, interpolation: img.Interpolation.average);
  }
  if (image.hasAlpha) {
    return PreparedImage(img.encodePng(image, level: 6), 'png');
  }
  return PreparedImage(img.encodeJpg(image, quality: 85), 'jpg');
}
