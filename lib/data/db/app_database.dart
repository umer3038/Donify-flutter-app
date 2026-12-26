import 'dart:async';
import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../domain/models/cooldown.dart';
import '../../domain/models/user.dart';
import 'database_factory.dart';

/// Offline-first SQLite database.
///
/// Repositories own their SQL; this class owns the connection, migrations,
/// change notifications, and the cross-cutting audit/outbox tables.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;
  final _listeners = <void Function()>{};
  final _streams = <StreamController<dynamic>>{};
  final _changeSignal = StreamController<void>.broadcast();
  final _uuid = const Uuid();

  static const int schemaVersion = 10;

  /// How long an NGO must wait before publishing another request in the same
  /// category after one of its requests is accepted, fulfilled or closed.
  static const Duration categoryCooldownDuration = Duration(hours: 1);

  /// Radius used when a new donation is announced to nearby NGOs.
  static const double nearbyNotificationRadiusKm = 10;

  /// Points awarded once when a donation is completed.
  static const int pointsPerCompletedDonation = 10;

  /// Points needed to advance one donor level.
  static const int pointsPerLevel = 100;

  /// Opens the production database.
  ///
  /// A real install starts with no accounts or content. Tests use the helper in
  /// `test/support/seeded_database.dart`, which is not compiled into the app.
  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
    bool singleInstance = true,
  }) async {
    final resolvedFactory = factory ?? await createDatabaseFactory();
    final resolvedPath = path ?? await resolveDatabasePath();
    final database = await resolvedFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // Test databases are all `:memory:`; sharing one connection would
        // leak state (sessions, fixture rows) between tests.
        singleInstance: singleInstance,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          for (final statement in _schema) {
            await db.execute(statement);
          }
        },
        onUpgrade: (db, oldVersion, newVersion) =>
            _migrate(db, oldVersion, newVersion),
      ),
    );
    return AppDatabase._(database);
  }

  static Future<bool> _tableExists(Database db, String table) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return rows.isNotEmpty;
  }

  /// Adds a column only when both the table and the column are missing.
  ///
  /// `ALTER TABLE ... ADD COLUMN` is not idempotent in SQLite, and very old or
  /// partially restored databases may not contain every table, so every step is
  /// guarded instead of relying solely on the version number.
  static Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    if (!await _tableExists(db, table)) return;
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.any((row) => row['name'] == column)) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  static Future<bool> _tableHasColumns(
    Database db,
    String table,
    List<String> required,
  ) async {
    if (!await _tableExists(db, table)) return false;
    final columns = (await db.rawQuery('PRAGMA table_info($table)'))
        .map((row) => row['name'])
        .toSet();
    return required.every(columns.contains);
  }

  static Future<bool> _columnExists(
    Database db,
    String table,
    String column,
  ) async {
    if (!await _tableExists(db, table)) return false;
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    return columns.any((row) => row['name'] == column);
  }

  /// Creates an index only when every referenced column exists, so upgrades
  /// from very old or minimal schemas cannot abort halfway.
  static Future<void> _createIndexIfPossible(
    Database db,
    String indexName,
    String table,
    List<String> columns, {
    bool unique = false,
    String? where,
  }) async {
    for (final column in columns) {
      if (!await _columnExists(db, table, column)) return;
    }
    final uniqueKeyword = unique ? 'UNIQUE ' : '';
    final whereClause = where == null ? '' : ' WHERE $where';
    await db.execute(
      'CREATE ${uniqueKeyword}INDEX IF NOT EXISTS $indexName '
      'ON $table (${columns.join(', ')})$whereClause',
    );
  }

  /// Applies incremental schema changes for existing installs.
  ///
  /// Steps are versioned and must never be reordered once released.
  static Future<void> _migrate(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _addColumnIfMissing(
        db,
        'users',
        'password_iterations',
        'INTEGER NOT NULL DEFAULT 12000',
      );
      await _addColumnIfMissing(
        db,
        'users',
        'failed_attempts',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(db, 'users', 'locked_until', 'TEXT');
      await _addColumnIfMissing(db, 'users', 'recovery_question', 'TEXT');
      await _addColumnIfMissing(db, 'users', 'recovery_answer_hash', 'TEXT');
      await _addColumnIfMissing(db, 'users', 'recovery_answer_salt', 'TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS notifications (
          id TEXT PRIMARY KEY,
          user_id TEXT NOT NULL,
          title TEXT NOT NULL,
          body TEXT NOT NULL DEFAULT '',
          kind TEXT NOT NULL DEFAULT 'system',
          entity_type TEXT,
          entity_id TEXT,
          read_at TEXT,
          created_at TEXT NOT NULL,
          FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_notifications_user '
        'ON notifications (user_id, created_at)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_notifications_unread '
        'ON notifications (user_id, read_at)',
      );
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(db, 'users', 'firebase_uid', 'TEXT');
      await _addColumnIfMissing(db, 'matches', 'updated_at', 'TEXT');
      await _addColumnIfMissing(db, 'notifications', 'updated_at', 'TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ngo_category_cooldowns (
          ngo_id TEXT NOT NULL,
          category TEXT NOT NULL,
          request_id TEXT,
          reason TEXT NOT NULL DEFAULT '',
          started_at TEXT NOT NULL,
          expires_at TEXT NOT NULL,
          PRIMARY KEY (ngo_id, category)
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_tombstones (
          entity_type TEXT NOT NULL,
          entity_id TEXT NOT NULL,
          deleted_at TEXT NOT NULL,
          PRIMARY KEY (entity_type, entity_id)
        )
      ''');
      await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_users_firebase_uid '
        'ON users (firebase_uid) WHERE firebase_uid IS NOT NULL',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_cooldowns_expiry '
        'ON ngo_category_cooldowns (expires_at)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_tombstones_deleted '
        'ON sync_tombstones (deleted_at)',
      );
    }
    if (oldVersion < 4) {
      await _removeDemoData(db);
    }
    if (oldVersion < 5) {
      // Partial fulfilment: how much of a donation has been reserved, plus the
      // per-match allocation ledger.
      await _addColumnIfMissing(
        db,
        'donations',
        'quantity_fulfilled',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(db, 'donations', 'cancel_reason', 'TEXT');
      await _addColumnIfMissing(db, 'donations', 'cancelled_at', 'TEXT');
      await _addColumnIfMissing(db, 'donations', 'cancelled_by', 'TEXT');
      await _addColumnIfMissing(
        db,
        'donations',
        'points_awarded',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'matches',
        'quantity',
        'INTEGER NOT NULL DEFAULT 0',
      );

      // Donor engagement and editable profiles.
      await _addColumnIfMissing(
        db,
        'users',
        'points',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'users',
        'level',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(db, 'users', 'photo_url', 'TEXT');

      // NGO partner profile fields.
      await _addColumnIfMissing(db, 'ngos', 'phone', 'TEXT');
      await _addColumnIfMissing(db, 'ngos', 'registration_number', 'TEXT');
      await _addColumnIfMissing(db, 'ngos', 'photo_url', 'TEXT');
      await _addColumnIfMissing(db, 'ngos', 'lat', 'REAL');
      await _addColumnIfMissing(db, 'ngos', 'lng', 'REAL');
      await _addColumnIfMissing(db, 'donations', 'lat', 'REAL');
      await _addColumnIfMissing(db, 'donations', 'lng', 'REAL');

      // Requests now carry their own collection location.
      await _addColumnIfMissing(
        db,
        'ngo_requests',
        'pickup_address',
        "TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(db, 'ngo_requests', 'lat', 'REAL');
      await _addColumnIfMissing(db, 'ngo_requests', 'lng', 'REAL');

      // Nearby-donation notifications are de-duplicated per user.
      await _addColumnIfMissing(db, 'notifications', 'dedupe_key', 'TEXT');
      await _createIndexIfPossible(
        db,
        'idx_notifications_dedupe',
        'notifications',
        ['user_id', 'dedupe_key'],
        unique: true,
        where: 'dedupe_key IS NOT NULL',
      );
      await _createIndexIfPossible(db, 'idx_ngos_location', 'ngos', [
        'lat',
        'lng',
      ]);
      await _createIndexIfPossible(db, 'idx_donations_location', 'donations', [
        'lat',
        'lng',
      ]);
      await _createIndexIfPossible(
        db,
        'idx_ngo_requests_location',
        'ngo_requests',
        ['lat', 'lng'],
      );

      // Existing completed donations already contributed to the old
      // "3 donations per level" display. Backfill a sensible starting balance
      // so long-time donors do not lose their standing.
      if (await _columnExists(db, 'donations', 'donor_id') &&
          await _columnExists(db, 'donations', 'status') &&
          await _columnExists(db, 'users', 'points')) {
        final completed = await db.rawQuery(
          'SELECT donor_id, COUNT(*) AS count FROM donations '
          "WHERE status = 'completed' GROUP BY donor_id",
        );
        for (final row in completed) {
          final donorId = row['donor_id'] as String?;
          final count = (row['count'] as num?)?.toInt() ?? 0;
          if (donorId == null || count == 0) continue;
          final points = count * pointsPerCompletedDonation;
          await db.update(
            'users',
            {'points': points, 'level': points ~/ pointsPerLevel + 1},
            where: 'id = ?',
            whereArgs: [donorId],
          );
        }
        await db.execute(
          'UPDATE donations SET points_awarded = 1 '
          "WHERE status = 'completed'",
        );
      }
    }
    if (oldVersion < 6) {
      // Proof of delivery: the NGO records a photo and/or a short note when
      // the items arrive, and the donor sees the same record.
      await _addColumnIfMissing(db, 'donations', 'proof_photo', 'TEXT');
      await _addColumnIfMissing(db, 'donations', 'proof_note', 'TEXT');
      await _addColumnIfMissing(db, 'donations', 'proof_at', 'TEXT');
    }
    if (oldVersion < 7) {
      // Two-sided handoff: the donor photographs the pickup, then the NGO
      // photographs what it received. Both photos are needed to complete.
      await _addColumnIfMissing(db, 'donations', 'pickup_photo', 'TEXT');
      await _addColumnIfMissing(db, 'donations', 'pickup_at', 'TEXT');
    }
    if (oldVersion < 8) {
      // Auto rules can now notify the donor instead of creating anything.
      await _addColumnIfMissing(
        db,
        'auto_rules',
        'notify_only',
        'INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 9) {
      // Explainable matching: the per-factor breakdown of every stored score,
      // plus one shared row of tunable weights.
      await _addColumnIfMissing(db, 'matches', 'factors', 'TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS matching_config (
          id TEXT PRIMARY KEY,
          distance REAL NOT NULL DEFAULT 0.30,
          category REAL NOT NULL DEFAULT 0.25,
          quantity REAL NOT NULL DEFAULT 0.20,
          urgency REAL NOT NULL DEFAULT 0.15,
          reliability REAL NOT NULL DEFAULT 0.10,
          updated_at TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 10) {
      // Notifications are addressed to user ids that may not have their full
      // profile on this device (Firestore only shares a profile with its owner
      // and administrators). Drop the foreign key to `users` so such rows can
      // still be stored and synced; the recipient's own device keeps the row.
      if (await _tableExists(db, 'notifications')) {
        final columns = (await db.rawQuery('PRAGMA table_info(notifications)'))
            .map((row) => row['name'].toString())
            .toSet();
        String source(String column, String fallback) =>
            columns.contains(column) ? column : fallback;
        await db.execute('''
          CREATE TABLE IF NOT EXISTS notifications_v10 (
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
            updated_at TEXT
          )
        ''');
        await db.execute('''
          INSERT OR REPLACE INTO notifications_v10
            (id, user_id, title, body, kind, entity_type, entity_id, dedupe_key,
             read_at, created_at, updated_at)
          SELECT
            ${source('id', "''")} AS id,
            ${source('user_id', "''")} AS user_id,
            ${source('title', "''")} AS title,
            ${source('body', "''")} AS body,
            ${source('kind', "'system'")} AS kind,
            ${source('entity_type', 'NULL')} AS entity_type,
            ${source('entity_id', 'NULL')} AS entity_id,
            ${source('dedupe_key', 'NULL')} AS dedupe_key,
            ${source('read_at', 'NULL')} AS read_at,
            ${source('created_at', "''")} AS created_at,
            ${source('updated_at', 'NULL')} AS updated_at
          FROM notifications
        ''');
        await db.execute('DROP TABLE notifications');
        await db.execute(
          'ALTER TABLE notifications_v10 RENAME TO notifications',
        );
        await _createIndexIfPossible(
          db,
          'idx_notifications_user',
          'notifications',
          ['user_id', 'created_at'],
        );
        await _createIndexIfPossible(
          db,
          'idx_notifications_unread',
          'notifications',
          ['user_id', 'read_at'],
        );
        await _createIndexIfPossible(
          db,
          'idx_notifications_dedupe',
          'notifications',
          ['user_id', 'dedupe_key'],
          unique: true,
          where: 'dedupe_key IS NOT NULL',
        );
      }

      // Shared notification routing directory. Firestore rules only let an
      // account read its own profile (or an administrator read every profile),
      // so devices need a small non-sensitive list of who belongs to which NGO
      // and who is active to address notifications. It holds no name, email,
      // phone or address.
      await db.execute('''
        CREATE TABLE IF NOT EXISTS user_directory (
          id TEXT PRIMARY KEY,
          role TEXT NOT NULL DEFAULT 'donor',
          ngo_id TEXT,
          status TEXT NOT NULL DEFAULT 'active',
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_user_directory_ngo '
        'ON user_directory (ngo_id, status)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_user_directory_role '
        'ON user_directory (role, status)',
      );
      if (await _tableExists(db, 'users') &&
          await _columnExists(db, 'users', 'id')) {
        final columns = (await db.rawQuery('PRAGMA table_info(users)'))
            .map((row) => row['name'].toString())
            .toSet();
        final roleColumn = columns.contains('role') ? 'role' : "'donor'";
        final ngoColumn = columns.contains('ngo_id') ? 'ngo_id' : 'NULL';
        final statusColumn = columns.contains('status') ? 'status' : "'active'";
        final updatedColumn = columns.contains('updated_at')
            ? 'updated_at'
            : "''";
        final users = await db.rawQuery(
          'SELECT id, $roleColumn AS role, $ngoColumn AS ngo_id, '
          '$statusColumn AS status, $updatedColumn AS updated_at FROM users',
        );
        final now = serializeDate(DateTime.now());
        final canQueue = await _tableHasColumns(db, 'sync_outbox', const [
          'id',
          'entity_type',
          'entity_id',
          'operation',
          'payload',
          'attempts',
          'last_error',
          'created_at',
          'synced_at',
        ]);
        for (final row in users) {
          final id = row['id'] as String?;
          if (id == null || id.isEmpty) continue;
          final rawUpdated = row['updated_at'] as String?;
          final directoryRow = <String, Object?>{
            'id': id,
            'role': (row['role'] as String?) ?? UserRole.donor.name,
            'ngo_id': row['ngo_id'],
            'status': (row['status'] as String?) ?? AccountStatus.active.name,
            'updated_at': rawUpdated == null || rawUpdated.isEmpty
                ? now
                : rawUpdated,
          };
          await db.insert(
            'user_directory',
            directoryRow,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          if (canQueue) {
            await db.insert('sync_outbox', {
              'id': const Uuid().v4(),
              'entity_type': 'user_directory',
              'entity_id': id,
              'operation': 'upsert',
              'payload': jsonEncode(directoryRow),
              'attempts': 0,
              'last_error': null,
              'created_at': now,
              'synced_at': null,
            });
          }
        }
      }
    }
  }

  /// Removes the demo workspace that older releases seeded on first launch.
  ///
  /// Rows are identified by the stable ids from the old test fixture, so real
  /// accounts and content created after the upgrade are left untouched. Queued
  /// uploads and audit rows tied to the demo data are removed too, and
  /// tombstones are written so an older remote copy cannot resurrect the demo
  /// workspace.
  static Future<void> _removeDemoData(Database db) async {
    const demoUsers = <String>{
      'user-sarah',
      'user-daniel',
      'user-grace',
      'user-ama',
      'user-kwame',
      'user-bright',
    };
    const demoNgos = <String>{
      'ngo-hope',
      'ngo-warm',
      'ngo-green',
      'ngo-bright',
    };
    const demoRequests = <String>{
      'req-food',
      'req-water',
      'req-jackets',
      'req-blankets',
      'req-school',
      'req-hygiene',
      'req-books',
    };
    const demoDonations = <String>{
      'don-food-active',
      'don-jackets',
      'don-school',
      'don-water-cancelled',
    };
    const demoSchedules = <String>{'sch-weekly', 'sch-monthly'};
    const demoRules = <String>{'rule-medical', 'rule-food'};
    const demoMatches = <String>{'match-seed-food'};
    const demoNotifications = <String>{
      'notif-welcome-sarah',
      'notif-handoff-sarah',
      'notif-assigned-hope',
    };
    final allDemoIds = <String>{
      ...demoUsers,
      ...demoNgos,
      ...demoRequests,
      ...demoDonations,
      ...demoSchedules,
      ...demoRules,
      ...demoMatches,
      ...demoNotifications,
    };
    final now = serializeDate(DateTime.now());

    Future<void> deleteWhere(
      String table,
      String where,
      List<Object?> args,
    ) async {
      if (!await _tableExists(db, table)) return;
      await db.delete(table, where: where, whereArgs: args);
    }

    Future<void> deleteIds(String table, Set<String> ids) async {
      if (ids.isEmpty || !await _tableExists(db, table)) return;
      final placeholders = List.filled(ids.length, '?').join(',');
      await db.delete(
        table,
        where: 'id IN ($placeholders)',
        whereArgs: ids.toList(),
      );
    }

    // Remove queued uploads for demo rows before deleting them. Some queued
    // payloads only reference the demo ids inside JSON, so the payload text is
    // checked as a fallback.
    if (await _tableExists(db, 'sync_outbox')) {
      final rows = await db.query(
        'sync_outbox',
        columns: ['id', 'entity_id', 'payload'],
      );
      for (final row in rows) {
        final entityId = row['entity_id'] as String? ?? '';
        final payload = row['payload'] as String? ?? '';
        final isDemo =
            allDemoIds.contains(entityId) ||
            demoUsers.any((id) => payload.contains(id)) ||
            demoNgos.any((id) => payload.contains(id));
        if (isDemo) {
          await db.delete(
            'sync_outbox',
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      }
    }

    // Audit entries are linked to demo actors or entities. Delete them before
    // the rows they describe so the admin trail does not keep stale names.
    if (await _tableExists(db, 'audit_logs')) {
      final actors = demoUsers.toList();
      final entities = allDemoIds.toList();
      await db.delete(
        'audit_logs',
        where:
            'actor_id IN (${List.filled(actors.length, '?').join(',')}) '
            'OR entity_id IN (${List.filled(entities.length, '?').join(',')})',
        whereArgs: [...actors, ...entities],
      );
    }

    // Child rows first; users and NGOs last so foreign keys stay valid.
    await deleteWhere(
      'notifications',
      'user_id IN (${List.filled(demoUsers.length, '?').join(',')})',
      demoUsers.toList(),
    );
    await deleteWhere(
      'ngo_category_cooldowns',
      'ngo_id IN (${List.filled(demoNgos.length, '?').join(',')})',
      demoNgos.toList(),
    );
    await deleteIds('matches', demoMatches);
    await deleteIds('donations', demoDonations);
    await deleteIds('schedules', demoSchedules);
    await deleteIds('auto_rules', demoRules);
    await deleteIds('ngo_requests', demoRequests);
    await deleteIds('users', demoUsers);
    await deleteIds('ngos', demoNgos);

    if (await _tableExists(db, 'app_meta')) {
      await db.delete(
        'app_meta',
        where: 'key IN (?, ?)',
        whereArgs: ['seeded', 'seeded_at'],
      );
    }

    // Remember the deletion so an older remote document cannot re-create the
    // demo workspace on the next pull.
    if (await _tableExists(db, 'sync_tombstones')) {
      final byType = <String, Set<String>>{
        'user': demoUsers,
        'ngo': demoNgos,
        'ngo_request': demoRequests,
        'donation': demoDonations,
        'schedule': demoSchedules,
        'auto_rule': demoRules,
        'match': demoMatches,
        'notification': demoNotifications,
      };
      for (final entry in byType.entries) {
        for (final id in entry.value) {
          await db.insert('sync_tombstones', {
            'entity_type': entry.key,
            'entity_id': id,
            'deleted_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    }
  }

  /// Opens an empty in-memory database. Test helpers add their own fixture.
  static Future<AppDatabase> openInMemory({DatabaseFactory? factory}) async {
    final resolvedFactory = factory ?? await createDatabaseFactory();
    return open(
      factory: resolvedFactory,
      path: inMemoryDatabasePath,
      singleInstance: false,
    );
  }

  String newId() => _uuid.v4();

  Future<void> close() async {
    final controllers = List<StreamController<dynamic>>.from(_streams);
    _streams.clear();
    _listeners.clear();
    // Closing the controllers is best-effort: a subscription that is paused
    // (for example a Riverpod provider torn down with the widget tree) would
    // otherwise keep the returned future pending forever and block the
    // database from closing.
    for (final controller in controllers) {
      unawaited(controller.close());
    }
    unawaited(_changeSignal.close());
    await db.close();
  }

  /// Fires after every local write so sync can upload promptly instead of
  /// waiting for the next periodic drain.
  Stream<void> get changes => _changeSignal.stream;

  /// Emits the initial value immediately and re-queries after every write.
  Stream<T> watch<T>(Future<T> Function() load) {
    late final StreamController<T> controller;
    Future<void> emit() async {
      try {
        final value = await load();
        if (!controller.isClosed) controller.add(value);
      } catch (error, stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      }
    }

    controller = StreamController<T>(
      onListen: () {
        _listeners.add(emit);
        _streams.add(controller);
        emit();
      },
      onCancel: () {
        _listeners.remove(emit);
        _streams.remove(controller);
      },
    );
    return controller.stream;
  }

  void notifyChanged() {
    if (!_changeSignal.isClosed) _changeSignal.add(null);
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  Future<void> recordAudit({
    String? actorId,
    required String action,
    required String entityType,
    required String entityId,
    String details = '',
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    final row = <String, Object?>{
      'id': newId(),
      'actor_id': actorId,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'details': details,
      'created_at': serializeDate(DateTime.now()),
    };
    await target.insert('audit_logs', row);
    await enqueueSync(
      entityType: 'audit_log',
      entityId: row['id']! as String,
      operation: 'upsert',
      payload: row,
      executor: target,
    );
  }

  Future<void> enqueueSync({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    await target.insert('sync_outbox', {
      'id': newId(),
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': jsonEncode(payload),
      'attempts': 0,
      'last_error': null,
      'created_at': serializeDate(DateTime.now()),
      'synced_at': null,
    });
    // Every user profile write also refreshes the lightweight directory row
    // that other devices use to route notifications. Keeping this in one place
    // means role, NGO and status changes can never leave the directory stale.
    if (entityType == 'user' &&
        operation == 'upsert' &&
        (payload.containsKey('role') ||
            payload.containsKey('status') ||
            payload.containsKey('ngo_id'))) {
      await _enqueueUserDirectory(target, entityId, payload);
    }
  }

  Future<void> _enqueueUserDirectory(
    DatabaseExecutor target,
    String entityId,
    Map<String, Object?> payload,
  ) async {
    final id = (payload['id'] as String?) ?? entityId;
    if (id.isEmpty) return;
    final directoryRow = <String, Object?>{
      'id': id,
      'role': (payload['role'] as String?) ?? UserRole.donor.name,
      'ngo_id': payload['ngo_id'],
      'status': (payload['status'] as String?) ?? AccountStatus.active.name,
      'updated_at': payload['updated_at'] ?? serializeDate(DateTime.now()),
    };
    // Safe to REPLACE: nothing references `user_directory` with a foreign key.
    await target.insert(
      'user_directory',
      directoryRow,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await target.insert('sync_outbox', {
      'id': newId(),
      'entity_type': 'user_directory',
      'entity_id': id,
      'operation': 'upsert',
      'payload': jsonEncode(directoryRow),
      'attempts': 0,
      'last_error': null,
      'created_at': serializeDate(DateTime.now()),
      'synced_at': null,
    });
  }

  /// Queues the current SQLite row for an entity so remote devices always
  /// receive a complete document (partial payloads cannot be replayed into a
  /// fresh database because most columns are `NOT NULL`).
  Future<void> enqueueRow({
    required String entityType,
    required String table,
    required String id,
    String idColumn = 'id',
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    final rows = await target.query(
      table,
      where: '$idColumn = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    await enqueueSync(
      entityType: entityType,
      entityId: id,
      operation: 'upsert',
      payload: rows.first,
      executor: target,
    );
  }

  /// Queues every row currently stored locally.
  ///
  /// Queues every local row. Used by tests after loading a fixture, and by
  /// maintenance flows that need to repair a partially uploaded workspace.
  /// User rows use [AppUser.toSyncMap] so credentials are never uploaded.
  Future<void> enqueueAllRowsForSync() async {
    for (final entityType in syncEntityOrder) {
      // Directory rows are queued alongside their user profile below.
      if (entityType == 'user_directory') continue;
      final table = entityTables[entityType];
      if (table == null) continue;
      final rows = await db.query(table);
      for (final row in rows) {
        final id = row['id'] as String?;
        if (id == null) continue;
        if (entityType == 'user') {
          await enqueueSync(
            entityType: entityType,
            entityId: id,
            operation: 'upsert',
            payload: AppUser.fromMap(row).toSyncMap(),
          );
        } else {
          await enqueueRow(entityType: entityType, table: table, id: id);
        }
      }
    }
  }

  /// Queues a deletion and records a local tombstone so a stale remote copy
  /// cannot resurrect the row.
  Future<void> enqueueDelete({
    required String entityType,
    required String entityId,
    Map<String, Object?> payload = const {},
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    await recordTombstone(
      entityType: entityType,
      entityId: entityId,
      executor: target,
    );
    await enqueueSync(
      entityType: entityType,
      entityId: entityId,
      operation: 'delete',
      payload: {...payload, 'entity_id': entityId},
      executor: target,
    );
  }

  Future<void> recordTombstone({
    required String entityType,
    required String entityId,
    DateTime? deletedAt,
    DatabaseExecutor? executor,
  }) async {
    await (executor ?? db).insert('sync_tombstones', {
      'entity_type': entityType,
      'entity_id': entityId,
      'deleted_at': serializeDate(deletedAt ?? DateTime.now()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ------------------------------------------------------- Category cooldown

  /// Starts (or restarts) the one-hour same-category cooldown for an NGO.
  Future<void> startCategoryCooldown({
    required String ngoId,
    required ItemCategory category,
    String? requestId,
    String reason = '',
    DateTime? startedAt,
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    final start = startedAt ?? DateTime.now();
    final cooldown = CategoryCooldown(
      ngoId: ngoId,
      category: category,
      requestId: requestId,
      reason: reason,
      startedAt: start,
      expiresAt: start.add(categoryCooldownDuration),
    );
    await target.insert(
      'ngo_category_cooldowns',
      cooldown.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await enqueueSync(
      entityType: 'cooldown',
      entityId: cooldown.id,
      operation: 'upsert',
      payload: cooldown.toMap(),
      executor: target,
    );
  }

  Future<CategoryCooldown?> activeCooldown({
    required String ngoId,
    required ItemCategory category,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    final rows = await db.query(
      'ngo_category_cooldowns',
      where: 'ngo_id = ? AND category = ? AND expires_at > ?',
      whereArgs: [ngoId, category.name, serializeDate(now)],
      limit: 1,
    );
    return rows.isEmpty ? null : CategoryCooldown.fromMap(rows.first);
  }

  Stream<List<CategoryCooldown>> watchCooldowns(String ngoId) =>
      watch(() => listCooldowns(ngoId: ngoId));

  Future<List<CategoryCooldown>> listCooldowns({
    String? ngoId,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    final rows = await db.query(
      'ngo_category_cooldowns',
      where: ngoId == null ? 'expires_at > ?' : 'ngo_id = ? AND expires_at > ?',
      whereArgs: ngoId == null
          ? [serializeDate(now)]
          : [ngoId, serializeDate(now)],
      orderBy: 'expires_at ASC',
    );
    return rows.map(CategoryCooldown.fromMap).toList();
  }

  /// Removes a cooldown whose originating request was reopened (for example a
  /// handoff expired and the reserved quantity was released).
  Future<void> clearCategoryCooldownForRequest(
    String requestId, {
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    final rows = await target.query(
      'ngo_category_cooldowns',
      where: 'request_id = ?',
      whereArgs: [requestId],
    );
    if (rows.isEmpty) return;
    await target.delete(
      'ngo_category_cooldowns',
      where: 'request_id = ?',
      whereArgs: [requestId],
    );
    for (final row in rows) {
      final cooldown = CategoryCooldown.fromMap(row);
      await recordTombstone(
        entityType: 'cooldown',
        entityId: cooldown.id,
        executor: target,
      );
      await enqueueSync(
        entityType: 'cooldown',
        entityId: cooldown.id,
        operation: 'delete',
        payload: cooldown.toMap(),
        executor: target,
      );
    }
  }

  // ----------------------------------------------------------- Remote sync

  static const Map<String, String> entityTables = {
    'user': 'users',
    'user_directory': 'user_directory',
    'ngo': 'ngos',
    'ngo_request': 'ngo_requests',
    'donation': 'donations',
    'schedule': 'schedules',
    'auto_rule': 'auto_rules',
    'match': 'matches',
    'notification': 'notifications',
    'audit_log': 'audit_logs',
    'cooldown': 'ngo_category_cooldowns',
    'matching_config': 'matching_config',
  };

  /// Entity types in dependency order, used for the initial remote pull.
  static const List<String> syncEntityOrder = [
    'user',
    'user_directory',
    'ngo',
    'ngo_request',
    'schedule',
    'donation',
    'auto_rule',
    'match',
    'notification',
    'audit_log',
    'cooldown',
    'matching_config',
  ];

  static DateTime? _rowTimestamp(String table, Map<String, Object?> row) {
    final stamp = table == 'audit_logs'
        ? row['created_at']
        : row['updated_at'] ?? row['created_at'];
    return stamp is DateTime ? stamp : parseDate(stamp);
  }

  /// Applies one Firestore document into SQLite using last-write-wins.
  ///
  /// Returns `true` when local rows changed. Unknown entities are ignored so a
  /// newer client can add collections without breaking older installs.
  Future<bool> applyRemoteRow({
    required String entityType,
    required String entityId,
    required Map<String, Object?> data,
    DateTime? updatedAt,
    bool deleted = false,
  }) async {
    final table = entityTables[entityType];
    if (table == null) return false;

    final values = Map<String, Object?>.from(data)
      ..remove('entity_id')
      ..remove('entity_type')
      ..remove('server_updated_at')
      ..remove('deleted_at');
    final remoteAt =
        updatedAt ??
        _rowTimestamp(table, values) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    if (deleted) {
      await recordTombstone(
        entityType: entityType,
        entityId: entityId,
        deletedAt: remoteAt,
      );
      final local = await _findRow(table, entityId, values);
      final localAt = local == null ? null : _rowTimestamp(table, local);
      if (localAt != null && localAt.isAfter(remoteAt)) return false;
      if (local == null) return false;
      await _deleteRow(table, entityId, values);
      notifyChanged();
      return true;
    }

    // A tombstone that is at least as new as the remote row wins. This stops a
    // stale listener or an offline device from resurrecting a deleted row.
    final tombstones = await db.query(
      'sync_tombstones',
      columns: ['deleted_at'],
      where: 'entity_type = ? AND entity_id = ?',
      whereArgs: [entityType, entityId],
      limit: 1,
    );
    if (tombstones.isNotEmpty) {
      final deletedAt = parseDate(tombstones.first['deleted_at']);
      if (deletedAt != null && !remoteAt.isAfter(deletedAt)) return false;
    }

    // Notifications are addressed to a local user id. The rules let every
    // signed-in member read the collection, so only keep the ones addressed
    // to a profile this device already mirrors; the recipient's device holds
    // its own profile and therefore receives its own inbox.
    if (table == 'notifications') {
      final userId = values['user_id'];
      if (userId is! String || userId.isEmpty) return false;
      final known = await db.query(
        'users',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [userId],
        limit: 1,
      );
      if (known.isEmpty) return false;
    }

    if (table == 'ngo_category_cooldowns') {
      values['ngo_id'] ??= entityId.split('::').first;
      values['category'] ??= entityId.split('::').last;
    } else {
      values['id'] = entityId;
    }

    final existing = await _findRow(table, entityId, values);
    final localAt = existing == null ? null : _rowTimestamp(table, existing);
    if (localAt != null && localAt.isAfter(remoteAt)) return false;
    if (localAt != null && localAt.isAtSameMomentAs(remoteAt)) return false;

    final merged = <String, Object?>{...?existing, ...values};
    if (table == 'users') {
      merged['password_hash'] ??= '';
      merged['password_salt'] ??= '';
      merged['password_iterations'] ??= 12000;
      merged['failed_attempts'] ??= 0;
    }
    // Never use `ConflictAlgorithm.replace` here. REPLACE deletes the existing
    // row before it inserts the new one, and that delete fires the
    // `ON DELETE CASCADE` rules, so a remote update would wipe the local
    // sessions, donations and matches that belong to the row.
    if (existing == null) {
      await db.insert(
        table,
        merged,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } else if (table == 'ngo_category_cooldowns') {
      await db.update(
        table,
        merged,
        where: 'ngo_id = ? AND category = ?',
        whereArgs: [merged['ngo_id'], merged['category']],
      );
    } else {
      await db.update(table, merged, where: 'id = ?', whereArgs: [entityId]);
    }
    notifyChanged();
    return true;
  }

  Future<Map<String, Object?>?> _findRow(
    String table,
    String entityId,
    Map<String, Object?> values,
  ) async {
    final List<Map<String, Object?>> rows;
    if (table == 'ngo_category_cooldowns') {
      final ngoId = values['ngo_id'] ?? entityId.split('::').first;
      final category = values['category'] ?? entityId.split('::').last;
      rows = await db.query(
        table,
        where: 'ngo_id = ? AND category = ?',
        whereArgs: [ngoId, category],
        limit: 1,
      );
    } else {
      rows = await db.query(
        table,
        where: 'id = ?',
        whereArgs: [entityId],
        limit: 1,
      );
    }
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> _deleteRow(
    String table,
    String entityId,
    Map<String, Object?> values,
  ) async {
    if (table == 'ngo_category_cooldowns') {
      final ngoId = values['ngo_id'] ?? entityId.split('::').first;
      final category = values['category'] ?? entityId.split('::').last;
      await db.delete(
        table,
        where: 'ngo_id = ? AND category = ?',
        whereArgs: [ngoId, category],
      );
    } else {
      await db.delete(table, where: 'id = ?', whereArgs: [entityId]);
    }
  }

  /// Adds an in-app notification for [userId].
  ///
  /// Callers are responsible for calling [notifyChanged] once their write is
  /// complete, so the unread badge only refreshes after the whole operation.
  Future<void> addNotification({
    required String userId,
    required String title,
    String body = '',
    NotificationKind kind = NotificationKind.system,
    String? entityType,
    String? entityId,
    String? dedupeKey,
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    if (dedupeKey != null) {
      final existing = await target.query(
        'notifications',
        columns: ['id'],
        where: 'user_id = ? AND dedupe_key = ?',
        whereArgs: [userId, dedupeKey],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
    }
    final now = serializeDate(DateTime.now());
    final row = <String, Object?>{
      'id': newId(),
      'user_id': userId,
      'title': title,
      'body': body,
      'kind': kind.name,
      'entity_type': entityType,
      'entity_id': entityId,
      'dedupe_key': dedupeKey,
      'read_at': null,
      'created_at': now,
      'updated_at': now,
    };
    await target.insert('notifications', row);
    await enqueueSync(
      entityType: 'notification',
      entityId: row['id']! as String,
      operation: 'upsert',
      payload: row,
      executor: target,
    );
  }

  /// Active user ids attached to an NGO, used to fan out notifications.
  ///
  /// Reads the routing directory rather than `users`, because Firestore only
  /// shares a full profile with its owner and administrators.
  Future<List<String>> userIdsForNgo(String ngoId) async {
    final rows = await db.query(
      'user_directory',
      columns: ['id'],
      where: 'ngo_id = ? AND status = ?',
      whereArgs: [ngoId, AccountStatus.active.name],
    );
    return [for (final row in rows) row['id'] as String];
  }

  Future<List<String>> adminUserIds() async {
    final rows = await db.query(
      'user_directory',
      columns: ['id'],
      where: 'role = ? AND status = ?',
      whereArgs: [UserRole.admin.name, AccountStatus.active.name],
    );
    return [for (final row in rows) row['id'] as String];
  }

  /// Local profile id linked to the signed-in Firebase account, when this
  /// device already mirrors that account.
  Future<String?> localUserIdForFirebaseUid(String firebaseUid) async {
    final rows = await db.query(
      'users',
      columns: ['id'],
      where: 'firebase_uid = ?',
      whereArgs: [firebaseUid],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['id'] as String?;
  }

  /// Whether the local mirror marks [firebaseUid] as an administrator. Admins
  /// may read the full user collection; everyone else only their own profile.
  Future<bool> isAdminForFirebaseUid(String firebaseUid) async {
    final rows = await db.query(
      'users',
      columns: ['role'],
      where: 'firebase_uid = ?',
      whereArgs: [firebaseUid],
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['role'] == UserRole.admin.name;
  }

  static const List<String> _schema = [
    '''
    CREATE TABLE app_meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE users (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      email TEXT NOT NULL UNIQUE COLLATE NOCASE,
      password_hash TEXT NOT NULL,
      password_salt TEXT NOT NULL,
      password_iterations INTEGER NOT NULL DEFAULT 12000,
      failed_attempts INTEGER NOT NULL DEFAULT 0,
      locked_until TEXT,
      recovery_question TEXT,
      recovery_answer_hash TEXT,
      recovery_answer_salt TEXT,
      role TEXT NOT NULL,
      ngo_id TEXT,
      phone TEXT,
      address TEXT,
      lat REAL,
      lng REAL,
      status TEXT NOT NULL DEFAULT 'active',
      firebase_uid TEXT,
      photo_url TEXT,
      points INTEGER NOT NULL DEFAULT 0,
      level INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (ngo_id) REFERENCES ngos (id) ON DELETE SET NULL
    )
    ''',
    '''
    CREATE TABLE user_directory (
      id TEXT PRIMARY KEY,
      role TEXT NOT NULL DEFAULT 'donor',
      ngo_id TEXT,
      status TEXT NOT NULL DEFAULT 'active',
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE sessions (
      token TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      expires_at TEXT NOT NULL,
      FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE ngos (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      cause_category TEXT NOT NULL,
      address TEXT NOT NULL DEFAULT '',
      lat REAL,
      lng REAL,
      verification_status TEXT NOT NULL DEFAULT 'pending',
      contact_email TEXT NOT NULL DEFAULT '',
      phone TEXT,
      registration_number TEXT,
      photo_url TEXT,
      active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE ngo_requests (
      id TEXT PRIMARY KEY,
      ngo_id TEXT NOT NULL,
      title TEXT NOT NULL,
      category TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      quantity_requested INTEGER NOT NULL,
      quantity_fulfilled INTEGER NOT NULL DEFAULT 0,
      unit TEXT NOT NULL DEFAULT 'items',
      urgency TEXT NOT NULL DEFAULT 'normal',
      pickup_address TEXT NOT NULL DEFAULT '',
      lat REAL,
      lng REAL,
      needed_by TEXT,
      status TEXT NOT NULL DEFAULT 'open',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (ngo_id) REFERENCES ngos (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE donations (
      id TEXT PRIMARY KEY,
      donor_id TEXT NOT NULL,
      title TEXT NOT NULL,
      category TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      quantity INTEGER NOT NULL DEFAULT 1,
      quantity_fulfilled INTEGER NOT NULL DEFAULT 0,
      unit TEXT NOT NULL DEFAULT 'items',
      condition TEXT NOT NULL DEFAULT 'Good',
      pickup_address TEXT NOT NULL DEFAULT '',
      lat REAL,
      lng REAL,
      status TEXT NOT NULL DEFAULT 'draft',
      source TEXT NOT NULL DEFAULT 'manual',
      preferred_ngo_id TEXT,
      assigned_ngo_id TEXT,
      request_id TEXT,
      schedule_id TEXT,
      scheduled_for TEXT,
      handoff_expires_at TEXT,
      recurrence_label TEXT,
      cancel_reason TEXT,
      cancelled_at TEXT,
      cancelled_by TEXT,
      points_awarded INTEGER NOT NULL DEFAULT 0,
      proof_photo TEXT,
      proof_note TEXT,
      proof_at TEXT,
      pickup_photo TEXT,
      pickup_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (donor_id) REFERENCES users (id) ON DELETE CASCADE,
      FOREIGN KEY (assigned_ngo_id) REFERENCES ngos (id) ON DELETE SET NULL,
      FOREIGN KEY (request_id) REFERENCES ngo_requests (id) ON DELETE SET NULL,
      FOREIGN KEY (schedule_id) REFERENCES schedules (id) ON DELETE SET NULL
    )
    ''',
    '''
    CREATE TABLE schedules (
      id TEXT PRIMARY KEY,
      donor_id TEXT NOT NULL,
      title TEXT NOT NULL,
      category TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      quantity INTEGER NOT NULL DEFAULT 1,
      unit TEXT NOT NULL DEFAULT 'items',
      pickup_address TEXT NOT NULL DEFAULT '',
      lat REAL,
      lng REAL,
      recurrence TEXT NOT NULL,
      days_of_week TEXT NOT NULL DEFAULT '',
      day_of_month INTEGER,
      time_minutes INTEGER NOT NULL,
      starts_on TEXT NOT NULL,
      ends_on TEXT,
      next_run_at TEXT NOT NULL,
      last_run_at TEXT,
      status TEXT NOT NULL DEFAULT 'active',
      auto_match INTEGER NOT NULL DEFAULT 1,
      auto_queue INTEGER NOT NULL DEFAULT 0,
      preferred_ngo_id TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (donor_id) REFERENCES users (id) ON DELETE CASCADE,
      FOREIGN KEY (preferred_ngo_id) REFERENCES ngos (id) ON DELETE SET NULL
    )
    ''',
    '''
    CREATE TABLE auto_rules (
      id TEXT PRIMARY KEY,
      donor_id TEXT NOT NULL,
      name TEXT NOT NULL,
      enabled INTEGER NOT NULL DEFAULT 1,
      category TEXT NOT NULL,
      min_quantity INTEGER NOT NULL DEFAULT 1,
      min_urgency TEXT NOT NULL DEFAULT 'normal',
      max_distance_km REAL NOT NULL DEFAULT 25,
      monthly_limit INTEGER NOT NULL DEFAULT 4,
      month_key TEXT NOT NULL DEFAULT '',
      month_count INTEGER NOT NULL DEFAULT 0,
      auto_queue INTEGER NOT NULL DEFAULT 1,
      notify_only INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (donor_id) REFERENCES users (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE matches (
      id TEXT PRIMARY KEY,
      donation_id TEXT NOT NULL,
      ngo_request_id TEXT NOT NULL,
      ngo_id TEXT NOT NULL,
      score REAL NOT NULL,
      reasons TEXT NOT NULL DEFAULT '',
      factors TEXT,
      quantity INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'suggested',
      created_at TEXT NOT NULL,
      updated_at TEXT,
      UNIQUE (donation_id, ngo_request_id),
      FOREIGN KEY (donation_id) REFERENCES donations (id) ON DELETE CASCADE,
      FOREIGN KEY (ngo_request_id) REFERENCES ngo_requests (id) ON DELETE CASCADE,
      FOREIGN KEY (ngo_id) REFERENCES ngos (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE audit_logs (
      id TEXT PRIMARY KEY,
      actor_id TEXT,
      action TEXT NOT NULL,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      details TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
    ''',
    '''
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
    ''',
    '''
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
      updated_at TEXT
    )
    ''',
    '''
    CREATE TABLE ngo_category_cooldowns (
      ngo_id TEXT NOT NULL,
      category TEXT NOT NULL,
      request_id TEXT,
      reason TEXT NOT NULL DEFAULT '',
      started_at TEXT NOT NULL,
      expires_at TEXT NOT NULL,
      PRIMARY KEY (ngo_id, category)
    )
    ''',
    '''
    CREATE TABLE matching_config (
      id TEXT PRIMARY KEY,
      distance REAL NOT NULL DEFAULT 0.30,
      category REAL NOT NULL DEFAULT 0.25,
      quantity REAL NOT NULL DEFAULT 0.20,
      urgency REAL NOT NULL DEFAULT 0.15,
      reliability REAL NOT NULL DEFAULT 0.10,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE sync_tombstones (
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      deleted_at TEXT NOT NULL,
      PRIMARY KEY (entity_type, entity_id)
    )
    ''',
    'CREATE INDEX idx_users_role ON users (role)',
    'CREATE INDEX idx_sessions_user ON sessions (user_id)',
    'CREATE INDEX idx_ngo_requests_ngo ON ngo_requests (ngo_id, status)',
    'CREATE INDEX idx_ngo_requests_category ON ngo_requests (category, status)',
    'CREATE INDEX idx_donations_donor ON donations (donor_id, created_at)',
    'CREATE INDEX idx_donations_status ON donations (status)',
    'CREATE INDEX idx_donations_ngo ON donations (assigned_ngo_id)',
    'CREATE INDEX idx_schedules_donor ON schedules (donor_id, status)',
    'CREATE INDEX idx_schedules_next ON schedules (next_run_at)',
    'CREATE INDEX idx_auto_rules_donor ON auto_rules (donor_id)',
    'CREATE INDEX idx_matches_donation ON matches (donation_id, score)',
    'CREATE INDEX idx_notifications_user '
        'ON notifications (user_id, created_at)',
    'CREATE INDEX idx_notifications_unread '
        'ON notifications (user_id, read_at)',
    'CREATE UNIQUE INDEX idx_donations_schedule_run '
        'ON donations (schedule_id, scheduled_for) '
        'WHERE schedule_id IS NOT NULL',
    'CREATE UNIQUE INDEX idx_users_firebase_uid '
        'ON users (firebase_uid) WHERE firebase_uid IS NOT NULL',
    'CREATE INDEX idx_cooldowns_expiry '
        'ON ngo_category_cooldowns (expires_at)',
    'CREATE INDEX idx_tombstones_deleted '
        'ON sync_tombstones (deleted_at)',
    'CREATE UNIQUE INDEX idx_notifications_dedupe '
        'ON notifications (user_id, dedupe_key) '
        'WHERE dedupe_key IS NOT NULL',
    'CREATE INDEX idx_ngos_location ON ngos (lat, lng)',
    'CREATE INDEX idx_donations_location ON donations (lat, lng)',
    'CREATE INDEX idx_ngo_requests_location ON ngo_requests (lat, lng)',
    'CREATE INDEX idx_user_directory_ngo ON user_directory (ngo_id, status)',
    'CREATE INDEX idx_user_directory_role ON user_directory (role, status)',
  ];
}
