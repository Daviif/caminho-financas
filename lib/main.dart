import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/providers.dart';
import 'data/db.dart';
import 'data/repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  final db = AppDatabase(driftDatabase(name: 'caminho'));
  await LedgerRepository(db).seedIfEmpty();
  runApp(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const CaminhoApp(),
  ));
}
