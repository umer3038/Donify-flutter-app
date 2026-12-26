import 'dart:convert';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import 'ngo.dart';
import 'ngo_request.dart';

/// The five factors behind a match score. Each value is 0..1 and the weighted
/// sum is the score, so an administrator can audit any number the app shows.
class MatchFactors {
  const MatchFactors({
    this.distance = 0,
    this.category = 0,
    this.quantity = 0,
    this.urgency = 0,
    this.reliability = 0,
  });

  final double distance;
  final double category;
  final double quantity;
  final double urgency;
  final double reliability;

  static const MatchFactors empty = MatchFactors();

  bool get isEmpty => this == empty;

  MatchFactors copyWith({
    double? distance,
    double? category,
    double? quantity,
    double? urgency,
    double? reliability,
  }) => MatchFactors(
    distance: distance ?? this.distance,
    category: category ?? this.category,
    quantity: quantity ?? this.quantity,
    urgency: urgency ?? this.urgency,
    reliability: reliability ?? this.reliability,
  );

  Map<String, double> toMap() => {
    'distance': distance,
    'category': category,
    'quantity': quantity,
    'urgency': urgency,
    'reliability': reliability,
  };

  factory MatchFactors.fromMap(Map<String, Object?> map) {
    double read(String key) {
      final raw = map[key];
      final value = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
      if (value == null || value.isNaN || value.isInfinite) return 0;
      return value.clamp(0.0, 1.0).toDouble();
    }

    return MatchFactors(
      distance: read('distance'),
      category: read('category'),
      quantity: read('quantity'),
      urgency: read('urgency'),
      reliability: read('reliability'),
    );
  }

  /// Stored as JSON text in one column, so the breakdown survives sync.
  String toJson() => jsonEncode(toMap());

  static MatchFactors fromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MatchFactors.fromMap(decoded);
      }
    } catch (_) {
      // A broken or older value must not break the screen.
    }
    return empty;
  }

  double valueOf(String key) => switch (key) {
    'distance' => distance,
    'category' => category,
    'quantity' => quantity,
    'urgency' => urgency,
    'reliability' => reliability,
    _ => 0,
  };

  @override
  bool operator ==(Object other) =>
      other is MatchFactors &&
      other.distance == distance &&
      other.category == category &&
      other.quantity == quantity &&
      other.urgency == urgency &&
      other.reliability == reliability;

  @override
  int get hashCode =>
      Object.hash(distance, category, quantity, urgency, reliability);
}

/// A ranked NGO request for a donation, with human-readable reasons.
class ScoredMatch {
  const ScoredMatch({
    required this.request,
    required this.ngo,
    required this.score,
    required this.reasons,
    this.distanceKm,
    this.factors = MatchFactors.empty,
    this.storedId,
    this.status = MatchStatus.suggested,
    this.allocatedQuantity = 0,
  });

  final NgoRequest request;
  final Ngo ngo;
  final double score;
  final List<String> reasons;
  final double? distanceKm;
  final MatchFactors factors;
  final String? storedId;
  final MatchStatus status;
  final int allocatedQuantity;

  int get scorePercent => (score * 100).round();

  ScoredMatch copyWith({
    String? storedId,
    MatchStatus? status,
    int? allocatedQuantity,
    MatchFactors? factors,
  }) => ScoredMatch(
    request: request,
    ngo: ngo,
    score: score,
    reasons: reasons,
    distanceKm: distanceKm,
    factors: factors ?? this.factors,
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
    this.factors = MatchFactors.empty,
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
  final MatchFactors factors;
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
    factors: MatchFactors.fromJson(map['factors'] as String?),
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
    'factors': factors.toJson(),
    'quantity': quantity,
    'status': status.name,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt ?? createdAt),
  };
}

/// One row of the admin match history: a stored score with its breakdown and
/// what happened to it.
class MatchHistoryEntry {
  const MatchHistoryEntry({
    required this.id,
    required this.donationId,
    required this.donationTitle,
    required this.ngoId,
    required this.ngoName,
    required this.score,
    required this.factors,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String donationId;
  final String donationTitle;
  final String ngoId;
  final String ngoName;
  final double score;
  final MatchFactors factors;
  final MatchStatus status;
  final DateTime? createdAt;

  int get scorePercent => (score * 100).round();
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
