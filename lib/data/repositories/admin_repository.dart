import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../domain/models/metrics.dart';
import '../../domain/models/user.dart';
import '../db/app_database.dart';

class AdminRepository {
  AdminRepository(this._db);

  final AppDatabase _db;

  Stream<AdminMetrics> watchMetrics() => _db.watch(metrics);

  Future<AdminMetrics> metrics() async {
    final userRows = await _db.db.rawQuery(
      'SELECT role, COUNT(*) AS count FROM users GROUP BY role',
    );
    final usersByRole = {
      for (final row in userRows)
        (row['role'] as String): (row['count'] as num).toInt(),
    };

    final ngoRows = await _db.db.rawQuery(
      'SELECT verification_status, COUNT(*) AS count, '
      'SUM(active) AS active_count FROM ngos GROUP BY verification_status',
    );
    var verifiedNgos = 0;
    var pendingNgos = 0;
    for (final row in ngoRows) {
      final status = VerificationStatus.parse(
        row['verification_status'] as String?,
      );
      final count = (row['count'] as num).toInt();
      if (status == VerificationStatus.verified) verifiedNgos += count;
      if (status == VerificationStatus.pending) pendingNgos += count;
    }

    final donationRows = await _db.db.rawQuery(
      'SELECT status, COUNT(*) AS count FROM donations GROUP BY status',
    );
    final donationsByStatus = {
      for (final row in donationRows)
        (row['status'] as String): (row['count'] as num).toInt(),
    };

    final categoryRows = await _db.db.rawQuery(
      'SELECT category, COUNT(*) AS count FROM donations GROUP BY category',
    );
    final byCategory = {
      for (final row in categoryRows)
        ItemCategory.parse(row['category'] as String?).label: (row['count'] as num)
            .toInt(),
    };

    final requestTotals = await _db.db.rawQuery(
      'SELECT COALESCE(SUM(quantity_requested), 0) AS requested, '
      'COALESCE(SUM(quantity_fulfilled), 0) AS fulfilled FROM ngo_requests',
    );
    final requested =
        (requestTotals.first['requested'] as num?)?.toInt() ?? 0;
    final fulfilled =
        (requestTotals.first['fulfilled'] as num?)?.toInt() ?? 0;

    final matchAverage = await _db.db.rawQuery(
      "SELECT AVG(score) AS average FROM matches WHERE status != 'dismissed'",
    );

    final openDonations =
        (donationsByStatus[DonationStatus.draft.name] ?? 0) +
        (donationsByStatus[DonationStatus.queued.name] ?? 0) +
        (donationsByStatus[DonationStatus.matched.name] ?? 0) +
        (donationsByStatus[DonationStatus.awaitingPickup.name] ?? 0) +
        (donationsByStatus[DonationStatus.inTransit.name] ?? 0) +
        (donationsByStatus[DonationStatus.received.name] ?? 0);

    return AdminMetrics(
      totalUsers: usersByRole.values.fold(0, (sum, value) => sum + value),
      donors: usersByRole[UserRole.donor.name] ?? 0,
      ngoAdmins: usersByRole[UserRole.ngoAdmin.name] ?? 0,
      verifiedNgos: verifiedNgos,
      pendingNgos: pendingNgos,
      openRequests: await _count(
        'ngo_requests',
        where: "status IN ('open', 'partiallyFulfilled')",
      ),
      totalDonations: donationsByStatus.values.fold(
        0,
        (sum, value) => sum + value,
      ),
      openDonations: openDonations,
      completedDonations:
          donationsByStatus[DonationStatus.completed.name] ?? 0,
      cancelledDonations:
          (donationsByStatus[DonationStatus.cancelled.name] ?? 0) +
          (donationsByStatus[DonationStatus.expired.name] ?? 0),
      activeSchedules: await _count(
        'schedules',
        where: "status = 'active'",
      ),
      enabledAutoRules: await _count(
        'auto_rules',
        where: 'enabled = 1',
      ),
      totalRequestedItems: requested,
      totalFulfilledItems: fulfilled,
      averageMatchScore:
          (matchAverage.first['average'] as num?)?.toDouble() ?? 0,
      byCategory: byCategory,
      pendingSyncChanges: await _count(
        'sync_outbox',
        where: 'synced_at IS NULL',
      ),
    );
  }

