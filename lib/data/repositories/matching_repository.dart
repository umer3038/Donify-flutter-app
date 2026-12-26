import 'package:sqflite_common/sqlite_api.dart';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../domain/matching/match_weights.dart';
import '../../domain/models/match.dart';
import '../db/app_database.dart';

/// Reads the shared weights for matching. A missing row means "use the
/// defaults", so a new workspace scores donations before an administrator
/// touches anything.
Future<MatchWeights> loadMatchWeights(AppDatabase database) async {
  final rows = await database.db.query(
    'matching_config',
    where: 'id = ?',
    whereArgs: [MatchWeights.configId],
    limit: 1,
  );
  final weights = rows.isEmpty
      ? MatchWeights.defaults
      : MatchWeights.fromMap(rows.first);
  MatchWeightsCache.set(weights);
  return weights;
}

/// Completion rate per NGO, used by the reliability factor.
///
/// Partners with fewer than [MatchingService.reliabilityMinSamples] finished
/// donations get the neutral value, so a new partner is not punished.
Future<Map<String, double>> ngoReliabilityScores(AppDatabase database) async {
  final rows = await database.db.rawQuery(
    'SELECT assigned_ngo_id AS ngo_id, COUNT(*) AS total, '
    "SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS completed "
    'FROM donations WHERE assigned_ngo_id IS NOT NULL '
    'GROUP BY assigned_ngo_id',
  );
  final scores = <String, double>{};
  for (final row in rows) {
    final ngoId = row['ngo_id'] as String?;
    if (ngoId == null) continue;
    final total = (row['total'] as num?)?.toInt() ?? 0;
    final completed = (row['completed'] as num?)?.toInt() ?? 0;
    if (total < 3) continue; // Neutral for a new partner.
    scores[ngoId] = (completed / total).clamp(0.0, 1.0);
  }
  return scores;
}

class MatchingRepository {
  MatchingRepository(this._database);

  final AppDatabase _database;

  Future<MatchWeights> weights() => loadMatchWeights(_database);

  Stream<MatchWeights> watchWeights() => _database.watch(weights);

  /// Stores the weights once for the whole workspace. The row is queued for
  /// sync, so every phone scores with the same numbers.
  Future<void> saveWeights(MatchWeights weights, {String? actorId}) async {
    final tuned = weights.normalised();
    final row = <String, Object?>{
      ...tuned.toMap(),
      'updated_at': serializeDate(DateTime.now()),
    };
    await _database.db.insert(
      'matching_config',
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _database.enqueueRow(
      entityType: 'matching_config',
      table: 'matching_config',
      id: MatchWeights.configId,
    );
    await _database.recordAudit(
      action: 'matching.weights_updated',
      entityType: 'matching_config',
      entityId: MatchWeights.configId,
      details:
          'Distance ${_pct(tuned.distance)}, category ${_pct(tuned.category)}, '
          'quantity ${_pct(tuned.quantity)}, urgency ${_pct(tuned.urgency)}, '
          'reliability ${_pct(tuned.reliability)}',
      actorId: actorId,
    );
    MatchWeightsCache.set(tuned);
    _database.notifyChanged();
  }

  /// Newest stored matches with the donation and partner names, for auditing.
  Future<List<MatchHistoryEntry>> history({int limit = 50}) async {
    final rows = await _database.db.rawQuery(
      'SELECT m.id, m.donation_id, m.ngo_id, m.score, m.factors, m.status, '
      'm.created_at, d.title AS donation_title, n.name AS ngo_name '
      'FROM matches m '
      'LEFT JOIN donations d ON d.id = m.donation_id '
      'LEFT JOIN ngos n ON n.id = m.ngo_id '
      'ORDER BY m.created_at DESC LIMIT ?',
      [limit],
    );
    return [
      for (final row in rows)
        MatchHistoryEntry(
          id: row['id']! as String,
          donationId: (row['donation_id'] as String?) ?? '',
          donationTitle: (row['donation_title'] as String?) ?? 'Donation',
          ngoId: (row['ngo_id'] as String?) ?? '',
          ngoName: (row['ngo_name'] as String?) ?? 'NGO',
          score: (row['score'] as num?)?.toDouble() ?? 0,
          factors: MatchFactors.fromJson(row['factors'] as String?),
          status: MatchStatus.parse(row['status'] as String?),
          createdAt: parseDate(row['created_at']),
        ),
    ];
  }

  static String _pct(double value) => '${(value * 100).round()}%';
}
