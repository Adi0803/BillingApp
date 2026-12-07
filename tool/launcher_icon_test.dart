// Draws the launcher icon into android/app/src/main/res. Run it again after
// changing the design:
//   flutter test tool/launcher_icon_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/harness.dart' show loadRealFonts;

/// The app's seed colour (see appTheme), also in res/values/colors.xml.
const _indigo = Color(0xFF283593);
const _densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
const _res = 'android/app/src/main/res';

Future<void> _draw(WidgetTester tester, Widget icon, double size, double ratio, String path) async {
  final key = GlobalKey();
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RepaintBoundary(key: key, child: SizedBox.square(dimension: size, child: icon)),
    ),
  ));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('launcher icon', (tester) async {
    expect(await loadRealFonts(), isTrue, reason: 'the icon glyph comes from the Material font');
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final MapEntry(key: name, value: ratio) in _densities.entries) {
      // Android 8+: a 108 dp layer whose middle 66 dp is always visible.
      await _draw(
        tester,
        const Center(child: Icon(Icons.receipt_long, size: 52, color: Colors.white)),
        108,
        ratio,
        '$_res/mipmap-$name/ic_launcher_foreground.png',
      );
      // Older Android: the whole 48 dp icon.
      await _draw(
        tester,
        Padding(
          padding: const EdgeInsets.all(2),
          child: DecoratedBox(
            decoration: BoxDecoration(color: _indigo, borderRadius: BorderRadius.circular(11)),
            child: const Center(child: Icon(Icons.receipt_long, size: 28, color: Colors.white)),
          ),
        ),
        48,
        ratio,
        '$_res/mipmap-$name/ic_launcher.png',
      );
    }
  });
}
