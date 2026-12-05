import 'package:donify/data/db/app_database.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'seed_fixture.dart';

/// Opens an in-memory database with the deterministic demo fixture used by
/// tests. This file lives under `test/`, so release builds never include the
/// fixture or its credentials.
Future<AppDatabase> openSeededDatabase({DatabaseFactory? factory}) async {
  final database = await AppDatabase.openInMemory(factory: factory);
  final seeded = await seedDemoData(database.db, database.newId);
  if (seeded) {
    await database.enqueueAllRowsForSync();
  }
  return database;
}
