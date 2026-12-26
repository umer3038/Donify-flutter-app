import 'dart:async';

import 'package:donify/core/enums.dart';
import 'package:donify/core/formatting.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/auth_repository.dart';
import 'package:donify/data/repositories/schedule_repository.dart';
import 'package:donify/data/sync/remote_api.dart';
import 'package:donify/data/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

/// In-memory backend used to exercise the sync pipeline without Firebase.
class FakeRemote implements RemoteApi {
  FakeRemote({this.failing = false});

  bool failing;
  bool ready = true;

  /// Whether the shared workspace already has an administrator.
  bool adminExists = false;
  final List<SyncOperation> pushed = [];

  /// The Firebase account SyncService should treat as signed in.
  String? currentUid;

  /// Records the visibility scope of every pull request.
  final List<({String entityType, bool allUsers, String? ownUserId})>
  pullCalls = [];
  final List<({bool allUsers, String? ownUserId})> watchCalls = [];
  bool? watchAllUsers;
  String? watchOwnUserId;

  /// The `since` value of every pull request, in call order.
  final List<DateTime?> pullSince = [];
  final Map<String, RemoteChange> documents = {};
  final StreamController<RemoteChange> _changes =
      StreamController<RemoteChange>.broadcast();

  void send(RemoteChange change) {
    documents['${change.entityType}/${change.entityId}'] = change;
    _changes.add(change);
  }

  @override
  bool get isConfigured => true;

  @override
  bool get isReady => ready;

  @override
  String? get currentUserId => currentUid;

  @override
  Stream<bool> get readyChanges => const Stream<bool>.empty();

  @override
  Future<void> push(SyncOperation operation) async {
    if (failing) throw StateError('simulated network failure');
    pushed.add(operation);
  }

  @override
  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
    bool allUsers = true,
    String? ownUserId,
  }) async {
    pullSince.add(since);
    pullCalls.add((
      entityType: entityType,
      allUsers: allUsers,
      ownUserId: ownUserId,
    ));
    return [
      for (final change in documents.values)
        if (change.entityType == entityType)
          {
            ...change.data,
            'entity_id': change.entityId,
            'updated_at': change.updatedAt?.toUtc().toIso8601String(),
            'deleted_at': change.deleted
                ? change.updatedAt?.toUtc().toIso8601String()
                : null,
          },
    ];
  }

  @override
  Future<Map<String, Object?>?> fetch({
    required String entityType,
    required String entityId,
  }) async {
    final change = documents['$entityType/$entityId'];
    if (change == null) return null;
    return {...change.data, 'entity_id': change.entityId};
  }

  @override
  Future<Map<String, Object?>?> fetchWhere({
    required String entityType,
    required String field,
    required Object? value,
  }) async {
    for (final change in documents.values) {
      if (change.entityType == entityType && change.data[field] == value) {
        return {...change.data, 'entity_id': change.entityId};
      }
    }
    return null;
  }

  @override
  Stream<RemoteChange> watchChanges({bool allUsers = true, String? ownUserId}) {
    watchAllUsers = allUsers;
    watchOwnUserId = ownUserId;
    watchCalls.add((allUsers: allUsers, ownUserId: ownUserId));
    return _changes.stream;
  }

  @override
  Future<bool> claimAdministratorBootstrap() async => true;

  @override
  Future<bool> administratorExists() async => adminExists;

  @override
  Future<void> close() async {
    await _changes.close();
  }
}

