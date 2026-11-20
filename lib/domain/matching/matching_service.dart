import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/geo.dart';
import '../models/match.dart';
import '../models/ngo_request.dart';

/// Explainable, offline NGO matching.
///
/// Deliberately deterministic so the donor can see exactly why a request was
/// surfaced. The same [rank] signature can later be backed by a remote
/// model/service without changing the UI.
class MatchingService {
  const MatchingService({this.maxDistanceKm = 25});

  final double maxDistanceKm;

  List<ScoredMatch> rank({
    required DonationDraft donation,
    required List<NgoRequestView> requests,
    String? preferredNgoId,
    double? maxDistanceKm,
  }) {
    final donationTokens = _tokens('${donation.title} ${donation.description}');
    final matches = <ScoredMatch>[];
    final radius = maxDistanceKm ?? this.maxDistanceKm;

    for (final view in requests) {
      final request = view.request;
      final ngo = view.ngo;

      if (!request.isOpen) continue;
      if (!ngo.canReceiveDonations) continue;
      if (request.category != donation.category) continue;

      final distance = distanceKm(
        fromLat: donation.lat,
        fromLng: donation.lng,
        toLat: ngo.lat,
        toLng: ngo.lng,
      );
      if (distance != null && distance > radius) continue;

      final reasons = <String>[];

      // Category is a hard filter, so it contributes a fixed 30 points.
      var score = 0.30;
      reasons.add('${donation.category.label} category match');

      final urgencyPoints = switch (request.urgency) {
        Urgency.critical => 0.20,
        Urgency.high => 0.15,
        Urgency.normal => 0.08,
        Urgency.low => 0.03,
      };
      score += urgencyPoints;
      if (request.urgency == Urgency.critical ||
          request.urgency == Urgency.high) {
        reasons.add('${request.urgency.label} urgency');
      }

      final remaining = request.remaining;
      if (remaining > 0) {
        final coverage = (donation.quantity / remaining).clamp(0.0, 1.0);
        score += coverage * 0.15;
        if (coverage >= 1) {
          reasons.add('Fully covers the remaining need');
        } else {
          reasons.add(
            'Covers ${donation.quantity} of $remaining '
            '${request.unit} still needed',
          );
        }
      }

      if (distance != null) {
        final closeness = (1 - distance / radius).clamp(0.0, 1.0);
        score += closeness * 0.15;
        reasons.add(formatDistance(distance));
      } else {
        score += 0.075;
      }

      final requestTokens = _tokens(
        '${request.title} ${request.description}',
      );
      final overlap = donationTokens.intersection(requestTokens);
      if (requestTokens.isNotEmpty && donationTokens.isNotEmpty) {
        score += (overlap.length / donationTokens.length).clamp(0.0, 1.0) * 0.15;
      }
      if (overlap.isNotEmpty) {
        final shared = overlap.take(2).join(', ');
        reasons.add('Matches "$shared"');
      }

      final deadlinePoints = _deadlinePoints(request.neededBy);
      score += deadlinePoints;
      if (request.neededBy != null) {
        reasons.add('Needed by ${formatDate(request.neededBy)}');
      }

      if (preferredNgoId != null && request.ngoId == preferredNgoId) {
        score += 0.05;
        reasons.add('Your preferred NGO');
      }

      matches.add(
        ScoredMatch(
          request: request,
          ngo: ngo,
          score: score.clamp(0.0, 1.0),
          reasons: reasons,
          distanceKm: distance,
        ),
      );
    }

    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches;
  }

  double _deadlinePoints(DateTime? neededBy) {
    if (neededBy == null) return 0.02;
    final days = neededBy.difference(DateTime.now()).inDays;
    if (days <= 3) return 0.05;
    if (days <= 7) return 0.03;
    if (days <= 14) return 0.02;
    return 0.01;
  }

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
        .toSet();
  }
}
