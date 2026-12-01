import '../../core/formatting.dart';
import '../../domain/models/app_notification.dart';
import '../db/app_database.dart';

class NotificationRepository {
  NotificationRepository(this._db);

  final AppDatabase _db;

  Stream<List<AppNotification>> watchForUser(String userId) =>
      _db.watch(() => listForUser(userId));

  Future<List<AppNotification>> listForUser(
    String userId, {
    int limit = 100,
  }) async {
    final rows = await _db.db.query(
      'notifications',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(AppNotification.fromMap).toList();
  }

  Stream<int> watchUnreadCount(String userId) =>
      _db.watch(() => unreadCount(userId));

  Future<int> unreadCount(String userId) async {
    final rows = await _db.db.rawQuery(
      'SELECT COUNT(*) AS count FROM notifications '
      'WHERE user_id = ? AND read_at IS NULL',
      [userId],
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  Future<void> markRead(String notificationId) async {
    await _db.db.update(
      'notifications',
      {
        'read_at': serializeDate(DateTime.now()),
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ? AND read_at IS NULL',
      whereArgs: [notificationId],
    );
    await _db.enqueueRow(
      entityType: 'notification',
      table: 'notifications',
      id: notificationId,
    );
    _db.notifyChanged();
  }

  Future<void> markAllRead(String userId) async {
    final rows = await _db.db.query(
      'notifications',
      columns: ['id'],
      where: 'user_id = ? AND read_at IS NULL',
      whereArgs: [userId],
    );
    final now = serializeDate(DateTime.now());
    await _db.db.update(
      'notifications',
      {'read_at': now, 'updated_at': now},
      where: 'user_id = ? AND read_at IS NULL',
      whereArgs: [userId],
    );
    for (final row in rows) {
      await _db.enqueueRow(
        entityType: 'notification',
        table: 'notifications',
        id: row['id']! as String,
      );
    }
    _db.notifyChanged();
  }

  Future<void> clearForUser(String userId) async {
    final rows = await _db.db.query(
      'notifications',
      columns: ['id'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    await _db.db.delete(
      'notifications',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    for (final row in rows) {
      await _db.enqueueDelete(
        entityType: 'notification',
        entityId: row['id']! as String,
      );
    }
    _db.notifyChanged();
  }
}
