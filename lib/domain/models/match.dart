import '../../core/enums.dart';
import '../../core/formatting.dart';
import 'ngo.dart';
import 'ngo_request.dart';

/// A ranked NGO request for a donation, with human-readable reasons.
class ScoredMatch {
  const ScoredMatch({
    required this.request,
    required this.ngo,
    required this.score,
    required this.reasons,
    this.distanceKm,
    this.storedId,
    this.status = MatchStatus.suggested,
    this.allocatedQuantity = 0,
  });

  final NgoRequest request;
  final Ngo ngo;
  final double score;
  final List<String> reasons;
  final double? distanceKm;
  final String? storedId;
  final MatchStatus status;
  final int allocatedQuantity;

  int get scorePercent => (score * 100).round();

  ScoredMatch copyWith({
    String? storedId,
    MatchStatus? status,
    int? allocatedQuantity,
  }) => ScoredMatch(
    request: request,
    ngo: ngo,
    score: score,
    reasons: reasons,
    distanceKm: distanceKm,
    storedId: storedId ?? this.storedId,
    status: status ?? this.status,
    allocatedQuantity: allocatedQuantity ?? this.allocatedQuantity,
  );
}

/// Persisted match suggestion row.
class StoredMatch {
  const StoredMatch({
    required this.id,
    required this.donationId,
    required this.ngoRequestId,
    required this.ngoId,
    required this.score,
    required this.reasons,
    required this.status,
    this.quantity = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String donationId;
  final String ngoRequestId;
  final String ngoId;
  final double score;
  final List<String> reasons;
  final MatchStatus status;

  /// Quantity this match reserved on the NGO request.
  final int quantity;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory StoredMatch.fromMap(Map<String, Object?> map) => StoredMatch(
    id: map['id']! as String,
    donationId: map['donation_id']! as String,
    ngoRequestId: map['ngo_request_id']! as String,
    ngoId: map['ngo_id']! as String,
    score: (map['score'] as num?)?.toDouble() ?? 0,
    reasons: ((map['reasons'] as String?) ?? '')
        .split('||')
        .where((reason) => reason.trim().isNotEmpty)
        .toList(),
    status: MatchStatus.parse(map['status'] as String?),
    quantity: (map['quantity'] as num?)?.toInt() ?? 0,
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']) ?? parseDate(map['created_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'donation_id': donationId,
    'ngo_request_id': ngoRequestId,
    'ngo_id': ngoId,
    'score': score,
    'reasons': reasons.join('||'),
    'quantity': quantity,
    'status': status.name,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt ?? createdAt),
  };
}

/// A donation that has not been persisted yet, used for live match previews.
class DonationDraft {
  const DonationDraft({
    required this.category,
    required this.title,
    required this.description,
    required this.quantity,
    required this.unit,
    this.lat,
    this.lng,
  });

  final ItemCategory category;
  final String title;
  final String description;
  final int quantity;
  final String unit;
  final double? lat;
  final double? lng;
}
