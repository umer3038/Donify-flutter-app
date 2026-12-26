import 'dart:io';

import 'package:donify/data/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('schema v1 databases migrate to v4 without losing accounts', () async {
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
      singleInstance: false,
    );

    try {
      final version = await upgraded.db.getVersion();
      expect(version, AppDatabase.schemaVersion);

      final columns = await upgraded.db.rawQuery('PRAGMA table_info(users)');
      final names = columns.map((row) => row['name']).toSet();
      expect(
        names,
        containsAll(<String>[
          'password_iterations',
          'failed_attempts',
          'locked_until',
          'recovery_question',
          'recovery_answer_hash',
          'recovery_answer_salt',
          'firebase_uid',
        ]),
      );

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

  test('schema v3 demo workspace is purged on upgrade to v4', () async {
    final directory = await Directory.systemTemp.createTemp(
      'donify_demo_purge',
    );
    final path = '${directory.path}${Platform.pathSeparator}donify.sqlite';

    // Minimal v3 schema: only the tables and columns the purge touches.
    final legacy = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await db.execute('CREATE TABLE users (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE ngos (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE ngo_requests (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE donations (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE schedules (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE auto_rules (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE matches (id TEXT PRIMARY KEY)');
          await db.execute(
            'CREATE TABLE notifications (id TEXT PRIMARY KEY, user_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE audit_logs (id TEXT PRIMARY KEY, actor_id TEXT, '
            'entity_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE ngo_category_cooldowns (ngo_id TEXT, category TEXT)',
          );
          await db.execute(
            'CREATE TABLE sync_outbox (id TEXT PRIMARY KEY, entity_id TEXT, '
            'payload TEXT)',
          );
          await db.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY)');
          await db.execute(
            'CREATE TABLE sync_tombstones (entity_type TEXT, entity_id TEXT, '
            'deleted_at TEXT, PRIMARY KEY (entity_type, entity_id))',
          );
        },
      ),
    );

    await legacy.insert('users', {'id': 'user-sarah'});
    await legacy.insert('users', {'id': 'real-user'});
    await legacy.insert('ngos', {'id': 'ngo-hope'});
    await legacy.insert('ngos', {'id': 'ngo-real'});
    await legacy.insert('ngo_requests', {'id': 'req-food'});
    await legacy.insert('ngo_requests', {'id': 'req-real'});
    await legacy.insert('donations', {'id': 'don-food-active'});
    await legacy.insert('schedules', {'id': 'sch-weekly'});
    await legacy.insert('auto_rules', {'id': 'rule-food'});
    await legacy.insert('matches', {'id': 'match-seed-food'});
    await legacy.insert('notifications', {
      'id': 'notif-welcome-sarah',
      'user_id': 'user-sarah',
    });
    await legacy.insert('audit_logs', {
      'id': 'audit-demo',
      'actor_id': 'user-sarah',
      'entity_id': 'don-food-active',
    });
    await legacy.insert('audit_logs', {
      'id': 'audit-real',
      'actor_id': 'real-user',
      'entity_id': 'req-real',
    });
    await legacy.insert('ngo_category_cooldowns', {
      'ngo_id': 'ngo-hope',
      'category': 'food',
    });
    await legacy.insert('sync_outbox', {
      'id': 'out-demo',
      'entity_id': 'user-sarah',
      'payload': '{"id":"user-sarah"}',
    });
    await legacy.insert('sync_outbox', {
      'id': 'out-real',
      'entity_id': 'real-user',
      'payload': '{"id":"real-user"}',
    });
    await legacy.insert('app_meta', {'key': 'seeded'});
    await legacy.close();

    final upgraded = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      singleInstance: false,
    );

    try {
      final users = await upgraded.db.query('users');
      expect(users.map((row) => row['id']), <Object?>['real-user']);
      expect(
        (await upgraded.db.query('ngos')).map((row) => row['id']),
        <Object?>['ngo-real'],
      );
      expect(
        (await upgraded.db.query('ngo_requests')).map((row) => row['id']),
        <Object?>['req-real'],
      );
      expect(await upgraded.db.query('donations'), isEmpty);
      expect(await upgraded.db.query('schedules'), isEmpty);
      expect(await upgraded.db.query('auto_rules'), isEmpty);
      expect(await upgraded.db.query('matches'), isEmpty);
      expect(await upgraded.db.query('notifications'), isEmpty);
      expect(await upgraded.db.query('ngo_category_cooldowns'), isEmpty);
      expect(await upgraded.db.query('app_meta'), isEmpty);

      final outbox = await upgraded.db.query('sync_outbox');
      expect(outbox.map((row) => row['id']), <Object?>['out-real']);
      final audit = await upgraded.db.query('audit_logs');
      expect(audit.map((row) => row['id']), <Object?>['audit-real']);

      final tombstones = await upgraded.db.query('sync_tombstones');
      expect(
        tombstones.map((row) => row['entity_id']),
        containsAll(<String>['user-sarah', 'ngo-hope', 'req-food']),
      );
    } finally {
      await upgraded.close();
      await directory.delete(recursive: true);
    }
  });

  test('schema v9 databases gain the routing directory without losing notifications', () async {
    final directory = await Directory.systemTemp.createTemp(
      'donify_migration_v9',
    );
    final path = '${directory.path}${Platform.pathSeparator}donify.sqlite';
    final now = DateTime.now().toUtc().toIso8601String();

    final legacy = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 9,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await db.execute('''
              CREATE TABLE users (
                id TEXT PRIMARY KEY,
                role TEXT NOT NULL,
                ngo_id TEXT,
                status TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
          await db.execute('''
              CREATE TABLE notifications (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                title TEXT NOT NULL,
                body TEXT NOT NULL DEFAULT '',
                kind TEXT NOT NULL DEFAULT 'system',
                entity_type TEXT,
                entity_id TEXT,
                dedupe_key TEXT,
                read_at TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT,
                FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
              )
            ''');
          await db.execute(
            'CREATE INDEX idx_notifications_user '
            'ON notifications (user_id, created_at)',
          );
          await db.execute('''
              CREATE TABLE sync_outbox (
                id TEXT PRIMARY KEY,
                entity_type TEXT NOT NULL,
                entity_id TEXT NOT NULL,
                operation TEXT NOT NULL,
                payload TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                created_at TEXT NOT NULL,
                synced_at TEXT
              )
            ''');
        },
      ),
    );
    await legacy.insert('users', {
      'id': 'legacy-partner',
      'role': 'ngoAdmin',
      'ngo_id': 'ngo-hope',
      'status': 'active',
      'updated_at': now,
    });
    await legacy.insert('notifications', {
      'id': 'notif-legacy',
      'user_id': 'legacy-partner',
      'title': 'Welcome',
      'body': 'Old note',
      'kind': 'account',
      'created_at': now,
      'updated_at': now,
    });
    await legacy.close();

    final upgraded = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      singleInstance: false,
    );

    try {
      expect(await upgraded.db.getVersion(), AppDatabase.schemaVersion);

      final notes = await upgraded.db.query('notifications');
      expect(notes, hasLength(1));
      expect(notes.single['title'], 'Welcome');
      expect(notes.single['body'], 'Old note');

      final keys = await upgraded.db.rawQuery(
        'PRAGMA foreign_key_list(notifications)',
      );
      expect(keys, isEmpty);
      // A note for an account whose profile is not on this device is allowed
      // once the foreign key is gone.
      await upgraded.db.insert('notifications', {
        'id': 'notif-other',
        'user_id': 'someone-else',
        'title': 'Nearby donation',
        'created_at': now,
      });
      expect((await upgraded.db.query('notifications')).length, 2);

      final routing = await upgraded.db.query('user_directory');
      expect(routing, hasLength(1));
      expect(routing.single['id'], 'legacy-partner');
      expect(routing.single['role'], 'ngoAdmin');
      expect(routing.single['ngo_id'], 'ngo-hope');
      expect(routing.single['status'], 'active');

      final queued = await upgraded.db.query(
        'sync_outbox',
        where: "entity_type = 'user_directory'",
      );
      expect(queued, hasLength(1));
      expect(queued.single['entity_id'], 'legacy-partner');

      final indexes = await upgraded.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      expect(
        indexes.map((row) => row['name']),
        containsAll(<String>[
          'idx_notifications_user',
          'idx_notifications_unread',
          'idx_notifications_dedupe',
        ]),
      );
    } finally {
      await upgraded.close();
      await directory.delete(recursive: true);
    }
  });
}
