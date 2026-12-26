import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/geo.dart';
import '../models/match.dart';
import '../models/ngo_request.dart';
import 'match_weights.dart';

/// Explainable, offline NGO matching.
///
/// The score is built from five factors and the tunable weights in
/// [MatchWeights], so an administrator can change what "a good match" means
/// without a new release. Every method here is pure: the same inputs always
/// produce the same score and the same reasons.
///
/// score = w.distance*distance + w.category*category + w.quantity*quantity
///       + w.urgency*urgency + w.reliability*reliability
class MatchingService {
  const MatchingService({this.maxDistanceKm = 10, this.scoreDistanceKm = 10});

  /// Hard limit. An NGO farther away than this is never suggested.
  final double maxDistanceKm;

  /// Distance at which the distance factor reaches 0.
  final double scoreDistanceKm;

  /// Reliability used for a partner with too little history to judge.
  static const double neutralReliability = 0.6;

  /// Below this many finished donations an NGO is treated as new.
  static const int reliabilityMinSamples = 3;

  List<ScoredMatch> rank({
    required DonationDraft donation,
    required List<NgoRequestView> requests,
    String? preferredNgoId,
    double? maxDistanceKm,
    MatchWeights? weights,
    Map<String, double> ngoReliability = const {},
    Map<String, Set<ItemCategory>> coolingDown = const {},
    bool requireCategory = true,
  }) {
    final tuned = (weights ?? MatchWeightsCache.current).normalised();
    final donationTokens = _tokens('${donation.title} ${donation.description}');
    final radius = maxDistanceKm ?? this.maxDistanceKm;
    final matches = <ScoredMatch>[];

    for (final view in requests) {
      final request = view.request;
      final ngo = view.ngo;

      // Hard filters: only open requests from verified, active partners that
      // are not cooling down in this category.
      if (!request.isOpen) continue;
      if (!ngo.canReceiveDonations) continue;
      if (requireCategory && request.category != donation.category) continue;
      if (coolingDown[ngo.id]?.contains(request.category) ?? false) continue;

      final distance = distanceKm(
        fromLat: donation.lat,
        fromLng: donation.lng,
        toLat: ngo.lat,
        toLng: ngo.lng,
      );
      if (distance != null && distance > radius) continue;

      final factors = MatchFactors(
        distance: _distanceScore(distance),
        category: request.category == donation.category ? 1 : 0,
        quantity: _quantityScore(donation.quantity, request.remaining),
        urgency: _urgencyScore(request),
        reliability: (ngoReliability[ngo.id] ?? neutralReliability).clamp(
          0.0,
          1.0,
        ),
      );

      final score =
          (tuned.distance * factors.distance +
                  tuned.category * factors.category +
                  tuned.quantity * factors.quantity +
                  tuned.urgency * factors.urgency +
                  tuned.reliability * factors.reliability)
              .clamp(0.0, 1.0);

      matches.add(
        ScoredMatch(
          request: request,
          ngo: ngo,
          score: score,
          factors: factors,
          reasons: _reasons(
            donation: donation,
            request: request,
            distance: distance,
            factors: factors,
            preferred: preferredNgoId != null && request.ngoId == preferredNgoId,
            donationTokens: donationTokens,
          ),
          distanceKm: distance,
        ),
      );
    }

    matches.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      // A tie is broken by the donor's preferred partner, then by distance.
      final aPreferred = preferredNgoId != null && a.ngo.id == preferredNgoId;
      final bPreferred = preferredNgoId != null && b.ngo.id == preferredNgoId;
      if (aPreferred != bPreferred) return aPreferred ? -1 : 1;
      return (a.distanceKm ?? double.infinity).compareTo(
        b.distanceKm ?? double.infinity,
      );
    });
    return matches;
  }

  double _distanceScore(double? km) {
    if (km == null) return 0.5; // No coordinates: neutral, never a hard fail.
    return (1 - km / scoreDistanceKm).clamp(0.0, 1.0);
  }

  /// Near-exact offers score highest. A much larger or smaller offer loses
  /// points in both directions.
  double _quantityScore(int offered, int remaining) {
    if (offered <= 0 || remaining <= 0) return 0;
    final ratio = offered / remaining;
    return (1 - (1 - ratio).abs()).clamp(0.0, 1.0);
  }

  double _urgencyScore(NgoRequest request) {
    final urgency = switch (request.urgency) {
      Urgency.low => 0.25,
      Urgency.normal => 0.50,
      Urgency.high => 0.75,
      Urgency.critical => 1.0,
    };
    return (urgency * 0.7 + _deadlineScore(request.neededBy) * 0.3).clamp(
      0.0,
      1.0,
    );
  }

  double _deadlineScore(DateTime? neededBy) {
    if (neededBy == null) return 0.4;
    final days = neededBy.difference(DateTime.now()).inDays;
    if (days <= 2) return 1.0;
    if (days <= 7) return 0.75;
    if (days <= 14) return 0.5;
    if (days <= 30) return 0.25;
    return 0.1;
  }

  List<String> _reasons({
    required DonationDraft donation,
    required NgoRequest request,
    required double? distance,
    required MatchFactors factors,
    required bool preferred,
    required Set<String> donationTokens,
  }) {
    final reasons = <String>[formatDistance(distance)];
    reasons.add(
      factors.category > 0
          ? '${donation.category.label} category match'
          : 'Different category',
    );

    final remaining = request.remaining;
    if (remaining > 0) {
      if (donation.quantity >= remaining) {
        reasons.add('Fully covers the remaining need');
      } else {
        reasons.add(
          'Covers ${donation.quantity} of $remaining '
          '${request.unit} still needed',
        );
      }
    }

    if (request.urgency == Urgency.critical ||
        request.urgency == Urgency.high) {
      reasons.add('${request.urgency.label} urgency');
    }

    if (factors.reliability >= 0.8) {
      reasons.add('Reliable partner');
    }

    final requestTokens = _tokens('${request.title} ${request.description}');
    final overlap = donationTokens.intersection(requestTokens);
    if (overlap.isNotEmpty) {
      reasons.add('Same items: ${overlap.take(2).join(', ')}');
    }

    if (request.neededBy != null) {
      reasons.add('Needed by ${formatDate(request.neededBy)}');
    }
    if (preferred) reasons.add('Your preferred NGO');
    return reasons;
  }

  /// Common ways donors and NGOs name the same item. Applied to both sides
  /// before the words are compared, so "coats" finds a "jackets" request.
  static const Map<String, String> _synonyms = {
    'coat': 'jacket',
    'coats': 'jacket',
    'jackets': 'jacket',
    'jumper': 'sweater',
    'jumpers': 'sweater',
    'sweater': 'sweater',
    'sweaters': 'sweater',
    'sweatshirt': 'sweater',
    'hoodie': 'sweater',
    'hoodies': 'sweater',
    'jeans': 'pants',
    'trousers': 'pants',
    'shoes': 'footwear',
    'shoe': 'footwear',
    'sneakers': 'footwear',
    'sandals': 'footwear',
    'boots': 'footwear',
    'blankets': 'blanket',
    'quilt': 'blanket',
    'quilts': 'blanket',
    'foods': 'food',
    'foodstuff': 'food',
    'foodstuffs': 'food',
    'meal': 'food',
    'meals': 'food',
    'rice': 'food',
    'flour': 'food',
    'groceries': 'food',
    'books': 'book',
    'textbook': 'book',
    'textbooks': 'book',
    'stationery': 'school',
    'pencil': 'school',
    'pencils': 'school',
    'medicine': 'medical',
    'medicines': 'medical',
    'medication': 'medical',
    'drugs': 'medical',
    'soap': 'hygiene',
    'sanitary': 'hygiene',
    'toothbrush': 'hygiene',
    'toothpaste': 'hygiene',
  };

  Set<String> _tokens(String input) {
    const stopWords = {
      'the',
      'and',
      'for',
      'with',
      'from',
      'this',
      'that',
      'our',
      'are',
      'you',
      'your',
      'need',
      'needed',
      'will',
      'can',
      'into',
      'have',
      'has',
      'all',
      'any',
      'new',
      'good',
      'items',
      'item',
    };
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((token) => token.length > 2 && !stopWords.contains(token))
        .map(_canonical)
        .toSet();
  }

  /// Maps a word to one shared form, so plurals and synonyms compare equal.
  String _canonical(String token) {
    final mapped = _synonyms[token];
    if (mapped != null) return mapped;
    if (token.length > 3 && token.endsWith('s')) {
      final singular = token.substring(0, token.length - 1);
      return _synonyms[singular] ?? singular;
    }
    return token;
  }
}
