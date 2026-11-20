import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Web storage uses sqlite3 WASM with an IndexedDB-backed file system.
/// Run `dart run sqflite_common_ffi_web:setup` once to install the assets.
Future<DatabaseFactory> createDatabaseFactory() async => databaseFactoryFfiWeb;

Future<String> resolveDatabasePath() async => 'donify.db';