  Future<int> _count(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    final rows = await _db.db.rawQuery(
      'SELECT COUNT(*) AS count FROM $table'
      '${where == null ? '' : ' WHERE $where'}',
      whereArgs,
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  // ------------------------------------------------------------- Data summary
  /// Counts for every synced collection plus the pending upload queue.
  ///
  /// The admin data screen uses this to show at a glance that the local mirror
  /// and the shared backend contain the same workspace.
  Stream<Map<String, int>> watchCollectionCounts() =>
      _db.watch(collectionCounts);

  Future<Map<String, int>> collectionCounts() async {
    const tables = <String>[
      'users',
      'ngos',
      'ngo_requests',
      'donations',
      'schedules',
      'auto_rules',
      'matches',
      'notifications',
      'audit_logs',
      'ngo_category_cooldowns',
    ];
    final counts = <String, int>{};
    for (final table in tables) {
      counts[table] = await _count(table);
    }
    counts['sync_outbox'] = await _count(
      'sync_outbox',
      where: 'synced_at IS NULL',
    );
    return counts;
  }

  // ------------------------------------------------------------------ Users
  Stream<List<AppUser>> watchUsers() => _db.watch(listUsers);

  Future<List<AppUser>> listUsers() async {
    final rows = await _db.db.query(
      'users',
      orderBy:
          "CASE role WHEN 'admin' THEN 0 WHEN 'ngoAdmin' THEN 1 ELSE 2 END, "
          'name COLLATE NOCASE',
    );
    return rows.map(AppUser.fromMap).toList();
  }

  Stream<Map<String, int>> watchDonationCountsByUser() =>
      _db.watch(donationCountsByUser);

  Future<Map<String, int>> donationCountsByUser() async {
    final rows = await _db.db.rawQuery(
      'SELECT donor_id, COUNT(*) AS count FROM donations GROUP BY donor_id',
    );
    return {
      for (final row in rows)
        (row['donor_id'] as String): (row['count'] as num).toInt(),
    };
  }

  Future<void> setRole({
    required String userId,
    required UserRole role,
    String? ngoId,
    String? actorId,
  }) async {
    final values = <String, Object?>{
      'role': role.name,
      'updated_at': serializeDate(DateTime.now()),
    };
    if (role == UserRole.ngoAdmin) {
      if (ngoId != null) values['ngo_id'] = ngoId;
    } else {
      values['ngo_id'] = null;
    }
    await _db.db.update(
      'users',
      values,
      where: 'id = ?',
      whereArgs: [userId],
    );
    final updatedRows = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (updatedRows.isNotEmpty) {
      await _db.enqueueSync(
        entityType: 'user',
        entityId: userId,
        operation: 'upsert',
        payload: AppUser.fromMap(updatedRows.first).toSyncMap(),
      );
    }
    await _db.recordAudit(
      actorId: actorId,
      action: 'user.role_changed',
      entityType: 'user',
      entityId: userId,
      details: 'Role changed to ${role.label}.',
    );
    _db.notifyChanged();
  }

  Future<void> setStatus({
    required String userId,
    required AccountStatus status,
    String? actorId,
  }) async {
    await _db.db.update(
      'users',
      {
        'status': status.name,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    final updatedRows = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (updatedRows.isNotEmpty) {
      await _db.enqueueSync(
        entityType: 'user',
        entityId: userId,
        operation: 'upsert',
        payload: AppUser.fromMap(updatedRows.first).toSyncMap(),
      );
    }
    await _db.recordAudit(
      actorId: actorId,
      action: 'user.${status.name}',
      entityType: 'user',
      entityId: userId,
    );
    if (status == AccountStatus.suspended) {
      await _db.db.delete(
        'sessions',
        where: 'user_id = ?',
        whereArgs: [userId],
      );
    }
    _db.notifyChanged();
  }

  // ------------------------------------------------------------ Audit trail
  Stream<List<AuditEntry>> watchAudit({int limit = 40}) =>
      _db.watch(() => listAudit(limit: limit));

  Future<List<AuditEntry>> listAudit({int limit = 40}) async {
    final rows = await _db.db.rawQuery(
      '''
      SELECT a.*, u.name AS actor_name
      FROM audit_logs a
      LEFT JOIN users u ON u.id = a.actor_id
      ORDER BY a.created_at DESC
      LIMIT ?
      ''',
      [limit],
    );
    return [
      for (final row in rows)
        AuditEntry(
          id: row['id']! as String,
          actorId: row['actor_id'] as String?,
          actorName: row['actor_name'] as String?,
          action: row['action']! as String,
          entityType: row['entity_type']! as String,
          entityId: row['entity_id']! as String,
          details: (row['details'] as String?) ?? '',
          createdAt: parseDate(row['created_at']),
        ),
    ];
  }
}
