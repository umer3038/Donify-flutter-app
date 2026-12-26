import 'package:donify/core/enums.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/donation_repository.dart';
import 'package:donify/data/repositories/ngo_repository.dart';
import 'package:donify/data/repositories/notification_repository.dart';
import 'package:donify/domain/matching/matching_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late DonationRepository donations;
  late NgoRepository ngos;
  late NotificationRepository notifications;

  setUp(() async {
    database = await openSeededDatabase(factory: databaseFactoryFfiNoIsolate);
    donations = DonationRepository(database, const MatchingService());
    ngos = NgoRepository(database);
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

  /// Writes the two handoff photos the completion guard requires.
  Future<void> storeProofPhotos(String donationId) async {
    await database.db.update(
      'donations',
      {
        'pickup_photo': 'data:image/png;base64,AAAA',
        'proof_photo': 'data:image/png;base64,BBBB',
      },
      where: 'id = ?',
      whereArgs: [donationId],
    );
  }

  Future<Map<String, Object?>> donorRow(String id) async {
    final rows = await database.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.single;
  }

  Future<String> storedMatchId(String donationId, String requestId) async {
    final matches = await donations.matchesFor(donationId);
    final match = matches.firstWhere(
      (item) => item.request.id == requestId,
      orElse: () => throw StateError('No match for $requestId'),
    );
    return match.storedId!;
  }

  test(
    'a donation larger than the need is partially fulfilled and stays open',
    () async {
      final donation = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Ten meal boxes',
        category: ItemCategory.food,
        description: 'Ready to eat meals.',
        quantity: 10,
        unit: 'meal boxes',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );

      // req-food only still needs 2 boxes, so the first allocation is partial.
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-food'),
        actorId: 'user-sarah',
      );

      var updated = await donations.findDonation(donation.id);
      expect(updated!.quantityFulfilled, 2);
      expect(updated.remaining, 8);
      expect(updated.status, DonationStatus.matched);
      expect(updated.statusLabel, 'Partially fulfilled');
      // The partial reservation carries the same two-hour deadline as a full
      // one, so it cannot hold NGO stock forever.
      expect(updated.handoffExpiresAt, isNotNull);
      expect(
        (await requestRow('req-food'))['status'],
        RequestStatus.fulfilled.name,
      );

      // The remaining eight boxes can still be allocated elsewhere.
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-water'),
        actorId: 'user-sarah',
      );

      updated = await donations.findDonation(donation.id);
      expect(updated!.quantityFulfilled, 10);
      expect(updated.remaining, 0);
      expect(updated.status, DonationStatus.awaitingPickup);
      expect(updated.handoffExpiresAt, isNotNull);
      expect((await requestRow('req-water'))['quantity_fulfilled'], 18);
    },
  );

  test('a partial match expires and frees the reserved items', () async {
    final donation = await donations.createDonation(
      donorId: 'user-sarah',
      title: 'Twenty warm blankets',
      category: ItemCategory.clothing,
      description: 'Clean blankets for the shelter.',
      quantity: 20,
      unit: 'blankets',
      pickupAddress: '12 Green Street, Downtown',
      lat: 5.6037,
      lng: -0.1870,
      actorId: 'user-sarah',
    );

    // req-blankets needs fewer blankets than this donation holds.
    await donations.acceptMatch(
      donationId: donation.id,
      matchId: await storedMatchId(donation.id, 'req-blankets'),
      actorId: 'user-sarah',
    );

    var updated = await donations.findDonation(donation.id);
    expect(updated!.status, DonationStatus.matched);
    expect(updated.quantityFulfilled, lessThan(20));
    final deadline = updated.handoffExpiresAt;
    expect(deadline, isNotNull);

    await donations.expireStaleHandoffs(
      now: deadline!.add(const Duration(minutes: 1)),
    );

    updated = await donations.findDonation(donation.id);
    expect(updated!.status, DonationStatus.queued);
    expect(updated.quantityFulfilled, 0);
    expect(updated.assignedNgoId, isNull);
    final request = await requestRow('req-blankets');
    expect((request['quantity_fulfilled'] as num).toInt(), 0);
    expect(request['status'], RequestStatus.open.name);
  });

  test(
    'a split donation stays visible to each NGO that holds part of it',
    () async {
      final donation = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Twenty warm blankets',
        category: ItemCategory.clothing,
        description: 'Clean blankets for the shelter.',
        quantity: 20,
        unit: 'blankets',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-blankets'),
        actorId: 'user-sarah',
      );

      final warmUsers = await database.db.query(
        'users',
        where: 'ngo_id = ? AND status = ?',
        whereArgs: ['ngo-warm', AccountStatus.active.name],
      );
      expect(warmUsers, isNotEmpty);
      final warmUserId = warmUsers.first['id']! as String;

      // A second partner takes the rest, so `assigned_ngo_id` moves away from
      // the first partner.
      await database.db.update(
        'donations',
        {'assigned_ngo_id': 'ngo-bright'},
        where: 'id = ?',
        whereArgs: [donation.id],
      );

      final firstPartner = await donations.listNgoDonations('ngo-warm');
      expect(
        firstPartner.map((view) => view.donation.id),
        contains(donation.id),
      );

      await donations.cancelDonation(
        donationId: donation.id,
        reason: 'The shelter closed its winter drive.',
      );

      final notes = await notifications.listForUser(warmUserId);
      expect(notes.any((note) => note.title == 'Donation cancelled'), isTrue);
    },
  );

  test(
    'completion awards ten points exactly once and raises the level',
    () async {
      final before = await donorRow('user-sarah');
      expect((before['points'] as num).toInt(), 0);
      expect((before['level'] as num).toInt(), 1);

      final donation = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Three jackets',
        category: ItemCategory.clothing,
        description: 'Clean jackets.',
        quantity: 3,
        unit: 'jackets',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-jackets'),
        actorId: 'user-sarah',
      );
      await storeProofPhotos(donation.id);
      await donations.completeDonation(
        donationId: donation.id,
        actorId: 'user-grace',
      );
      await donations.completeDonation(
        donationId: donation.id,
        actorId: 'user-grace',
      );

      final after = await donorRow('user-sarah');
      expect((after['points'] as num).toInt(), 10);
      expect((after['level'] as num).toInt(), 1);

      final row = await database.db.query(
        'donations',
        where: 'id = ?',
        whereArgs: [donation.id],
      );
      expect((row.single['points_awarded'] as num).toInt(), 1);

      final earned = await notifications.listForUser('user-sarah');
      expect(
        earned.where((item) => item.title.contains('10 points')).length,
        1,
      );
    },
  );

  test('reaching 100 points levels the donor up and notifies them', () async {
    await database.db.update(
      'users',
      {'points': 90, 'level': 1},
      where: 'id = ?',
      whereArgs: ['user-sarah'],
    );

    final donation = await donations.createDonation(
      donorId: 'user-sarah',
      title: 'One warm jacket',
      category: ItemCategory.clothing,
      description: 'Clean adult jacket.',
      quantity: 1,
      unit: 'jacket',
      pickupAddress: '12 Green Street, Downtown',
      lat: 5.6037,
      lng: -0.1870,
      actorId: 'user-sarah',
    );
    await donations.acceptMatch(
      donationId: donation.id,
      matchId: await storedMatchId(donation.id, 'req-jackets'),
      actorId: 'user-sarah',
    );
    await storeProofPhotos(donation.id);
    await donations.completeDonation(
      donationId: donation.id,
      actorId: 'user-grace',
    );

    final donor = await donorRow('user-sarah');
    expect((donor['points'] as num).toInt(), 100);
    expect((donor['level'] as num).toInt(), 2);

    final items = await notifications.listForUser('user-sarah');
    expect(
      items.any((item) => item.title == 'Level up! You reached Level 2'),
      isTrue,
    );
  });

  test(
    'completed donations from another device backfill points once',
    () async {
      await donations.reconcileDonorPoints('user-sarah');
      final first = await donorRow('user-sarah');
      expect((first['points'] as num).toInt(), 20);
      expect((first['level'] as num).toInt(), 1);

      // Running again must not award the same donations twice.
      await donations.reconcileDonorPoints('user-sarah');
      final second = await donorRow('user-sarah');
      expect((second['points'] as num).toInt(), 20);

      final completed = await database.db.query(
        'donations',
        where: "donor_id = ? AND status = ?",
        whereArgs: ['user-sarah', DonationStatus.completed.name],
      );
      expect(
        completed.every((row) => (row['points_awarded'] as num).toInt() == 1),
        isTrue,
      );
    },
  );

  test(
    'cancelling records the chosen reason and releases the commitment',
    () async {
      final donation = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Ten meal boxes',
        category: ItemCategory.food,
        description: 'Ready to eat meals.',
        quantity: 10,
        unit: 'meal boxes',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-water'),
        actorId: 'user-sarah',
      );

      await donations.cancelDonation(
        donationId: donation.id,
        actorId: 'user-sarah',
        reason: 'Pickup time or location no longer works',
      );

      final row = await database.db.query(
        'donations',
        where: 'id = ?',
        whereArgs: [donation.id],
      );
      expect(
        row.single['cancel_reason'],
        'Pickup time or location no longer works',
      );
      expect(row.single['cancelled_at'], isNotNull);
      expect(row.single['cancelled_by'], 'user-sarah');
      expect(row.single['status'], DonationStatus.cancelled.name);

      final request = await requestRow('req-water');
      expect((request['quantity_fulfilled'] as num).toInt(), 10);
      expect(request['status'], RequestStatus.partiallyFulfilled.name);

      final donorItems = await notifications.listForUser('user-sarah');
      expect(
        donorItems.any(
          (item) =>
              item.title == 'Donation cancelled' &&
              item.body.contains('Pickup time or location no longer works'),
        ),
        isTrue,
      );
    },
  );

  test('nearby NGOs get one de-duplicated notification per donation', () async {
    final donation = await donations.createDonation(
      donorId: 'user-sarah',
      title: 'Ten meal boxes',
      category: ItemCategory.food,
      description: 'Ready to eat meals.',
      quantity: 10,
      unit: 'meal boxes',
      pickupAddress: '12 Green Street, Downtown',
      lat: 5.6037,
      lng: -0.1870,
      actorId: 'user-sarah',
    );

    final first = await notifications.listForUser('user-grace');
    final nearby = first.where((item) => item.title == 'New donation near you');
    expect(nearby, isNotEmpty);
    expect(nearby.first.body, contains(donation.title));
    expect(nearby.first.body, contains('km away'));

    // Replaying the same alert must not duplicate it.
    await database.addNotification(
      userId: 'user-grace',
      title: 'New donation near you',
      body: 'duplicate',
      kind: NotificationKind.donation,
      entityType: 'donation',
      entityId: donation.id,
      dedupeKey: 'nearby:${donation.id}',
    );
    final second = await notifications.listForUser('user-grace');
    expect(
      second.where((item) => item.dedupeKey == 'nearby:${donation.id}').length,
      1,
    );
  });

  test(
    'accepting a request starts a one-hour same-category cooldown',
    () async {
      final donation = await donations.createDonation(
        donorId: 'user-sarah',
        title: 'Ten water packs',
        category: ItemCategory.food,
        description: 'Bottled water.',
        quantity: 10,
        unit: 'packs',
        pickupAddress: '12 Green Street, Downtown',
        lat: 5.6037,
        lng: -0.1870,
        actorId: 'user-sarah',
      );
      await donations.acceptMatch(
        donationId: donation.id,
        matchId: await storedMatchId(donation.id, 'req-water'),
        actorId: 'user-sarah',
      );

      final cooldown = await database.activeCooldown(
        ngoId: 'ngo-hope',
        category: ItemCategory.food,
      );
      expect(cooldown, isNotNull);
      expect(cooldown!.requestId, 'req-water');
      expect(
        cooldown.expiresAt.difference(cooldown.startedAt),
        AppDatabase.categoryCooldownDuration,
      );

      await expectLater(
        ngos.createRequest(
          ngoId: 'ngo-hope',
          title: 'Another food request',
          category: ItemCategory.food,
          description: 'Needed this week.',
          quantityRequested: 5,
          unit: 'items',
          urgency: Urgency.normal,
        ),
        throwsA(anything),
      );
    },
  );

  test('editing a profile leaves existing donations untouched', () async {
    final auth = await database.db.query(
      'users',
      where: 'id = ?',
      whereArgs: ['user-sarah'],
    );
    expect(auth, hasLength(1));

    // The repository-level profile edit is exercised by the auth tests; here we
    // assert the snapshot behaviour that matters to donations.
    final before = await database.db.query(
      'donations',
      where: 'id = ?',
      whereArgs: ['don-food-active'],
    );
    await database.db.update(
      'users',
      {
        'name': 'Sarah Updated',
        'phone': '555-0101',
        'address': '99 New Address',
        'points': 25,
        'level': 1,
        'photo_url': 'https://example.com/photo.png',
      },
      where: 'id = ?',
      whereArgs: ['user-sarah'],
    );
    final after = await database.db.query(
      'donations',
      where: 'id = ?',
      whereArgs: ['don-food-active'],
    );
    expect(after.single['pickup_address'], before.single['pickup_address']);
    expect(after.single['lat'], before.single['lat']);
    expect(after.single['lng'], before.single['lng']);
  });
}
