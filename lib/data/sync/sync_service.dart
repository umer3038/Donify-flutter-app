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
  SyncService({required this.database, required this.remote});

  final AppDatabase database;
  final RemoteApi remote;

  Timer? _flushTimer;
  Timer? _writeDebounce;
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
        final rows = await remote.pull(entityType: entityType);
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

      var pushed = 0;
      final errors = <String>[];
      for (final row in rows) {
        final operation = SyncOperation.fromRow(row);
        try {
          await remote.push(operation);
          await database.db.update(
            'sync_outbox',
            {'synced_at': serializeDate(DateTime.now()), 'last_error': null},
            where: 'id = ?',
            whereArgs: [operation.id],
          );
          pushed++;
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

      // Only signal when the pending count actually changed; notifying on a
      // no-op would re-trigger the write subscription in a loop.
      if (pushed > 0) database.notifyChanged();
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
