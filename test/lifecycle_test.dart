import 'package:donify/core/app_exception.dart';
import 'package:donify/core/enums.dart';
import 'package:donify/core/formatting.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/donation_repository.dart';
import 'package:donify/data/repositories/notification_repository.dart';
import 'package:donify/domain/matching/matching_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

/// Small stand-in for a `data:` URI photo.
const samplePhoto = 'data:image/png;base64,AAAA';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late DonationRepository donations;
  late NotificationRepository notifications;

  setUp(() async {
    database = await openSeededDatabase(factory: databaseFactoryFfiNoIsolate);
    donations = DonationRepository(database, const MatchingService());
    notifications = NotificationRepository(database);
  });

  tearDown(() => database.close());

  Future<Map<String, Object?>> requestRow(String id) async {
    final rows = await database.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.single;
  }

  test('seeded handoff is awaiting pickup with an accepted match', () async {
    final view = await donations.donationView('don-food-active');
    expect(view, isNotNull);
    expect(view!.donation.status, DonationStatus.awaitingPickup);
    expect(view.donation.assignedNgoId, 'ngo-hope');
    expect(view.donation.handoffExpiresAt, isNotNull);
    expect(view.ngoName, 'Hope NGO');
    expect(view.requestTitle, isNotNull);

    final matches = await donations.matchesFor('don-food-active');
    expect(
      matches.any((match) => match.status == MatchStatus.accepted),
      isTrue,
    );
  });

  test('expired handoff releases reserved quantity and requeues', () async {
    final before = await requestRow('req-food');
    expect((before['quantity_fulfilled'] as num).toInt(), 28);

    final expired = await donations.expireStaleHandoffs(
      now: DateTime.now().add(const Duration(hours: 3)),
    );
    expect(expired, 1);

    final donation = await donations.findDonation('don-food-active');
    expect(donation!.status, DonationStatus.queued);
    expect(donation.assignedNgoId, isNull);
    expect(donation.requestId, isNull);
    expect(donation.handoffExpiresAt, isNull);

    final after = await requestRow('req-food');
    expect((after['quantity_fulfilled'] as num).toInt(), 8);
    expect(after['status'], RequestStatus.partiallyFulfilled.name);

    final matches = await donations.matchesFor('don-food-active');
    expect(
      matches.every((match) => match.status == MatchStatus.dismissed),
      isTrue,
    );

    final donorItems = await notifications.listForUser('user-sarah');
    expect(
      donorItems.any((item) => item.title == 'Handoff window expired'),
      isTrue,
    );
    final ngoItems = await notifications.listForUser('user-grace');
    expect(
      ngoItems.any((item) => item.title == 'Handoff not completed'),
      isTrue,
    );
  });

  test(
    'starting a drop-off after the window expired requeues instead',
    () async {
      await database.db.update(
        'donations',
        {
          'handoff_expires_at': serializeDate(
            DateTime.now().subtract(const Duration(minutes: 5)),
          ),
        },
        where: 'id = ?',
        whereArgs: ['don-food-active'],
      );

      await expectLater(
        donations.markInTransit(
          donationId: 'don-food-active',
          actorId: 'user-sarah',
          photo: samplePhoto,
        ),
        throwsA(isA<AppException>()),
      );

      final donation = await donations.findDonation('don-food-active');
      expect(donation!.status, DonationStatus.queued);
      expect(donation.requestId, isNull);
      expect((await requestRow('req-food'))['quantity_fulfilled'], 8);
    },
  );

  test(
    'donor and NGO close the lifecycle from drop-off to completed',
    () async {
      await donations.markInTransit(
        donationId: 'don-food-active',
        actorId: 'user-sarah',
        photo: samplePhoto,
      );
      var donation = await donations.findDonation('don-food-active');
      expect(donation!.status, DonationStatus.inTransit);
      expect(donation.hasPickupPhoto, isTrue);
      expect(
        (await notifications.listForUser('user-grace'))
            .any((item) => item.title == 'Donation on the way'),
        isTrue,
      );

      await donations.confirmReceipt(
        donationId: 'don-food-active',
        actorId: 'user-grace',
        byNgo: true,
        proofPhoto: samplePhoto,
      );
      donation = await donations.findDonation('don-food-active');
      expect(donation!.status, DonationStatus.received);
      expect(donation.handoffExpiresAt, isNull);
      expect(donation.hasReceivedPhoto, isTrue);

      await donations.completeDonation(
        donationId: 'don-food-active',
        actorId: 'user-grace',
      );
      donation = await donations.findDonation('don-food-active');
      expect(donation!.status, DonationStatus.completed);
      expect((await requestRow('req-food'))['quantity_fulfilled'], 28);

      await expectLater(
        donations.cancelDonation(
          donationId: 'don-food-active',
          actorId: 'user-sarah',
          reason: 'No longer needed',
        ),
        throwsA(isA<AppException>()),
      );
    },
  );

  test('a handoff needs photos from the donor and the NGO', () async {
    await expectLater(
      donations.markInTransit(
        donationId: 'don-food-active',
        actorId: 'user-sarah',
      ),
      throwsA(isA<AppException>()),
    );

    await donations.markInTransit(
      donationId: 'don-food-active',
      actorId: 'user-sarah',
      photo: samplePhoto,
    );
    await expectLater(
      donations.confirmReceipt(
        donationId: 'don-food-active',
        actorId: 'user-grace',
        byNgo: true,
      ),
      throwsA(isA<AppException>()),
    );

    await donations.confirmReceipt(
      donationId: 'don-food-active',
      actorId: 'user-grace',
      byNgo: true,
      proofPhoto: samplePhoto,
    );
    await database.db.update(
      'donations',
      {'pickup_photo': null},
      where: 'id = ?',
      whereArgs: ['don-food-active'],
    );
    await expectLater(
      donations.completeDonation(
        donationId: 'don-food-active',
        actorId: 'user-grace',
      ),
      throwsA(isA<AppException>()),
    );
  });

  test('cancelling an active handoff releases the NGO commitment', () async {
    await donations.cancelDonation(
      donationId: 'don-food-active',
      actorId: 'user-sarah',
      reason: 'Pickup time no longer works',
    );

    final donation = await donations.findDonation('don-food-active');
    expect(donation!.status, DonationStatus.cancelled);
    expect((await requestRow('req-food'))['quantity_fulfilled'], 8);
    expect(
      (await requestRow('req-food'))['status'],
      RequestStatus.partiallyFulfilled.name,
    );
    expect(
      (await notifications.listForUser('user-sarah'))
          .any((item) => item.title == 'Donation cancelled'),
      isTrue,
    );

    expect(
      await donations.expireStaleHandoffs(
        now: DateTime.now().add(const Duration(hours: 5)),
      ),
      0,
    );
  });

  test(
    'accepting a suggestion reserves quantity and opens a handoff',
    () async {
      final created = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Warm coats',
        category: ItemCategory.clothing,
        description: 'Three clean adult coats.',
        quantity: 3,
        unit: 'jackets',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );

      final matches = await donations.matchesFor(created.id);
      final target = matches.where(
        (match) => match.request.id == 'req-jackets',
      );
      expect(target, isNotEmpty);
      final storedId = target.first.storedId;
      expect(storedId, isNotNull);

      await donations.acceptMatch(
        donationId: created.id,
        matchId: storedId!,
        actorId: 'user-sarah',
      );

      final accepted = await donations.findDonation(created.id);
      expect(accepted!.status, DonationStatus.awaitingPickup);
      expect(accepted.assignedNgoId, 'ngo-warm');
      expect(accepted.requestId, 'req-jackets');
      expect(accepted.handoffExpiresAt, isNotNull);
      expect(accepted.handoffExpiresAt!.isAfter(DateTime.now()), isTrue);
      expect((await requestRow('req-jackets'))['quantity_fulfilled'], 7);
    },
  );

  test('notifications can be marked read individually and in bulk', () async {
    expect(await notifications.unreadCount('user-sarah'), 1);

    final items = await notifications.listForUser('user-sarah');
    final handoff = items.firstWhere(
      (item) => item.title == 'Handoff window open',
    );
    await notifications.markRead(handoff.id);
    expect(await notifications.unreadCount('user-sarah'), 0);

    await database.addNotification(
      userId: 'user-sarah',
      title: 'Fresh update',
      body: 'A new notification arrived.',
    );
    expect(await notifications.unreadCount('user-sarah'), 1);

    await notifications.markAllRead('user-sarah');
    expect(await notifications.unreadCount('user-sarah'), 0);
  });

  test('a suspended NGO cannot be assigned new donations', () async {
    final created = await donations.createDonation(
      donorId: 'user-sarah',
      title: 'Warm coats',
      category: ItemCategory.clothing,
      description: 'Three clean adult coats.',
      quantity: 3,
      unit: 'jackets',
      pickupAddress: '12 Green Street, Downtown',
      lat: 5.6037,
      lng: -0.1870,
    );

    await database.db.update(
      'ngos',
      {'active': 0},
      where: 'id = ?',
      whereArgs: ['ngo-warm'],
    );

    final matches = await donations.matchesFor(created.id);
    final warm = matches.where((match) => match.ngo.id == 'ngo-warm').toList();
    expect(warm, isNotEmpty);
    await expectLater(
      donations.acceptMatch(
        donationId: created.id,
        matchId: warm.first.storedId!,
        actorId: 'user-sarah',
      ),
      throwsA(isA<AppException>()),
    );
  });
}
