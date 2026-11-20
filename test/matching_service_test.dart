import 'package:flutter_application_1/core/enums.dart';
import 'package:flutter_application_1/domain/matching/matching_service.dart';
import 'package:flutter_application_1/domain/models/match.dart';
import 'package:flutter_application_1/domain/models/ngo.dart';
import 'package:flutter_application_1/domain/models/ngo_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const service = MatchingService(maxDistanceKm: 25);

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

  test('ranks urgent, nearby requests above lower urgency ones', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(
            id: 'req-low',
            ngoId: 'ngo-a',
            title: 'Meal boxes',
            urgency: Urgency.low,
          ),
          ngo: ngo(id: 'ngo-a', name: 'Low Need'),
        ),
        NgoRequestView(
          request: request(
            id: 'req-critical',
            ngoId: 'ngo-b',
            title: 'Meal boxes',
            urgency: Urgency.critical,
          ),
          ngo: ngo(id: 'ngo-b', name: 'Critical Need'),
        ),
      ],
    );

    expect(matches, hasLength(2));
    expect(matches.first.ngo.id, 'ngo-b');
    expect(matches.first.reasons, contains('Critical urgency'));
    expect(matches.first.score, greaterThan(matches.last.score));
  });

  test('filters unverified, inactive, closed and far away NGOs', () {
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
          request: request(id: 'r4', ngoId: 'far', title: 'Meals'),
          ngo: ngo(id: 'far', name: 'Far', lat: 6.9, lng: -0.1),
        ),
        NgoRequestView(
          request: request(
            id: 'r6',
            ngoId: 'other-category',
            title: 'Books',
            category: ItemCategory.education,
          ),
          ngo: ngo(
            id: 'other-category',
            name: 'Books',
            cause: ItemCategory.education,
          ),
        ),
      ],
    );

    expect(matches, isEmpty);
  });

  test('preferred NGO receives a bonus and is explained', () {
    final matches = service.rank(
      donation: draft,
      requests: [
        NgoRequestView(
          request: request(id: 'req-a', ngoId: 'ngo-a', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-a', name: 'Hope NGO'),
        ),
        NgoRequestView(
          request: request(id: 'req-b', ngoId: 'ngo-b', title: 'Meal boxes'),
          ngo: ngo(id: 'ngo-b', name: 'Other NGO', lat: 5.61, lng: -0.176),
        ),
      ],
      preferredNgoId: 'ngo-b',
    );

    final preferred = matches.firstWhere((match) => match.ngo.id == 'ngo-b');
    expect(preferred.reasons, contains('Your preferred NGO'));
    expect(matches.first.ngo.id, 'ngo-b');
  });

  test('score stays within 0..1 and explains quantity coverage', () {
    final matches = service.rank(
      donation: draft.copyWithQuantity(200),
      requests: [
        NgoRequestView(
          request: request(
            id: 'req-a',
            ngoId: 'ngo-a',
            title: 'Meal boxes',
            requested: 20,
          ),
          ngo: ngo(id: 'ngo-a', name: 'Hope NGO'),
        ),
      ],
    );

    expect(matches.single.score, inInclusiveRange(0, 1));
    expect(matches.single.reasons, contains('Fully covers the remaining need'));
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
