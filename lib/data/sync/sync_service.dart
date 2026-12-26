import 'dart:async';

import '../../core/formatting.dart';
import '../db/app_database.dart';
import 'remote_api.dart';

class SyncReport {
  const SyncReport({
    required this.online,
    required this.pushed,
    required this.remaining,
    required this.errors,
    this.pulled = 0,
  });

  final bool online;
  final int pushed;
  final int pulled;
  final int remaining;
  final List<String> errors;
}

/// Drains the local outbox into the configured backend and applies real-time
/// remote changes into SQLite.
///
/// Offline-first policy: writes always succeed locally and are queued here.
/// Failures keep the row, increment [attempts] and never block the UI.
class SyncService {
  SyncService({
    required this.database,
    required this.remote,
    this.remoteTimeout = const Duration(seconds: 20),
  });

  final AppDatabase database;
  final RemoteApi remote;

  /// How often one queued change is sent before the queue skips it.
  ///
  /// Without a cap a single row the backend keeps rejecting (for example a
  /// payload that fails the security rules) is retried first on every pass and
  /// blocks every later change.
  static const int maxPushAttempts = 5;

  /// Upper bound for a single backend call.
  ///
  /// A Firestore request made in the same instant a new Firebase session is
  /// created can wait for the auth token to propagate, and a retry loop inside
  /// the SDK can otherwise hang. Timing out keeps the outbox guard from
  /// sticking and lets the next pass retry.
  final Duration remoteTimeout;

  Timer? _flushTimer;
  Timer? _writeDebounce;
  Timer? _retryTimer;
  StreamSubscription<RemoteChange>? _subscription;
  StreamSubscription<bool>? _readySubscription;
  StreamSubscription<void>? _changeSubscription;
  bool _started = false;
  bool _flushing = false;
  bool _flushAgain = false;

  // Scope of the active real-time listener: non-administrators may only read
  // their own user profile, administrators read every profile.
  String? _scopeUid;
  String? _scopeUserDocumentId;
  bool _scopeAllUsers = false;
  Future<void> _scopeChain = Future<void>.value();

  bool get isConfigured => remote.isConfigured;

  /// Whether the backend can accept writes right now (signed in).
  bool get isReady => remote.isReady;

  /// How far back an incremental pull starts.
  ///
  /// The overlap absorbs small clock differences between devices, so a row
  /// written a little before the cursor is still downloaded.
  static const Duration pullOverlap = Duration(days: 1);

  Stream<int> watchPendingCount() => database.watch(pendingCount);

