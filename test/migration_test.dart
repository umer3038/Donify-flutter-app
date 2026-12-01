import 'dart:io';

import 'package:donify/data/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('schema v1 databases migrate to v3 without losing accounts', () async {
    final directory = await Directory.systemTemp.createTemp('donify_migration');
    final path = '${directory.path}${Platform.pathSeparator}donify.sqlite';

    final legacy = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE users (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              email TEXT NOT NULL,
              password_hash TEXT NOT NULL,
              password_salt TEXT NOT NULL,
              role TEXT NOT NULL,
              ngo_id TEXT,
              phone TEXT,
              address TEXT,
              lat REAL,
              lng REAL,
              status TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    await legacy.insert('users', {
      'id': 'legacy-user',
      'name': 'Legacy Donor',
      'email': 'legacy@donify.org',
      'password_hash': 'old-hash',
      'password_salt': 'old-salt',
      'role': 'donor',
      'ngo_id': null,
      'phone': null,
      'address': null,
      'lat': null,
      'lng': null,
      'status': 'active',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    await legacy.close();

    final upgraded = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      seed: false,
      singleInstance: false,
    );

    try {
      final version = await upgraded.db.getVersion();
      expect(version, AppDatabase.schemaVersion);

      final columns = await upgraded.db.rawQuery('PRAGMA table_info(users)');
      final names = columns.map((row) => row['name']).toSet();
      expect(names, containsAll(<String>[
        'password_iterations',
        'failed_attempts',
        'locked_until',
        'recovery_question',
        'recovery_answer_hash',
        'recovery_answer_salt',
        'firebase_uid',
      ]));

      final userRows = await upgraded.db.query(
        'users',
        where: 'id = ?',
        whereArgs: ['legacy-user'],
      );
      expect(userRows, hasLength(1));
      expect(userRows.single['email'], 'legacy@donify.org');
      expect((userRows.single['password_iterations'] as num).toInt(), 12000);
      expect((userRows.single['failed_attempts'] as num).toInt(), 0);

      final tables = await upgraded.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      expect(
        tables.map((row) => row['name']),
        containsAll(<String>[
          'notifications',
          'ngo_category_cooldowns',
          'sync_tombstones',
        ]),
      );

      final notificationColumns = await upgraded.db.rawQuery(
        'PRAGMA table_info(notifications)',
      );
      expect(
        notificationColumns.map((row) => row['name']),
        contains('updated_at'),
      );

      final indexes = await upgraded.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      expect(
        indexes.map((row) => row['name']),
        containsAll(<String>[
          'idx_notifications_user',
          'idx_notifications_unread',
          'idx_users_firebase_uid',
          'idx_cooldowns_expiry',
          'idx_tombstones_deleted',
        ]),
      );
    } finally {
      await upgraded.close();
      await directory.delete(recursive: true);
    }
  });
}