/// Remote whose uploads hang until [release] is called, emulating a Firestore
/// call stuck while a brand-new auth token propagates.
class HangingRemote extends FakeRemote {
  final Completer<void> _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<void> push(SyncOperation operation) async {
    await _gate.future;
    return super.push(operation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late FakeRemote remote;
  late SyncService sync;

  setUp(() async {
    database = await openSeededDatabase(factory: databaseFactoryFfiNoIsolate);
    remote = FakeRemote();
    sync = SyncService(database: database, remote: remote);
  });

  tearDown(() async {
    await sync.stop();
    await remote.close();
    await database.close();
  });

  Future<Map<String, Object?>> scheduleRow(String id) async {
    final rows = await database.db.query(
      'schedules',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.single;
  }

  Future<void> waitForApply() =>
      Future<void>.delayed(const Duration(milliseconds: 80));

  test('flush uploads complete rows and empties the outbox', () async {
    final schedules = ScheduleRepository(database);
    await schedules.createSchedule(
      donorId: 'user-sarah',
      title: 'Weekly pantry run',
      category: ItemCategory.food,
      description: 'Five boxes every Monday morning.',
      quantity: 5,
      unit: 'boxes',
      pickupAddress: '12 Market Street',
      recurrence: ScheduleRecurrence.weekly,
      timeMinutes: 9 * 60,
      startsOn: DateTime.now(),
      autoMatch: true,
      autoQueue: false,
    );

    expect(await sync.pendingCount(), greaterThan(0));
    final report = await sync.flush();

    expect(report.online, isTrue);
    expect(report.pushed, greaterThan(0));
    expect(report.remaining, 0);

    final scheduleOp = remote.pushed.lastWhere(
      (operation) => operation.entityType == 'schedule',
    );
    expect(scheduleOp.isDelete, isFalse);
    expect(scheduleOp.payload['title'], 'Weekly pantry run');
    expect(scheduleOp.payload['pickup_address'], '12 Market Street');
    expect(scheduleOp.payload['donor_id'], 'user-sarah');
  });

  test('a stale local row never overwrites newer backend data', () async {
    // Firestore already holds a newer copy of the seeded weekly schedule,
    // edited on another device. The freshly seeded row must lose.
    final newer = DateTime.now().add(const Duration(days: 1));
    final seeded = await scheduleRow('sch-weekly');
    remote.send(
      RemoteChange(
        entityType: 'schedule',
        entityId: 'sch-weekly',
        data: {
          ...seeded,
          'title': 'Edited elsewhere',
          'updated_at': newer.toUtc().toIso8601String(),
        },
        updatedAt: newer,
      ),
    );

    final report = await sync.flush();

    expect(report.online, isTrue);
    expect(
      remote.pushed.any(
        (operation) =>
            operation.entityType == 'schedule' &&
            operation.entityId == 'sch-weekly',
      ),
      isFalse,
    );
  });

  test('a hung upload times out and the next pass still syncs', () async {
    final hanging = HangingRemote();
    final guarded = SyncService(
      database: database,
      remote: hanging,
      remoteTimeout: const Duration(milliseconds: 120),
    );
    addTearDown(() async {
      await guarded.stop();
      await hanging.close();
    });

    final first = await guarded.flush();
    expect(first.errors, isNotEmpty);
    expect(first.remaining, greaterThan(0));

    // The stuck write eventually lands; the guard must not be left holding the
    // outbox forever.
    hanging.release();
    final second = await guarded.flush();
    expect(second.pushed, greaterThan(0));
    expect(second.remaining, 0);
  });

  test('real-time changes apply and older documents are ignored', () async {
    await sync.start();
    addTearDown(sync.stop);

    final newer = DateTime.now().add(const Duration(minutes: 5));
    remote.send(
      RemoteChange(
        entityType: 'schedule',
        entityId: 'sch-weekly',
        data: {
          'title': 'Synced from another device',
          'updated_at': newer.toIso8601String(),
        },
        updatedAt: newer,
      ),
    );
    await waitForApply();

    expect(
      (await scheduleRow('sch-weekly'))['title'],
      'Synced from another device',
    );

    final stale = DateTime.now().subtract(const Duration(days: 1));
    remote.send(
      RemoteChange(
        entityType: 'schedule',
        entityId: 'sch-weekly',
        data: {'title': 'Stale copy', 'updated_at': stale.toIso8601String()},
        updatedAt: stale,
      ),
    );
    await waitForApply();

    expect(
      (await scheduleRow('sch-weekly'))['title'],
      'Synced from another device',
    );
  });

  test('a remote profile update keeps the rows that belong to the user', () async {
    final before = await database.db.query(
      'donations',
      where: 'donor_id = ?',
      whereArgs: ['user-sarah'],
    );
    expect(before, isNotEmpty);

    final local = (await database.db.query(
      'users',
      where: 'id = ?',
      whereArgs: ['user-sarah'],
      limit: 1,
    )).single;
    final newer = DateTime.now().add(const Duration(minutes: 5));

    final changed = await database.applyRemoteRow(
      entityType: 'user',
      entityId: 'user-sarah',
      data: {
        ...local,
        'name': 'Sarah M.',
        'updated_at': newer.toIso8601String(),
      },
      updatedAt: newer,
    );
    expect(changed, isTrue);

    // The old REPLACE path deleted the user row to recreate it, and that delete
    // cascaded into the donations, matches and sessions of the same user.
    final after = await database.db.query(
      'donations',
      where: 'donor_id = ?',
      whereArgs: ['user-sarah'],
    );
    expect(after.length, before.length);
    expect((await database.db.query('users')).length, greaterThan(0));
  });

  test(
    'a pull remembers a cursor so the next pull asks only for new rows',
    () async {
      final newer = DateTime.now().add(const Duration(minutes: 5));
      remote.send(
        RemoteChange(
          entityType: 'donation',
          entityId: 'don-cursor',
          data: {'updated_at': newer.toUtc().toIso8601String()},
          updatedAt: newer,
        ),
      );

      await sync.pullAll();

      final rows = await database.db.query(
        'app_meta',
        where: 'key = ?',
        whereArgs: ['pull_since_donation'],
      );
      expect(rows, isNotEmpty);

      remote.pullSince.clear();
      await sync.pullAll();

      expect(remote.pullSince.any((since) => since != null), isTrue);
    },
  );

  test('remote deletions remove local rows and leave a tombstone', () async {
    await sync.start();
    addTearDown(sync.stop);

    final deletedAt = DateTime.now().add(const Duration(minutes: 10));
    remote.send(
      RemoteChange(
        entityType: 'schedule',
        entityId: 'sch-monthly',
        data: {'updated_at': deletedAt.toIso8601String()},
        updatedAt: deletedAt,
        deleted: true,
      ),
    );
    await waitForApply();

    final rows = await database.db.query(
      'schedules',
      where: 'id = ?',
      whereArgs: ['sch-monthly'],
    );
    expect(rows, isEmpty);

    final tombstones = await database.db.query(
      'sync_tombstones',
      where: 'entity_type = ? AND entity_id = ?',
      whereArgs: ['schedule', 'sch-monthly'],
    );
    expect(tombstones, hasLength(1));
  });

  test('writes wait in the outbox until the backend is ready', () async {
    remote.ready = false;
    final schedules = ScheduleRepository(database);
    await schedules.createSchedule(
      donorId: 'user-sarah',
      title: 'Awaiting sign-in run',
      category: ItemCategory.food,
      description: 'Queued until Firebase Auth reports a session.',
      quantity: 3,
      unit: 'boxes',
      pickupAddress: '12 Market Street',
      recurrence: ScheduleRecurrence.weekly,
      timeMinutes: 10 * 60,
      startsOn: DateTime.now(),
      autoMatch: false,
      autoQueue: false,
    );

    final blocked = await sync.flush();
    expect(blocked.online, isFalse);
    expect(blocked.pushed, 0);
    expect(blocked.remaining, greaterThan(0));
    expect(remote.pushed, isEmpty);

    remote.ready = true;
    final report = await sync.flush();
    expect(report.online, isTrue);
    expect(report.pushed, greaterThan(0));
    expect(report.remaining, 0);
  });

  test(
    'a failed upload stays queued with an error and attempt count',
    () async {
      final schedules = ScheduleRepository(database);
      await schedules.createSchedule(
        donorId: 'user-sarah',
        title: 'Offline canned goods run',
        category: ItemCategory.essentials,
        description: 'Queued while the device has no connection.',
        quantity: 4,
        unit: 'bags',
        pickupAddress: '12 Market Street',
        recurrence: ScheduleRecurrence.monthly,
        timeMinutes: 8 * 60,
        startsOn: DateTime.now(),
        autoMatch: false,
        autoQueue: false,
      );
      remote.failing = true;

      final report = await sync.flush();

      expect(report.online, isTrue);
      expect(report.pushed, 0);
      expect(report.remaining, greaterThan(0));

      final outbox = await database.db.query(
        'sync_outbox',
        where: 'synced_at IS NULL',
      );
      expect(outbox, isNotEmpty);
      expect(outbox.first['attempts'], greaterThan(0));
      expect(outbox.first['last_error'], isNotNull);
    },
  );

  test(
    'a local write is uploaded without waiting for the periodic drain',
    () async {
      await sync.start();
      addTearDown(sync.stop);
      await sync.flush();
      expect(await sync.pendingCount(), 0);
      remote.pushed.clear();

      final schedules = ScheduleRepository(database);
      await schedules.createSchedule(
        donorId: 'user-sarah',
        title: 'Auto-synced run',
        category: ItemCategory.food,
        description: 'Uploaded by the write-triggered flush.',
        quantity: 6,
        unit: 'boxes',
        pickupAddress: '12 Market Street',
        recurrence: ScheduleRecurrence.weekly,
        timeMinutes: 11 * 60,
        startsOn: DateTime.now(),
        autoMatch: false,
        autoQueue: false,
      );

      // Let the 800 ms write debounce fire.
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(
        remote.pushed.any(
          (operation) => operation.payload['title'] == 'Auto-synced run',
        ),
        isTrue,
      );
      expect(await sync.pendingCount(), 0);
    },
  );

  test('first-run seed is queued for sync without credentials', () async {
    expect(await sync.pendingCount(), greaterThan(30));

    final userRows = await database.db.query(
      'sync_outbox',
      where: "entity_type = 'user'",
    );
    expect(userRows, isNotEmpty);

    final payload = SyncOperation.fromRow(userRows.first).payload;
    expect(payload['email'], isNotNull);
    expect(payload.containsKey('password_hash'), isFalse);
    expect(payload.containsKey('password_salt'), isFalse);
    expect(payload.containsKey('recovery_answer_hash'), isFalse);
  });

  test('a synced user payload never carries credentials', () async {
    final auth = AuthRepository(database);
    await auth.login(email: 'donor@donify.org', password: 'pass123');

    final rows = await database.db.query(
      'sync_outbox',
      where: "entity_type = 'user'",
      limit: 1,
    );
    expect(rows, isNotEmpty);

    final operation = SyncOperation.fromRow(rows.first);
    expect(operation.payload['email'], 'donor@donify.org');
    expect(operation.payload.containsKey('password_hash'), isFalse);
    expect(operation.payload.containsKey('password_salt'), isFalse);
    expect(operation.payload.containsKey('recovery_answer_hash'), isFalse);
    expect(operation.payload.containsKey('recovery_answer_salt'), isFalse);
  });

  test(
    'a remote administrator hides first-run setup on a fresh device',
    () async {
      // The local mirror starts empty on a new device, but another device has
      // already claimed the workspace, so setup must not be offered again.
      final auth = AuthRepository(database, remote: remote);
      expect(await auth.hasAdministrator(), isFalse);

      remote.adminExists = true;
      expect(await auth.administratorExistsEverywhere(), isTrue);

      // An offline build with no backend keeps the normal first-run behaviour.
      final offline = AuthRepository(database);
      expect(await offline.administratorExistsEverywhere(), isFalse);

      remote.adminExists = false;
      expect(await auth.administratorExistsEverywhere(), isFalse);
    },
  );

  Future<void> insertOnlineUser({
    required String id,
    required String firebaseUid,
    required String email,
    UserRole role = UserRole.donor,
    AccountStatus status = AccountStatus.active,
  }) async {
    final now = serializeDate(DateTime.now());
    await database.db.insert('users', {
      'id': id,
      'name': 'Online user',
      'email': email,
      'password_hash': 'not-used',
      'password_salt': 'not-used',
      'password_iterations': 12000,
      'failed_attempts': 0,
      'role': role.name,
      'ngo_id': null,
      'status': status.name,
      'firebase_uid': firebaseUid,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> waitUntil(bool Function() condition) async {
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (!condition() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('a donor only pulls and watches their own profile', () async {
    await insertOnlineUser(
      id: 'online-donor',
      firebaseUid: 'uid-donor',
      email: 'online-donor@example.org',
    );
    remote.currentUid = 'uid-donor';
    remote.pullCalls.clear();

    await sync.pullAll();

    final userPull = remote.pullCalls
        .where((call) => call.entityType == 'user')
        .single;
    expect(userPull.allUsers, isFalse);
    expect(userPull.ownUserId, 'online-donor');
    // Other collections are still shared with every signed-in account.
    expect(
      remote.pullCalls.any((call) => call.entityType == 'donation'),
      isTrue,
    );

    await sync.start();
    addTearDown(sync.stop);
    expect(remote.watchAllUsers, isFalse);
    expect(remote.watchOwnUserId, 'online-donor');

    final watchesBefore = remote.watchCalls.length;
    await sync.pullAll();
    expect(remote.watchCalls.length, watchesBefore);
  });

  test(
    'an administrator pulls and watches the whole user collection',
    () async {
      await insertOnlineUser(
        id: 'online-admin',
        firebaseUid: 'uid-admin',
        email: 'online-admin@example.org',
        role: UserRole.admin,
      );
      remote.currentUid = 'uid-admin';
      remote.pullCalls.clear();

      await sync.start();
      addTearDown(sync.stop);

      final userPull = remote.pullCalls
          .where((call) => call.entityType == 'user')
          .single;
      expect(userPull.allUsers, isTrue);
      expect(remote.watchAllUsers, isTrue);
    },
  );

  test('promotion to administrator widens the listener scope', () async {
    await insertOnlineUser(
      id: 'online-admin',
      firebaseUid: 'uid-admin',
      email: 'online-admin@example.org',
    );
    remote.currentUid = 'uid-admin';
    await sync.start();
    addTearDown(sync.stop);
    expect(remote.watchAllUsers, isFalse);
    expect(remote.watchCalls, hasLength(1));

    final newer = DateTime.now().add(const Duration(minutes: 5));
    await database.db.update(
      'users',
      {
        'role': UserRole.admin.name,
        'updated_at': serializeDate(newer.subtract(const Duration(minutes: 1))),
      },
      where: 'id = ?',
      whereArgs: ['online-admin'],
    );
    final row = (await database.db.query(
      'users',
      where: 'id = ?',
      whereArgs: ['online-admin'],
      limit: 1,
    )).single;
    remote.send(
      RemoteChange(
        entityType: 'user',
        entityId: 'online-admin',
        data: {
          ...row,
          'role': UserRole.admin.name,
          'updated_at': newer.toIso8601String(),
        },
        updatedAt: newer,
      ),
    );

    await waitUntil(() => remote.watchAllUsers == true);
    expect(remote.watchAllUsers, isTrue);
    expect(remote.watchOwnUserId, 'online-admin');
    expect(remote.watchCalls, hasLength(2));
  });

  test('profile writes keep the routing directory in step', () async {
    // An active administrator is already registered on another device; only
    // the lightweight directory row is needed to reach them.
    final now = serializeDate(DateTime.now());
    await database.enqueueSync(
      entityType: 'user',
      entityId: 'directory-admin',
      operation: 'upsert',
      payload: {
        'id': 'directory-admin',
        'role': UserRole.admin.name,
        'status': AccountStatus.active.name,
        'ngo_id': null,
        'updated_at': now,
      },
    );
    expect(await database.adminUserIds(), contains('directory-admin'));

    final auth = AuthRepository(database);
    final created = await auth.register(
      name: 'New Partner',
      email: 'partner@example.org',
      password: 'pass123',
      isNgo: true,
      ngoName: 'New Partner Foundation',
    );

    final directory = (await database.db.query(
      'user_directory',
      where: 'id = ?',
      whereArgs: [created.id],
      limit: 1,
    )).single;
    expect(directory['role'], UserRole.ngoAdmin.name);
    expect(directory['status'], AccountStatus.active.name);
    expect(directory['ngo_id'], created.ngoId);
    expect(directory.keys, isNot(contains('email')));
    expect(directory.keys, isNot(contains('password_hash')));
    expect(await database.userIdsForNgo(created.ngoId!), contains(created.id));

    final queued = await database.db.query(
      'sync_outbox',
      where:
          "entity_type = 'user_directory' AND entity_id = ? "
          'AND synced_at IS NULL',
      whereArgs: [created.id],
      limit: 1,
    );
    expect(queued, hasLength(1));
    final payload = SyncOperation.fromRow(queued.single).payload;
    expect(payload['role'], UserRole.ngoAdmin.name);
    expect(payload['ngo_id'], created.ngoId);
    expect(payload.containsKey('email'), isFalse);
    expect(payload.containsKey('password_hash'), isFalse);

    final notes = await database.db.query(
      'notifications',
      where: 'user_id = ? AND title = ?',
      whereArgs: ['directory-admin', 'New NGO application'],
    );
    expect(notes, hasLength(1));
  });

  test(
    'a notification addressed to another account is not stored locally',
    () async {
      final applied = await database.applyRemoteRow(
        entityType: 'notification',
        entityId: 'note-stranger',
        data: {
          'id': 'note-stranger',
          'user_id': 'someone-else',
          'title': 'Private update',
          'body': 'Meant for another account.',
          'kind': 'system',
          'created_at': serializeDate(DateTime.now()),
          'updated_at': serializeDate(DateTime.now()),
        },
        updatedAt: DateTime.now().add(const Duration(minutes: 1)),
      );
      expect(applied, isFalse);
      final rows = await database.db.query(
        'notifications',
        where: 'id = ?',
        whereArgs: ['note-stranger'],
      );
      expect(rows, isEmpty);
    },
  );
}
