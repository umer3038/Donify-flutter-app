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

  bool get isConfigured => remote.isConfigured;

  Stream<int> watchPendingCount() => database.watch(pendingCount);

  Future<int> pendingCount() async {
    final rows = await database.db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_outbox WHERE synced_at IS NULL',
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
        if (ready) unawaited(_activate());
      },
      onError: (_) {
        // Config or network errors are retried by the periodic drain.
      },
    );
    _flushTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => flush(),
    );
    // Upload shortly after a local write so other devices see changes in about
    // a second instead of waiting for the next periodic drain.
    _changeSubscription = database.changes.listen((_) {
      _writeDebounce?.cancel();
      _writeDebounce = Timer(
        const Duration(milliseconds: 800),
        () {
          if (_started && remote.isReady) unawaited(flush());
        },
      );
    });
    if (remote.isReady) await _activate();
  }

  Future<void> _activate() async {
    if (!_started) return;
    await flush();
    _subscription ??= remote.watchChanges().listen(
      (change) async {
        await _apply(change);
      },
      onError: (_) {
        // A dropped listener must never affect the local workspace. The next
        // resume or manual sync reconnects.
      },
    );
    await pullAll();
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
    await _subscription?.cancel();
    _subscription = null;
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

  Future<int> pullAll() async {
    if (!remote.isReady) return 0;
    var applied = 0;
    for (final entityType in AppDatabase.syncEntityOrder) {
      try {
        final rows = await remote
            .pull(entityType: entityType)
            .timeout(remoteTimeout);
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
          if (await _apply(change)) applied++;
        }
      } catch (_) {
        // Collection may not exist yet or rules may be pending deployment.
      }
    }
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
          .fetch(
            entityType: operation.entityType,
            entityId: operation.entityId,
          )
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
      final rows = await database.db.query(
        'sync_outbox',
        where: 'synced_at IS NULL',
        orderBy: 'created_at ASC',
        limit: limit,
      );
      // ignore: avoid_print
      print('[sync] flush start rows=${rows.length}');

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
      if (_started && remote.isReady) unawaited(flush());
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