  Future<int> pendingCount() async {
    final rows = await database.db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_outbox '
      'WHERE synced_at IS NULL AND attempts < ?',
      [maxPushAttempts],
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  /// Starts the real-time listener and a periodic outbox drain.
  ///
  /// Safe to call repeatedly; it is a no-op when Firebase is not configured.
  /// When the backend needs a signed-in user, syncing begins as soon as the
  /// auth session is available.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (!remote.isConfigured) return;

    _readySubscription = remote.readyChanges.listen(
      (ready) {
        if (ready) {
          unawaited(_activate());
        } else {
          unawaited(_deactivate());
        }
      },
      onError: (_) {
        // Config or network errors are retried by the periodic drain.
      },
    );
    _flushTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_flushAndRefreshScope()),
    );
    // Upload shortly after a local write so other devices see changes in about
    // a second instead of waiting for the next periodic drain.
    _changeSubscription = database.changes.listen((_) {
      _writeDebounce?.cancel();
      _writeDebounce = Timer(const Duration(milliseconds: 800), () {
        if (_started && remote.isReady) {
          unawaited(_flushAndRefreshScope());
        }
      });
    });
    if (remote.isReady) await _activate();
  }

  Future<void> _flushAndRefreshScope() async {
    await flush();
    await _refreshListener();
  }

  Future<void> _activate() async {
    if (!_started || !remote.isReady) return;
    await flush();
    if (!_started || !remote.isReady) return;
    await _refreshListener();
    await pullAll();
  }

  /// Resolves who is signed in and what they are allowed to read.
  Future<_SyncScope> _resolveScope() async {
    final uid = remote.currentUserId;
    if (uid == null) {
      return const _SyncScope(uid: null, userDocumentId: null, allUsers: false);
    }
    final localId = await database.localUserIdForFirebaseUid(uid);
    final allUsers = await database.isAdminForFirebaseUid(uid);
    return _SyncScope(
      uid: uid,
      userDocumentId: (localId == null || localId.isEmpty) ? uid : localId,
      allUsers: allUsers,
    );
  }

  /// Re-subscribes when the signed-in account or its role changed.
  Future<void> _refreshListener() {
    final next = _scopeChain.then((_) => _refreshListenerNow());
    _scopeChain = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _refreshListenerNow() async {
    if (!_started || !remote.isReady) return;
    final scope = await _resolveScope();
    final listening =
        _subscription != null &&
        _scopeUid == scope.uid &&
        _scopeUserDocumentId == scope.userDocumentId &&
        _scopeAllUsers == scope.allUsers;
    if (listening) return;

    _scopeUid = scope.uid;
    _scopeUserDocumentId = scope.userDocumentId;
    _scopeAllUsers = scope.allUsers;
    final previous = _subscription;
    _subscription = remote
        .watchChanges(allUsers: scope.allUsers, ownUserId: scope.userDocumentId)
        .listen(
          (change) async {
            final changed = await _apply(change);
            if (!changed || change.entityType != 'user' || !_started) return;
            final isOwnProfile =
                change.entityId == _scopeUserDocumentId ||
                change.entityId == _scopeUid;
            if (isOwnProfile) {
              // Promotion or demotion changes which user profiles this account
              // may read, so rebind the listener with the new scope.
              unawaited(_refreshListener());
            }
          },
          onError: (_) {
            // A dropped listener must never affect the local workspace. The next
            // resume or manual sync reconnects.
          },
        );
    await previous?.cancel();
  }

  Future<void> _deactivate() async {
    await _subscription?.cancel();
    _subscription = null;
    _scopeUid = null;
    _scopeUserDocumentId = null;
    _scopeAllUsers = false;
  }

  Future<void> stop() async {
    _started = false;
    await _readySubscription?.cancel();
    _readySubscription = null;
    await _changeSubscription?.cancel();
    _changeSubscription = null;
    _writeDebounce?.cancel();
    _writeDebounce = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _deactivate();
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  Future<bool> _apply(RemoteChange change) async {
    try {
      return await database.applyRemoteRow(
        entityType: change.entityType,
        entityId: change.entityId,
        data: change.data,
        updatedAt: change.updatedAt,
        deleted: change.deleted,
      );
    } catch (_) {
      // Missing parent rows and transient schema mismatches are retried by the
      // next snapshot or pull. Local data is never dropped.
      return false;
    }
  }

  /// Stored per entity type, so the next pull asks only for newer rows.
  Future<DateTime?> _pullCursor(String entityType) async {
    final rows = await database.db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['pull_since_$entityType'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse('${rows.first['value'] ?? ''}');
  }

  Future<void> _savePullCursor(String entityType, DateTime at) async {
    await database.db.rawInsert(
      'INSERT OR REPLACE INTO app_meta (key, value) VALUES (?, ?)',
      ['pull_since_$entityType', serializeDate(at)],
    );
  }

  Future<int> pullAll() async {
    if (!remote.isReady) return 0;
    final scope = await _resolveScope();
    var applied = 0;
    for (final entityType in AppDatabase.syncEntityOrder) {
      try {
        final cursor = await _pullCursor(entityType);
        final rows = await remote
            .pull(
              entityType: entityType,
              since: cursor?.subtract(pullOverlap),
              allUsers: scope.allUsers,
              ownUserId: scope.userDocumentId,
            )
            .timeout(remoteTimeout);
        DateTime? newest;
        for (final row in rows) {
          final id = '${row['entity_id'] ?? row['id'] ?? ''}';
          if (id.isEmpty) continue;
          final change = RemoteChange(
            entityType: entityType,
            entityId: id,
            data: Map<String, Object?>.from(row),
            updatedAt: DateTime.tryParse(
              '${row['updated_at'] ?? row['created_at'] ?? ''}',
            )?.toLocal(),
            deleted: row['deleted_at'] != null,
          );
          final stamp = DateTime.tryParse(
            '${row['updated_at'] ?? row['created_at'] ?? ''}',
          );
          if (stamp != null && (newest == null || stamp.isAfter(newest))) {
            newest = stamp;
          }
          if (await _apply(change)) applied++;
        }
        if (newest != null) await _savePullCursor(entityType, newest);
      } catch (_) {
        // Collection may not exist yet or rules may be pending deployment.
      }
    }
    if (_started && remote.isReady) await _refreshListener();
    return applied;
  }

  DateTime? _timestampOf(Map<String, Object?> row, {DateTime? fallback}) {
    final raw = row['updated_at'] ?? row['created_at'];
    return DateTime.tryParse('${raw ?? ''}') ?? fallback;
  }

  /// True when the backend already holds a newer version of this row.
  ///
  /// Firestore writes replace the whole document, so without this check a
  /// freshly seeded database (or a stale offline device) would overwrite newer
  /// live data — for example an NGO verification performed by an administrator.
  Future<bool> _remoteSupersedes(SyncOperation operation) async {
    if (operation.isDelete) return false;
    try {
      final remoteRow = await remote
          .fetch(entityType: operation.entityType, entityId: operation.entityId)
          .timeout(remoteTimeout);
      if (remoteRow == null) return false;
      final remoteStamp = _timestampOf(remoteRow);
      if (remoteStamp == null) return false;
      final localStamp = _timestampOf(
        operation.payload,
        fallback: operation.createdAt,
      );
      if (localStamp == null) return false;
      return !localStamp.toUtc().isAfter(remoteStamp.toUtc());
    } catch (_) {
      // A failed lookup must not block the write; the outbox retries failures.
      return false;
    }
  }

  Future<void> _markSynced(String outboxId) => database.db.update(
    'sync_outbox',
    {'synced_at': serializeDate(DateTime.now()), 'last_error': null},
    where: 'id = ?',
    whereArgs: [outboxId],
  );

  Future<SyncReport> flush({int limit = 200}) async {
    if (!remote.isConfigured) {
      return SyncReport(
        online: false,
        pushed: 0,
        remaining: await pendingCount(),
        errors: const ['No backend configured — running offline.'],
      );
    }

    if (!remote.isReady) {
      return SyncReport(
        online: false,
        pushed: 0,
        remaining: await pendingCount(),
        errors: const [],
      );
    }

    // A write-triggered flush can overlap the periodic one; the second caller
    // just observes the pending count instead of racing on the same rows, and
    // schedules another pass so nothing waits for the 30-second timer.
    if (_flushing) {
      _flushAgain = true;
      return SyncReport(
        online: true,
        pushed: 0,
        remaining: await pendingCount(),
        errors: const [],
      );
    }
    _flushing = true;
    try {
      // Rows that already failed are sent last, and rows that used up their
      // attempts are left on the device instead of blocking the queue.
      final rows = await database.db.query(
        'sync_outbox',
        where: 'synced_at IS NULL AND attempts < ?',
        whereArgs: [maxPushAttempts],
        orderBy: 'attempts ASC, created_at ASC',
        limit: limit,
      );

      var pushed = 0;
      var changed = false;
      final errors = <String>[];
      for (final row in rows) {
        final operation = SyncOperation.fromRow(row);
        try {
          if (await _remoteSupersedes(operation)) {
            await _markSynced(operation.id);
            changed = true;
            continue;
          }
          await remote.push(operation).timeout(remoteTimeout);
          await _markSynced(operation.id);
          pushed++;
          changed = true;
        } catch (error) {
          final attempts = (row['attempts'] as int? ?? 0) + 1;
          await database.db.update(
            'sync_outbox',
            {'attempts': attempts, 'last_error': error.toString()},
            where: 'id = ?',
            whereArgs: [operation.id],
          );
          errors.add('${operation.entityType}: $error');
          if (errors.length >= 3) break;
        }
      }

      // Only signal when the outbox actually changed; notifying on a no-op
      // would re-trigger the write subscription in a loop.
      if (changed) database.notifyChanged();
      // A freshly created Firebase session can reject the very first writes
      // until its token propagates. Retry quickly instead of waiting for the
      // 30-second safety net.
      if (errors.isNotEmpty) _scheduleRetry();
      return SyncReport(
        online: true,
        pushed: pushed,
        remaining: await pendingCount(),
        errors: errors,
      );
    } finally {
      _flushing = false;
      if (_flushAgain) {
        _flushAgain = false;
        unawaited(flush());
      }
    }
  }

  void _scheduleRetry() {
    if (!_started) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 4), () {
      if (_started && remote.isReady) unawaited(_flushAndRefreshScope());
    });
  }

  /// Manual "sync now" used by the admin panel.
  Future<SyncReport> syncNow() async {
    final report = await flush();
    if (!report.online) return report;
    final pulled = await pullAll();
    return SyncReport(
      online: true,
      pushed: report.pushed,
      pulled: pulled,
      remaining: await pendingCount(),
      errors: report.errors,
    );
  }
}

class _SyncScope {
  const _SyncScope({
    required this.uid,
    required this.userDocumentId,
    required this.allUsers,
  });

  final String? uid;
  final String? userDocumentId;
  final bool allUsers;
}
