import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'app_state.dart';
import 'data/db.dart';
import 'services/file_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final db = await AppDatabase.open();
  final files = await FileStore.open();
  final state = await AppState.load(db, files);
  runApp(BillingApp(state: state));
}
