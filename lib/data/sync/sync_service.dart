import '../../core/formatting.dart';
import '../db/app_database.dart';
import 'remote_api.dart';

class SyncReport {
  const SyncReport({
    required this.online,
    required this.pushed,
    required this.remaining,
    required this.errors,
  });

  final bool online;
  final int pushed;
  final int remaining;
  final List<String> errors;
}

/// Drains the local outbox into a future backend.
///
/// Offline-first policy: writes always succeed locally and are queued here.
/// Failures keep the row, increment [attempts] and never block the UI.
class SyncService {
  SyncService({required this.database, required this.remote});

  final AppDatabase database;
  final RemoteApi remote;

  bool get isConfigured => remote.isConfigured;

  Stream<int> watchPendingCount() => database.watch(pendingCount);

  Future<int> pendingCount() async {
    final rows = await database.db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_outbox WHERE synced_at IS NULL',
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  Future<SyncReport> flush() async {
    if (!remote.isConfigured) {
      return SyncReport(
        online: false,
        pushed: 0,
        remaining: await pendingCount(),
        errors: const ['No backend configured — running offline.'],
      );
    }

    final rows = await database.db.query(
      'sync_outbox',
      where: 'synced_at IS NULL',
      orderBy: 'created_at ASC',
      limit: 200,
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

    database.notifyChanged();
    return SyncReport(
      online: true,
      pushed: pushed,
      remaining: await pendingCount(),
      errors: errors,
    );
  }
}
