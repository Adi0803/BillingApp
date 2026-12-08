import 'dart:io';
import 'dart:ui' as ui;

import 'package:billing_app/app.dart';
import 'package:billing_app/app_state.dart';
import 'package:billing_app/data/backup.dart';
import 'package:billing_app/data/db.dart';
import 'package:billing_app/services/backup_files.dart';
import 'package:billing_app/services/file_store.dart';
import 'package:billing_app/services/invoice_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart' show PdfRaster;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final screenKey = GlobalKey();

/// Tests have no PDF renderer, so the preview gets no page images.
class FakeInvoiceFiles extends InvoiceFiles {
  FakeInvoiceFiles(super.files);

  @override
  Stream<PdfRaster> rasterize(Uint8List pdf, {required double dpi}) => const Stream.empty();
}

/// Remembers what the app saved or shared, and hands back [toPick] when the
/// app asks for a file.
class FakeBackupFiles extends BackupFiles {
  FakeBackupFiles();

  String? savedName;
  Uint8List? saved;
  Uint8List? toPick;

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    savedName = name;
    saved = bytes;
    return true;
  }

  @override
  Future<bool> share(String name, Uint8List bytes) => save(name, bytes);

  @override
  Future<Uint8List?> pick() async => toPick;
}

/// Widget tests can't wait for other threads, so heavy work runs in place.
void runBackgroundWorkInPlace() {
  runInBackground = <M, R>(ComputeCallback<M, R> callback, M message) async => callback(message);
  addTearDown(() => runInBackground = compute);
}

/// A fresh app on an in-memory database, with the sample shop and products
/// unless [sample] is false.
Future<AppState> openTestState({bool sample = true, BackupFiles backupFiles = const BackupFiles()}) async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
  addTearDown(db.close);
  final dir = Directory.systemTemp.createTempSync('billing_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final state = await AppState.load(
    db,
    FileStore(dir.path),
    invoiceFiles: FakeInvoiceFiles.new,
    backupFiles: backupFiles,
  );
  if (sample) await state.loadSampleData();
  return state;
}

/// Phone-sized screen: 360 x 640, the smallest common Android size.
void usePhoneScreen(WidgetTester tester) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 640 * 3);
  addTearDown(tester.view.reset);
}

Future<void> pumpApp(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(RepaintBoundary(key: screenKey, child: BillingApp(state: state)));
  await tester.pumpAndSettle();
}

/// Lets pending timers (auto-save, snack bars) finish so the test can end.
Future<void> settleTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
}

String? _flutterRoot() {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null) return fromEnv;
  const fallback = '/opt/sdk/flutter';
  return Directory(fallback).existsSync() ? fallback : null;
}

/// Loads Roboto and the Material icons so screenshots show real text instead
/// of the test font's boxes. Returns false when the fonts aren't available.
Future<bool> loadRealFonts() async {
  final root = _flutterRoot();
  if (root == null) return false;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  if (!File('$dir/Roboto-Regular.ttf').existsSync()) return false;
  Future<ByteData> read(String path) async => ByteData.sublistView(File(path).readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(read('$dir/Roboto-$weight.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(read('$dir/MaterialIcons-Regular.otf'))).load();
  return true;
}

/// With SCREENSHOTS=1, saves what the screen shows to build/screens/[name].png.
Future<void> shot(WidgetTester tester, String name) async {
  if (Platform.environment['SCREENSHOTS'] == '1') await screenshot(tester, name);
}

/// Tests draw shadows as solid black lines; screenshots should show real
/// ones. Switch it back off before the test ends.
void realShadows(bool on) => debugDisableShadows = !on;

/// Saves what the screen shows to build/screens/[name].png.
Future<void> screenshot(WidgetTester tester, String name, {double pixelRatio = 1}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(screenKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('build/screens/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(Uint8List.sublistView(data!));
  });
}

/// Pretends the on-screen keyboard is open (280 dp tall).
void showKeyboard(WidgetTester tester, {bool open = true}) {
  tester.view.viewInsets = open ? const FakeViewPadding(bottom: 280 * 3) : FakeViewPadding.zero;
}
