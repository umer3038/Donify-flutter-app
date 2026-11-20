import 'package:sqflite_common/sqlite_api.dart';

Future<DatabaseFactory> createDatabaseFactory() async {
  throw UnsupportedError('No local database factory for this platform.');
}

Future<String> resolveDatabasePath() async {
  throw UnsupportedError('No local database path for this platform.');
}
