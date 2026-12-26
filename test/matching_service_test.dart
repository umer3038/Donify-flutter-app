import 'package:donify/core/enums.dart';
import 'package:donify/domain/matching/match_weights.dart';
import 'package:donify/domain/matching/matching_service.dart';
import 'package:donify/domain/models/match.dart';
import 'package:donify/domain/models/ngo.dart';
import 'package:donify/domain/models/ngo_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const service = MatchingService();

  Ngo ngo({
    required String id,
    required String name,
    VerificationStatus status = VerificationStatus.verified,
    double lat = 5.60,
    double lng = -0.18,
    bool active = true,
    ItemCategory cause = ItemCategory.food,
  }) => Ngo(
    id: id,
    name: name,
    causeCategory: cause,
    verificationStatus: status,
    description: '',
    address: 'Accra',
    contactEmail: '$id@donify.org',
    active: active,
    lat: lat,
    lng: lng,
  );

  NgoRequest request({
    required String id,
    required String ngoId,
    required String title,
    ItemCategory category = ItemCategory.food,
    int requested = 20,
    int fulfilled = 0,
    Urgency urgency = Urgency.high,
    DateTime? neededBy,
    RequestStatus status = RequestStatus.open,
  }) => NgoRequest(
    id: id,
    ngoId: ngoId,
    title: title,
    category: category,
    quantityRequested: requested,
    quantityFulfilled: fulfilled,
    unit: 'meal boxes',
    urgency: urgency,
    status: status,
    description: 'Ready-to-eat meals for the community kitchen.',
    neededBy: neededBy,
  );

  const draft = DonationDraft(
    category: ItemCategory.food,
    title: 'Packed meal boxes',
    description: 'Fresh ready-to-eat meals',
    quantity: 20,
    unit: 'meal boxes',
    lat: 5.6037,
    lng: -0.1870,
  );

  test('score is the weighted sum of the five stored factors', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          // Same coordinates, exact quantity, high urgency, no deadline.
          request: request(id: 'req-a', ngoId: 'ngo-a', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-a', name: 'Hope NGO', lat: 5.6037, lng: -0.1870),
        ),
      ],
      weights: MatchWeights.defaults,
    );

    final match = matches.single;
    expect(match.factors.distance, 1.0);
    expect(match.factors.category, 1.0);
    expect(match.factors.quantity, 1.0);
    // High urgency (0.75) with no deadline (0.4): 0.75*0.7 + 0.4*0.3.
    expect(match.factors.urgency, closeTo(0.645, 1e-9));
    // New partner: neutral reliability.
    expect(match.factors.reliability, MatchingService.neutralReliability);
    // 0.30 + 0.25 + 0.20 + 0.15*0.645 + 0.10*0.6
    expect(match.score, closeTo(0.90675, 1e-9));
    expect(match.scorePercent, 91);
    expect(match.reasons, contains('Food category match'));
    expect(match.reasons, contains('High urgency'));
  });

  test('quantity fit is best when the offer matches the remaining need', () {
    final matches = service.rank(
      donation: draft.copyWithQuantity(20),
      requests: [
        NgoRequestView(
          request: request(
            id: 'exact',
            ngoId: 'ngo-exact',
            title: 'Meal boxes',
            requested: 20,
          ),
          ngo: ngo(id: 'ngo-exact', name: 'Exact'),
        ),
      ],
    );
    final exact = matches.single.factors.quantity;

    final doubled = service
        .rank(
          donation: draft.copyWithQuantity(40),
          requests: [
            NgoRequestView(
              request: request(
                id: 'exact',
                ngoId: 'ngo-exact',
                title: 'Meal boxes',
                requested: 20,
              ),
              ngo: ngo(id: 'ngo-exact', name: 'Exact'),
            ),
          ],
        )
        .single
        .factors
        .quantity;

    final tiny = service
        .rank(
          donation: draft.copyWithQuantity(5),
          requests: [
            NgoRequestView(
              request: request(
                id: 'exact',
                ngoId: 'ngo-exact',
                title: 'Meal boxes',
                requested: 20,
              ),
              ngo: ngo(id: 'ngo-exact', name: 'Exact'),
            ),
          ],
        )
        .single
        .factors
        .quantity;

    expect(exact, 1.0);
    expect(doubled, lessThan(exact));
    expect(tiny, lessThan(exact));
  });

  test('distance factor falls to zero at the score distance', () {
    // 0.1 degrees of latitude is about 11 km, so this partner is outside the
    // hard 10 km limit and must not appear at all.
    final far = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'r', ngoId: 'far', title: 'Meal boxes'),
          ngo: ngo(id: 'far', name: 'Far', lat: 5.7037, lng: -0.1870),
        ),
      ],
    );
    expect(far, isEmpty);

    // Roughly 2 km away: the factor keeps the remaining 80%.
    final near = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'r', ngoId: 'near', title: 'Meal boxes'),
          ngo: ngo(id: 'near', name: 'Near', lat: 5.6217, lng: -0.1870),
        ),
      ],
    );
    expect(near.single.factors.distance, closeTo(0.8, 0.02));
  });

  test('filters unverified, inactive, closed, cooling-down and other category',
      () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'r1', ngoId: 'pending', title: 'Meals'),
          ngo: ngo(
            id: 'pending',
            name: 'Pending',
            status: VerificationStatus.pending,
          ),
        ),
        NgoRequestView(
          request: request(id: 'r2', ngoId: 'inactive', title: 'Meals'),
          ngo: ngo(id: 'inactive', name: 'Inactive', active: false),
        ),
        NgoRequestView(
          request: request(
            id: 'r3',
            ngoId: 'closed',
            title: 'Meals',
            status: RequestStatus.closed,
          ),
          ngo: ngo(id: 'closed', name: 'Closed'),
        ),
        NgoRequestView(
          request: request(
            id: 'r4',
            ngoId: 'fulfilled',
            title: 'Meals',
            requested: 10,
            fulfilled: 10,
          ),
          ngo: ngo(id: 'fulfilled', name: 'Fulfilled'),
        ),
        NgoRequestView(
          request: request(
            id: 'r5',
            ngoId: 'books',
            title: 'Books',
            category: ItemCategory.education,
          ),
          ngo: ngo(id: 'books', name: 'Books'),
        ),
      ],
      coolingDown: const {
        'pending': {ItemCategory.food},
        'inactive': {ItemCategory.food},
      },
    );

    expect(matches, isEmpty);
  });

  test('a different category is scored at zero when it is allowed', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(
            id: 'books',
            ngoId: 'books',
            title: 'Books',
            category: ItemCategory.education,
          ),
          ngo: ngo(id: 'books', name: 'Books'),
        ),
      ],
      requireCategory: false,
    );

    expect(matches.single.factors.category, 0);
    expect(matches.single.reasons, contains('Different category'));
  });

  test('reliability from history raises the score and is explained', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'r', ngoId: 'proven', title: 'Meal boxes'),
          ngo: ngo(id: 'proven', name: 'Proven'),
        ),
      ],
      ngoReliability: const {'proven': 0.9},
    );

    expect(matches.single.factors.reliability, 0.9);
    expect(matches.single.reasons, contains('Reliable partner'));
  });

  test('weights decide which partner ranks first', () {
    final requests = [
      NgoRequestView(
        request: request(
          id: 'critical',
          ngoId: 'critical',
          title: 'Meal boxes',
          urgency: Urgency.critical,
        ),
        ngo: ngo(id: 'critical', name: 'Critical', lat: 5.62, lng: -0.1870),
      ),
      NgoRequestView(
        request: request(
          id: 'close',
          ngoId: 'close',
          title: 'Meal boxes',
          urgency: Urgency.low,
        ),
        ngo: ngo(id: 'close', name: 'Close', lat: 5.6037, lng: -0.1870),
      ),
    ];

    final byUrgency = service.rank(
      donation: draft,
      requests: requests,
      weights: const MatchWeights(
        distance: 0,
        category: 0,
        quantity: 0,
        urgency: 1,
        reliability: 0,
      ),
    );
    expect(byUrgency.first.ngo.id, 'critical');

    final byDistance = service.rank(
      donation: draft,
      requests: requests,
      weights: const MatchWeights(
        distance: 1,
        category: 0,
        quantity: 0,
        urgency: 0,
        reliability: 0,
      ),
    );
    expect(byDistance.first.ngo.id, 'close');
  });

  test('preferred NGO wins a tie and is explained', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'a', ngoId: 'ngo-a', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-a', name: 'A', lat: 5.6037, lng: -0.1870),
        ),
        NgoRequestView(
          request: request(id: 'b', ngoId: 'ngo-b', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-b', name: 'B', lat: 5.6037, lng: -0.1870),
        ),
      ],
      preferredNgoId: 'ngo-b',
    );

    expect(matches.first.ngo.id, 'ngo-b');
    expect(matches.first.reasons, contains('Your preferred NGO'));
    expect(matches.first.score, matches.last.score);
  });

  test('score stays within 0..1 for extreme quantities', () {
    final matches = service.rank(
      donation: draft.copyWithQuantity(500),
      requests: [
        NgoRequestView(
          request: request(id: 'r', ngoId: 'ngo-a', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-a', name: 'Hope NGO'),
        ),
      ],
    );

    expect(matches.single.score, inInclusiveRange(0, 1));
    expect(matches.single.factors.quantity, 0);
  });
}

extension on DonationDraft {
  DonationDraft copyWithQuantity(int quantity) => DonationDraft(
    category: category,
    title: title,
    description: description,
    quantity: quantity,
    unit: unit,
    lat: lat,
    lng: lng,
  );
}
