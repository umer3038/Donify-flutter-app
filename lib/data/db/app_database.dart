import 'dart:async';
import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import 'database_factory.dart';
import 'seed.dart';

/// Offline-first SQLite database.
///
/// Repositories own their SQL; this class owns the connection, migrations,
/// change notifications, and the cross-cutting audit/outbox tables.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;
  final _listeners = <void Function()>{};
  final _streams = <StreamController<dynamic>>{};
  final _uuid = const Uuid();

  static const int schemaVersion = 2;

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
    bool seed = true,
    bool singleInstance = true,
  }) async {
    final resolvedFactory = factory ?? await createDatabaseFactory();
    final resolvedPath = path ?? await resolveDatabasePath();
    final database = await resolvedFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // Test databases are all `:memory:`; sharing one connection would
        // leak state (sessions, seed data) between tests.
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
    final appDatabase = AppDatabase._(database);
    if (seed) {
      await seedDemoData(database, appDatabase.newId);
    }
    return appDatabase;
  }

  /// Applies incremental schema changes for existing installs.
  ///
  /// Every step is written defensively: `ALTER TABLE ... ADD COLUMN` cannot be
  /// made idempotent in SQLite, so each step is only guarded by the version
  /// number and must never be reordered once released.
  static Future<void> _migrate(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE users ADD COLUMN password_iterations '
        'INTEGER NOT NULL DEFAULT 12000',
      );
      await db.execute(
        'ALTER TABLE users ADD COLUMN failed_attempts '
        'INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE users ADD COLUMN locked_until TEXT',
      );
      await db.execute(
        'ALTER TABLE users ADD COLUMN recovery_question TEXT',
      );
      await db.execute(
        'ALTER TABLE users ADD COLUMN recovery_answer_hash TEXT',
      );
      await db.execute(
        'ALTER TABLE users ADD COLUMN recovery_answer_salt TEXT',
      );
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
  }

  /// Used by widget tests before the app is bootstrapped.
  static Future<AppDatabase> openInMemory({DatabaseFactory? factory}) async {
    final resolvedFactory = factory ?? await createDatabaseFactory();
    return open(
      factory: resolvedFactory,
      path: inMemoryDatabasePath,
      seed: true,
      singleInstance: false,
    );
  }

  String newId() => _uuid.v4();

  Future<void> close() async {
    for (final controller in List<StreamController<dynamic>>.from(_streams)) {
      await controller.close();
    }
    _streams.clear();
    _listeners.clear();
    await db.close();
  }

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
    await (executor ?? db).insert('audit_logs', {
      'id': newId(),
      'actor_id': actorId,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'details': details,
      'created_at': serializeDate(DateTime.now()),
    });
  }

  Future<void> enqueueSync({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    DatabaseExecutor? executor,
  }) async {
    await (executor ?? db).insert('sync_outbox', {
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
    DatabaseExecutor? executor,
  }) async {
    await (executor ?? db).insert('notifications', {
      'id': newId(),
      'user_id': userId,
      'title': title,
      'body': body,
      'kind': kind.name,
      'entity_type': entityType,
      'entity_id': entityId,
      'read_at': null,
      'created_at': serializeDate(DateTime.now()),
    });
  }

  /// Active user ids attached to an NGO, used to fan out notifications.
  Future<List<String>> userIdsForNgo(String ngoId) async {
    final rows = await db.query(
      'users',
      columns: ['id'],
      where: 'ngo_id = ? AND status = ?',
      whereArgs: [ngoId, AccountStatus.active.name],
    );
    return [for (final row in rows) row['id'] as String];
  }

  Future<List<String>> adminUserIds() async {
    final rows = await db.query(
      'users',
      columns: ['id'],
      where: 'role = ? AND status = ?',
      whereArgs: [UserRole.admin.name, AccountStatus.active.name],
    );
    return [for (final row in rows) row['id'] as String];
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
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      FOREIGN KEY (ngo_id) REFERENCES ngos (id) ON DELETE SET NULL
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
      status TEXT NOT NULL DEFAULT 'suggested',
      created_at TEXT NOT NULL,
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
      read_at TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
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
  ];
}
