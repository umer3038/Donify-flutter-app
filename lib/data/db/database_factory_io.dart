import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Android, iOS and macOS use the native sqflite implementation.
/// Windows and Linux use the bundled FFI build.
Future<DatabaseFactory> createDatabaseFactory() async {
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }
  return sqflite.databaseFactory;
}

Future<String> resolveDatabasePath() async {
  final directory = await getApplicationSupportDirectory();
  return p.join(directory.path, 'donify.db');
}
