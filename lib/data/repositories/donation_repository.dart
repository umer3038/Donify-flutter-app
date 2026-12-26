import 'dart:math' as math;

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/geo.dart';
import '../../domain/matching/matching_service.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/match.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/schedule.dart';
import '../../domain/models/user.dart';
import '../db/app_database.dart';
import 'matching_repository.dart';

class DonationRepository {
  DonationRepository(this._db, this._matching);

  final AppDatabase _db;
  final MatchingService _matching;

  static const String _joinedSelect = '''
    SELECT d.*, u.name AS donor_name, u.email AS donor_email,
           n.name AS ngo_name, r.title AS request_title
    FROM donations d
    JOIN users u ON u.id = d.donor_id
    LEFT JOIN ngos n ON n.id = d.assigned_ngo_id
    LEFT JOIN ngo_requests r ON r.id = d.request_id
  ''';

  // --------------------------------------------------------------- Queries
  Stream<DonationView?> watchDonationView(String donationId) =>
      _db.watch(() => donationView(donationId));

  Future<DonationView?> donationView(String donationId) async {
    final rows = await _db.db.rawQuery(
      '$_joinedSelect WHERE d.id = ? LIMIT 1',
      [donationId],
    );
    return rows.isEmpty ? null : DonationView.fromJoinedMap(rows.first);
  }

  Stream<List<DonationView>> watchDonorDonations(String donorId) =>
      _db.watch(() => listDonorDonations(donorId));

  Future<List<DonationView>> listDonorDonations(String donorId) async {
    final rows = await _db.db.rawQuery(
      '$_joinedSelect WHERE d.donor_id = ? ORDER BY d.created_at DESC',
      [donorId],
    );
    return rows.map(DonationView.fromJoinedMap).toList();
  }

  Stream<List<DonationView>> watchAllDonations() => _db.watch(listAllDonations);

  Future<List<DonationView>> listAllDonations() async {
    final rows = await _db.db.rawQuery(
      '$_joinedSelect ORDER BY d.created_at DESC',
    );
    return rows.map(DonationView.fromJoinedMap).toList();
  }

  Stream<List<DonationView>> watchNgoDonations(String ngoId) =>
      _db.watch(() => listNgoDonations(ngoId));

  Future<List<DonationView>> listNgoDonations(String ngoId) async {
    // A donation that is split between NGOs stays visible to every partner that
    // holds an accepted allocation, not only to the last one assigned.
    final rows = await _db.db.rawQuery(
      '$_joinedSelect WHERE d.assigned_ngo_id = ? OR d.id IN ('
      'SELECT m.donation_id FROM matches m '
      'WHERE m.ngo_id = ? AND m.status = ? AND m.quantity > 0'
      ') ORDER BY d.created_at DESC',
      [ngoId, ngoId, MatchStatus.accepted.name],
    );
    return rows.map(DonationView.fromJoinedMap).toList();
  }

  Stream<List<ScoredMatch>> watchMatches(String donationId) =>
      _db.watch(() => matchesFor(donationId));

  Future<List<ScoredMatch>> matchesFor(String donationId) async {
    final rows = await _db.db.query(
      'matches',
      where: 'donation_id = ?',
      whereArgs: [donationId],
      orderBy: 'score DESC',
    );
    if (rows.isEmpty) return const [];

    final stored = rows.map(StoredMatch.fromMap).toList();
    final requestIds = stored.map((match) => match.ngoRequestId).toSet();
    final ngoIds = stored.map((match) => match.ngoId).toSet();

    final requestRows = await _db.db.query(
      'ngo_requests',
      where: 'id IN (${List.filled(requestIds.length, '?').join(',')})',
      whereArgs: requestIds.toList(),
    );
    final ngoRows = await _db.db.query(
      'ngos',
      where: 'id IN (${List.filled(ngoIds.length, '?').join(',')})',
      whereArgs: ngoIds.toList(),
    );
    final requests = {
      for (final row in requestRows)
        row['id'] as String: NgoRequest.fromMap(row),
    };
    final ngos = {
      for (final row in ngoRows) row['id'] as String: Ngo.fromMap(row),
    };
    final donation = await _db.db.query(
      'donations',
      columns: ['lat', 'lng'],
      where: 'id = ?',
      whereArgs: [donationId],
      limit: 1,
    );
    if (donation.isEmpty) return const [];
    final lat = (donation.first['lat'] as num?)?.toDouble();
    final lng = (donation.first['lng'] as num?)?.toDouble();

    return [
      for (final match in stored)
        if (requests[match.ngoRequestId] != null && ngos[match.ngoId] != null)
          ScoredMatch(
            request: requests[match.ngoRequestId]!,
            ngo: ngos[match.ngoId]!,
            score: match.score,
            reasons: match.reasons,
            distanceKm: distanceKm(
              fromLat: lat,
              fromLng: lng,
              toLat: ngos[match.ngoId]!.lat,
              toLng: ngos[match.ngoId]!.lng,
            ),
            storedId: match.id,
            status: match.status,
            allocatedQuantity: match.quantity,
          ),
    ];
  }

  // --------------------------------------------------------------- Writes
  Future<Donation> createDonation({
    required String donorId,
    required String title,
    required ItemCategory category,
    required String description,
    required int quantity,
    required String unit,
    required String pickupAddress,
    String condition = 'Good',
    double? lat,
    double? lng,
    DonationStatus status = DonationStatus.queued,
    DonationSource source = DonationSource.manual,
    String? preferredNgoId,
    String? requestId,
    String? scheduleId,
    DateTime? scheduledFor,
    bool generateMatches = true,
    String? actorId,
  }) async {
    if (title.trim().isEmpty) {
      throw const AppException('Give the donation a short title.');
    }
    if (quantity <= 0) {
      throw const AppException('Quantity must be greater than zero.');
    }

    final id = _db.newId();
    final now = DateTime.now();
    final donation = Donation(
      id: id,
      donorId: donorId,
      title: title.trim(),
      category: category,
      description: description.trim(),
      quantity: quantity,
      unit: unit.trim().isEmpty ? 'items' : unit.trim(),
      condition: condition.trim().isEmpty ? 'Good' : condition.trim(),
      pickupAddress: pickupAddress.trim(),
      status: status,
      source: source,
      lat: lat,
      lng: lng,
      preferredNgoId: preferredNgoId,
      requestId: requestId,
      scheduleId: scheduleId,
      scheduledFor: scheduledFor,
      createdAt: now,
      updatedAt: now,
    );
    await _db.db.insert('donations', donation.toMap());
    await _db.enqueueSync(
      entityType: 'donation',
      entityId: id,
      operation: 'upsert',
      payload: donation.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId ?? donorId,
      action: 'donation.created',
      entityType: 'donation',
      entityId: id,
      details: '${donation.title} · ${donation.quantity} ${donation.unit}.',
    );
    if (generateMatches) {
      await _generateMatchesFor(donation);
    }
    if (donation.status != DonationStatus.draft) {
      await _notifyNearbyNgos(donation);
    }
    _db.notifyChanged();
    return donation;
  }

  Future<Donation?> findDonation(String donationId) async {
    final rows = await _db.db.query(
      'donations',
      where: 'id = ?',
      whereArgs: [donationId],
      limit: 1,
    );
    return rows.isEmpty ? null : Donation.fromMap(rows.first);
  }

  Future<int> generateMatches(String donationId) async {
    final donation = await findDonation(donationId);
    if (donation == null || !donation.status.isAssignable) return 0;
    final count = await _generateMatchesFor(donation);
    _db.notifyChanged();
    return count;
  }

  Future<int> _generateMatchesFor(Donation donation) async {
    final requests = await _openRequestViews(donation.category);
    final ranked = _matching.rank(
      weights: await loadMatchWeights(_db),
      ngoReliability: await ngoReliabilityScores(_db),
      coolingDown: await _activeCooldowns(),
      donation: DonationDraft(
        category: donation.category,
        title: donation.title,
        description: donation.description,
        quantity: donation.remaining > 0
            ? donation.remaining
            : donation.quantity,
        unit: donation.unit,
        lat: donation.lat,
        lng: donation.lng,
      ),
      requests: requests,
      preferredNgoId: donation.preferredNgoId,
    );
    final top = ranked.take(5).toList();

    await _db.db.transaction((txn) async {
      await txn.delete(
        'matches',
        where: "donation_id = ? AND status = 'suggested'",
        whereArgs: [donation.id],
      );
      for (final match in top) {
        final matchRow = <String, Object?>{
          'id': _db.newId(),
          'donation_id': donation.id,
          'ngo_request_id': match.request.id,
          'ngo_id': match.ngo.id,
          'score': match.score,
          'reasons': match.reasons.join('||'),
          'factors': match.factors.toJson(),
          'status': MatchStatus.suggested.name,
          'created_at': serializeDate(DateTime.now()),
          'updated_at': serializeDate(DateTime.now()),
        };
        await txn.insert(
          'matches',
          matchRow,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _db.enqueueSync(
          entityType: 'match',
          entityId: matchRow['id']! as String,
          operation: 'upsert',
          payload: matchRow,
          executor: txn,
        );
      }
    });
    return top.length;
  }

  /// Partners inside a category cooldown are skipped for that category, so a
  /// request that was just accepted does not come straight back.
  Future<Map<String, Set<ItemCategory>>> _activeCooldowns() async {
    final rows = await _db.db.query(
      'ngo_category_cooldowns',
      columns: ['ngo_id', 'category', 'expires_at'],
    );
    final now = DateTime.now();
    final result = <String, Set<ItemCategory>>{};
    for (final row in rows) {
      final ngoId = row['ngo_id'] as String?;
      if (ngoId == null) continue;
      final expires = parseDate(row['expires_at']);
      if (expires != null && !expires.isAfter(now)) continue;
      result
          .putIfAbsent(ngoId, () => <ItemCategory>{})
          .add(ItemCategory.parse(row['category'] as String?));
    }
    return result;
  }

  Future<List<NgoRequestView>> _openRequestViews(ItemCategory category) async {
    final requestRows = await _db.db.query(
      'ngo_requests',
      where: "status IN ('open', 'partiallyFulfilled') AND category = ?",
      whereArgs: [category.name],
    );
    if (requestRows.isEmpty) return const [];

    final ngoIds = requestRows.map((row) => row['ngo_id'] as String).toSet();
    final ngoRows = await _db.db.query(
      'ngos',
      where: 'id IN (${List.filled(ngoIds.length, '?').join(',')})',
      whereArgs: ngoIds.toList(),
    );
    final ngos = {
      for (final row in ngoRows) row['id'] as String: Ngo.fromMap(row),
    };
    return [
      for (final row in requestRows)
        if (ngos[row['ngo_id']] != null)
          NgoRequestView(
            request: NgoRequest.fromMap(row),
            ngo: ngos[row['ngo_id']]!,
          ),
    ];
  }

  Future<void> acceptMatch({
    required String donationId,
    required String matchId,
    String? actorId,
  }) async {
    await _db.db.transaction((txn) async {
      final matchRows = await txn.query(
        'matches',
        where: 'id = ? AND donation_id = ?',
        whereArgs: [matchId, donationId],
        limit: 1,
      );
      if (matchRows.isEmpty) {
        throw const AppException('That match is no longer available.');
      }
      final match = StoredMatch.fromMap(matchRows.first);
      if (match.status == MatchStatus.accepted) return;

      final donationRows = await txn.query(
        'donations',
        where: 'id = ?',
        whereArgs: [donationId],
        limit: 1,
      );
      if (donationRows.isEmpty) {
        throw const AppException('Donation not found.');
      }
      final donation = Donation.fromMap(donationRows.first);
      if (!donation.status.isAssignable) {
        throw const AppException(
          'This donation has already moved past the matching stage.',
        );
      }
      if (donation.remaining <= 0) {
        throw const AppException(
          'Every item in this donation has already been reserved.',
        );
      }

      final requestRows = await txn.query(
        'ngo_requests',
        where: 'id = ?',
        whereArgs: [match.ngoRequestId],
        limit: 1,
      );
      if (requestRows.isEmpty) {
        throw const AppException('The NGO request no longer exists.');
      }
      final request = NgoRequest.fromMap(requestRows.first);
      if (!request.status.isOpen || request.remaining <= 0) {
        throw const AppException(
          'That request has already been fulfilled. Recompute matches to see '
          'other NGOs.',
        );
      }
      final ngoRows = await txn.query(
        'ngos',
        where: 'id = ?',
        whereArgs: [match.ngoId],
        limit: 1,
      );
      final ngo = ngoRows.isEmpty ? null : Ngo.fromMap(ngoRows.first);
      if (ngo == null ||
          !ngo.active ||
          !ngo.verificationStatus.canReceiveDonations) {
        throw const AppException(
          'That NGO is no longer accepting donations. Recompute matches to see '
          'verified alternatives.',
        );
      }

      // Reserve only what both sides can actually cover. This is what makes
      // partial fulfilment safe: the donation keeps its unallocated remainder
      // open for another NGO, while an NGO that needs more than this donation
      // keeps a reduced open request.
      final allocated = math.min(donation.remaining, request.remaining);
      if (allocated <= 0) {
        throw const AppException('Nothing is left to allocate for this match.');
      }

      final now = DateTime.now();
      final newDonationFulfilled = donation.quantityFulfilled + allocated;
      final fullyAllocated = newDonationFulfilled >= donation.quantity;
      final newRequestFulfilled = request.quantityFulfilled + allocated;
      final requestStatus = newRequestFulfilled >= request.quantityRequested
          ? RequestStatus.fulfilled
          : RequestStatus.partiallyFulfilled;
      final donationStatus = fullyAllocated
          ? DonationStatus.awaitingPickup
          : DonationStatus.matched;

      await txn.update(
        'ngo_requests',
        {
          'quantity_fulfilled': newRequestFulfilled,
          'status': requestStatus.name,
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [request.id],
      );
      await txn.update(
        'donations',
        {
          'quantity_fulfilled': newDonationFulfilled,
          'assigned_ngo_id': match.ngoId,
          'request_id': request.id,
          'status': donationStatus.name,
          // A partial match reserves items on the NGO request too, so it gets
          // the same deadline. Without one, a donation that is split and never
          // topped up would keep that reservation forever.
          'handoff_expires_at': serializeDate(
            now.add(const Duration(hours: 2)),
          ),
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await txn.update(
        'matches',
        {
          'status': MatchStatus.accepted.name,
          'quantity': allocated,
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [matchId],
      );
      if (fullyAllocated) {
        await txn.update(
          'matches',
          {'status': MatchStatus.dismissed.name},
          where: "donation_id = ? AND id != ? AND status = 'suggested'",
          whereArgs: [donationId, matchId],
        );
      }

      // Publishing/accepting a request in a category starts the fairness
      // cooldown immediately, so the NGO cannot open a second same-category
      // request while this one is being served.
      await _db.startCategoryCooldown(
        ngoId: request.ngoId,
        category: request.category,
        requestId: request.id,
        reason: 'Request accepted by a donor',
        startedAt: now,
        executor: txn,
      );

      await _syncMatches(txn, donationId);
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.enqueueRow(
        entityType: 'ngo_request',
        table: 'ngo_requests',
        id: request.id,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId ?? donation.donorId,
        action: 'match.accepted',
        entityType: 'donation',
        entityId: donationId,
        details:
            '$allocated ${donation.unit} of ${donation.title} assigned to '
            '${match.ngoId}.',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: fullyAllocated
            ? 'Match confirmed'
            : 'Donation partially matched',
        body: fullyAllocated
            ? 'Your $allocated ${donation.unit} are reserved for '
                  '"${request.title}". Drop off the donation within 2 hours.'
            : '$allocated of ${donation.quantity} ${donation.unit} are reserved '
                  'for "${request.title}". The remaining '
                  '${donation.quantity - newDonationFulfilled} can still be '
                  'matched with another NGO.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      await _notifyNgoUsers(
        txn,
        ngoId: match.ngoId,
        title: 'New donation assigned',
        body:
            '$allocated ${donation.unit} of ${donation.title} '
            '${fullyAllocated ? 'are on the way' : 'are reserved'} for '
            '"${request.title}".',
        donationId: donationId,
      );
    });

    _db.notifyChanged();
  }

  Future<Donation> _requireDonation(String donationId) async {
    final donation = await findDonation(donationId);
    if (donation == null) {
      throw const AppException('Donation not found.');
    }
    return donation;
  }

  Future<void> _syncMatches(
    DatabaseExecutor executor,
    String donationId,
  ) async {
    final rows = await executor.query(
      'matches',
      where: 'donation_id = ?',
      whereArgs: [donationId],
    );
    for (final row in rows) {
      await _db.enqueueSync(
        entityType: 'match',
        entityId: row['id']! as String,
        operation: 'upsert',
        payload: row,
        executor: executor,
      );
    }
  }

  Future<void> _notifyNgoUsers(
    DatabaseExecutor executor, {
    required String ngoId,
    required String title,
    required String body,
    required String donationId,
  }) async {
    // `user_directory` holds the routing fields (NGO, active flag) for every
    // account; full user profiles stay private to their owner and admins.
    final rows = await executor.query(
      'user_directory',
      columns: ['id'],
      where: 'ngo_id = ? AND status = ?',
      whereArgs: [ngoId, AccountStatus.active.name],
    );
    for (final row in rows) {
      await _db.addNotification(
        userId: row['id']! as String,
        title: title,
        body: body,
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: executor,
      );
    }
  }

  /// Every NGO that holds part of this donation.
  ///
  /// A donation can be split across partners, and `assigned_ngo_id` only keeps
  /// the most recent one. The accepted match rows are the real ledger, so both
  /// are combined here.
  Future<List<String>> _allocatedNgoIds(
    DatabaseExecutor executor,
    Donation donation,
  ) async {
    final rows = await executor.query(
      'matches',
      columns: ['ngo_id'],
      where: 'donation_id = ? AND status = ? AND quantity > 0',
      whereArgs: [donation.id, MatchStatus.accepted.name],
      distinct: true,
    );
    final ids = {for (final row in rows) row['ngo_id'] as String};
    final assigned = donation.assignedNgoId;
    if (assigned != null) ids.add(assigned);
    return ids.toList();
  }

  /// Announces a new donation to active, verified NGOs within
  /// [AppDatabase.nearbyNotificationRadiusKm].
  ///
  /// The `dedupeKey` is unique per donation and recipient, so retries or a
  /// listener replay can never send the same NGO the same alert twice.
  Future<void> _notifyNearbyNgos(
    Donation donation, {
    DatabaseExecutor? executor,
  }) async {
    if (donation.lat == null || donation.lng == null) return;
    final target = executor ?? _db.db;
    final ngoRows = await target.query(
      'ngos',
      where:
          'active = 1 AND verification_status = ? AND lat IS NOT NULL '
          'AND lng IS NOT NULL',
      whereArgs: [VerificationStatus.verified.name],
    );
    for (final row in ngoRows) {
      final ngo = Ngo.fromMap(row);
      final distance = distanceKm(
        fromLat: donation.lat,
        fromLng: donation.lng,
        toLat: ngo.lat,
        toLng: ngo.lng,
      );
      if (distance == null ||
          distance > AppDatabase.nearbyNotificationRadiusKm) {
        continue;
      }
      final users = await target.query(
        'user_directory',
        columns: ['id'],
        where: 'ngo_id = ? AND status = ?',
        whereArgs: [ngo.id, AccountStatus.active.name],
      );
      for (final user in users) {
        await _db.addNotification(
          userId: user['id']! as String,
          title: 'New donation near you',
          body:
              '${donation.quantity} ${donation.unit} of ${donation.title} '
              '(${donation.category.label}) — ${formatDistance(distance)}. '
              'Open it to see whether your community needs it.',
          kind: NotificationKind.donation,
          entityType: 'donation',
          entityId: donation.id,
          dedupeKey: 'nearby:${donation.id}',
          executor: target,
        );
      }
    }
  }

  /// Releases the quantity this donation had reserved on its NGO request(s).
  ///
  /// New donations reserve through accepted match rows, so a split donation
  /// releases each portion from the request it was allocated to. Legacy rows
  /// that only stored `request_id` fall back to the old whole-donation release.
  Future<void> _releaseCommitment(
    DatabaseExecutor executor,
    Donation donation, {
    required String reason,
  }) async {
    final accepted = await executor.query(
      'matches',
      where: 'donation_id = ? AND status = ?',
      whereArgs: [donation.id, MatchStatus.accepted.name],
    );
    final matches = accepted.map(StoredMatch.fromMap).toList();
    var releasedAllocated = false;
    var releasedLegacy = false;
    for (final match in matches) {
      if (match.quantity > 0) {
        await _releaseRequestQuantity(
          executor,
          donation: donation,
          requestId: match.ngoRequestId,
          quantity: match.quantity,
          reason: reason,
        );
        releasedAllocated = true;
      } else {
        releasedLegacy = true;
      }
      await executor.update(
        'matches',
        {
          'status': MatchStatus.dismissed.name,
          'quantity': 0,
          'updated_at': serializeDate(DateTime.now()),
        },
        where: 'id = ?',
        whereArgs: [match.id],
      );
    }

    if (releasedAllocated) {
      await _syncMatches(executor, donation.id);
      return;
    }

    // Legacy rows reserved the whole donation without an allocation ledger.
    final requestId =
        donation.requestId ??
        (matches.isNotEmpty ? matches.first.ngoRequestId : null);
    if (requestId == null) {
      if (matches.isNotEmpty) await _syncMatches(executor, donation.id);
      return;
    }
    final shouldReleaseLegacy = matches.isEmpty || releasedLegacy;
    if (!shouldReleaseLegacy) {
      await _syncMatches(executor, donation.id);
      return;
    }
    final quantity = donation.quantityFulfilled > 0
        ? donation.quantityFulfilled
        : donation.quantity;
    await _releaseRequestQuantity(
      executor,
      donation: donation,
      requestId: requestId,
      quantity: quantity,
      reason: reason,
    );
    if (matches.isNotEmpty) await _syncMatches(executor, donation.id);
  }

  Future<void> _releaseRequestQuantity(
    DatabaseExecutor executor, {
    required Donation donation,
    required String requestId,
    required int quantity,
    required String reason,
  }) async {
    final rows = await executor.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final request = NgoRequest.fromMap(rows.first);
    final fulfilled = math.max(0, request.quantityFulfilled - quantity);
    var status = request.status;
    if (status != RequestStatus.closed) {
      if (fulfilled >= request.quantityRequested) {
        status = RequestStatus.fulfilled;
      } else if (fulfilled > 0) {
        status = RequestStatus.partiallyFulfilled;
      } else {
        status = RequestStatus.open;
      }
    }
    await executor.update(
      'ngo_requests',
      {
        'quantity_fulfilled': fulfilled,
        'status': status.name,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [requestId],
    );
    if (request.status == RequestStatus.fulfilled &&
        status != RequestStatus.fulfilled) {
      await _db.clearCategoryCooldownForRequest(requestId, executor: executor);
    }
    await _db.enqueueRow(
      entityType: 'ngo_request',
      table: 'ngo_requests',
      id: requestId,
      executor: executor,
    );
    await _db.recordAudit(
      actorId: donation.donorId,
      action: 'request.released',
      entityType: 'ngo_request',
      entityId: requestId,
      details:
          '$quantity ${donation.unit} released from '
          '"${request.title}": $reason',
      executor: executor,
    );
  }

  /// Backfills points for completed donations that were finished on another
  /// device (for example the NGO confirmed the handoff). The `points_awarded`
  /// flag keeps this idempotent.
  Future<void> reconcileDonorPoints(String donorId) async {
    final rows = await _db.db.query(
      'donations',
      columns: ['id'],
      where: "donor_id = ? AND status = ? AND points_awarded = 0",
      whereArgs: [donorId, DonationStatus.completed.name],
    );
    for (final row in rows) {
      await _db.db.transaction((txn) async {
        final current = await txn.query(
          'donations',
          where: 'id = ?',
          whereArgs: [row['id']],
          limit: 1,
        );
        if (current.isEmpty) return;
        final donation = Donation.fromMap(current.first);
        if (donation.pointsAwarded ||
            donation.status != DonationStatus.completed) {
          return;
        }
        await _awardCompletionPoints(txn, donation, DateTime.now());
        await _db.enqueueRow(
          entityType: 'donation',
          table: 'donations',
          id: donation.id,
          executor: txn,
        );
      });
    }
    if (rows.isNotEmpty) _db.notifyChanged();
  }

  /// Awards the completion bonus exactly once and keeps the donor level in
  /// sync with the points balance (`level = points ~/ 100 + 1`).
  Future<void> _awardCompletionPoints(
    DatabaseExecutor executor,
    Donation donation,
    DateTime now,
  ) async {
    if (donation.pointsAwarded) return;
    final rows = await executor.query(
      'users',
      where: 'id = ?',
      whereArgs: [donation.donorId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final user = AppUser.fromMap(rows.first);
    final points = user.points + AppDatabase.pointsPerCompletedDonation;
    final level = points ~/ AppDatabase.pointsPerLevel + 1;
    final previousLevel = user.computedLevel;

    await executor.update(
      'users',
      {'points': points, 'level': level, 'updated_at': serializeDate(now)},
      where: 'id = ?',
      whereArgs: [user.id],
    );
    // Bump the timestamp together with the flag: the device that awards the
    // points may not hold the donor's full profile, so the push must win over
    // the version that still carries `points_awarded = 0`.
    await executor.update(
      'donations',
      {'points_awarded': 1, 'updated_at': serializeDate(now)},
      where: 'id = ?',
      whereArgs: [donation.id],
    );

    // Never upload credentials: reuse the sanitised profile map.
    await _db.enqueueSync(
      entityType: 'user',
      entityId: user.id,
      operation: 'upsert',
      payload: AppUser.fromMap({
        ...rows.first,
        'points': points,
        'level': level,
        'updated_at': serializeDate(now),
      }).toSyncMap(),
      executor: executor,
    );

    await _db.addNotification(
      userId: user.id,
      title: 'You earned ${AppDatabase.pointsPerCompletedDonation} points',
      body:
          '"${donation.title}" was completed. You now have $points points '
          'and are Level $level.',
      kind: NotificationKind.account,
      entityType: 'donation',
      entityId: donation.id,
      dedupeKey: 'points:${donation.id}',
      executor: executor,
    );
    if (level > previousLevel) {
      await _db.addNotification(
        userId: user.id,
        title: 'Level up! You reached Level $level',
        body:
            'Your donations keep creating impact. Keep going to reach '
            'Level ${level + 1}.',
        kind: NotificationKind.account,
        entityType: 'user',
        entityId: user.id,
        dedupeKey: 'level:${donation.id}',
        executor: executor,
      );
      await _db.recordAudit(
        actorId: user.id,
        action: 'donor.level_up',
        entityType: 'user',
        entityId: user.id,
        details: 'Reached level $level with $points points.',
        executor: executor,
      );
    }
  }

  Future<void> updateStatus({
    required String donationId,
    required DonationStatus status,
    String? actorId,
    String? note,
  }) async {
    final initial = await _requireDonation(donationId);
    if (initial.status == status) return;
    if (initial.status.isFinished) {
      throw const AppException(
        'This donation is already finished and cannot change status.',
      );
    }
    final now = DateTime.now();
    await _db.db.transaction((txn) async {
      final rows = await txn.query(
        'donations',
        where: 'id = ?',
        whereArgs: [donationId],
        limit: 1,
      );
      if (rows.isEmpty) throw const AppException('Donation not found.');
      final donation = Donation.fromMap(rows.first);
      if (donation.status == status) return;
      if (donation.status.isFinished) {
        throw const AppException(
          'This donation is already finished and cannot change status.',
        );
      }

      // Read the partners before a release dismisses the accepted matches.
      final allocatedNgos = await _allocatedNgoIds(txn, donation);
      if (status == DonationStatus.cancelled ||
          status == DonationStatus.expired) {
        await _releaseCommitment(txn, donation, reason: status.label);
      }
      await txn.update(
        'donations',
        {
          'status': status.name,
          if (status != DonationStatus.awaitingPickup &&
              status != DonationStatus.inTransit)
            'handoff_expires_at': null,
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      if (status.isFinished) {
        await txn.update(
          'matches',
          {'status': MatchStatus.dismissed.name},
          where: "donation_id = ? AND status IN ('suggested', 'accepted')",
          whereArgs: [donationId],
        );
        await _syncMatches(txn, donationId);
      }
      if (status == DonationStatus.completed) {
        await _awardCompletionPoints(txn, donation, now);
      }
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId,
        action: 'donation.status_${status.name}',
        entityType: 'donation',
        entityId: donationId,
        details: note ?? 'Status changed to ${status.label}.',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Donation ${status.label.toLowerCase()}',
        body: note ?? '"${donation.title}" was marked ${status.label}.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      for (final ngoId in allocatedNgos) {
        await _notifyNgoUsers(
          txn,
          ngoId: ngoId,
          title: 'Donation ${status.label.toLowerCase()}',
          body: note ?? '"${donation.title}" was marked ${status.label}.',
          donationId: donationId,
        );
      }
    });
    _db.notifyChanged();
  }

  /// Donor has left for (or handed over at) the NGO drop-off point.
  Future<void> markInTransit({
    required String donationId,
    String? actorId,
    String? photo,
  }) async {
    final donation = await _requireDonation(donationId);
    final pickupPhoto = photo?.trim() ?? '';
    if (donation.status != DonationStatus.awaitingPickup) {
      throw const AppException(
        'Only donations awaiting pickup can start a handoff.',
      );
    }
    if (pickupPhoto.isEmpty) {
      throw const AppException(
        'Add a photo of the items you hand over. The NGO uses it to check the '
        'pickup.',
      );
    }
    final now = DateTime.now();
    final expiry = donation.handoffExpiresAt;
    if (expiry != null && !expiry.isAfter(now)) {
      await expireStaleHandoffs(now: now);
      throw const AppException(
        'The handoff window expired. The donation is back in your open '
        'donations and the reserved quantity was released.',
      );
    }
    await _db.db.transaction((txn) async {
      await txn.update(
        'donations',
        {
          'status': DonationStatus.inTransit.name,
          if (!donation.hasPickupPhoto) ...{
            'pickup_photo': pickupPhoto,
            'pickup_at': serializeDate(now),
          },
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId ?? donation.donorId,
        action: 'donation.in_transit',
        entityType: 'donation',
        entityId: donationId,
        details: 'Donor started the drop-off and added a pickup photo.',
        executor: txn,
      );
      if (donation.assignedNgoId != null) {
        await _notifyNgoUsers(
          txn,
          ngoId: donation.assignedNgoId!,
          title: 'Donation on the way',
          body:
              '${donation.quantity} ${donation.unit} of ${donation.title} '
              'are on the way.',
          donationId: donationId,
        );
      }
    });
    _db.notifyChanged();
  }

  /// Confirms physical receipt. Callable by the donor at hand-off or by the
  /// NGO once the items arrive.
  ///
  /// The NGO can also send a photo and/or a short note as proof of delivery in
  /// the same call. The proof is stored on the donation, so the donor sees it
  /// on the same record and it travels with the sync payload.
  Future<void> confirmReceipt({
    required String donationId,
    String? actorId,
    bool byNgo = false,
    String? proofPhoto,
    String? proofNote,
  }) async {
    final donation = await _requireDonation(donationId);
    final photo = proofPhoto?.trim() ?? '';
    final note = proofNote?.trim() ?? '';
    final hasProof = photo.isNotEmpty || note.isNotEmpty;
    final now = DateTime.now();
    if (donation.status != DonationStatus.awaitingPickup &&
        donation.status != DonationStatus.inTransit) {
      throw const AppException(
        'This donation is not waiting for a handoff confirmation.',
      );
    }
    if (byNgo && photo.isEmpty) {
      throw const AppException(
        'Add a photo of the items you received. It is the proof the donor '
        'sees.',
      );
    }
    await _db.db.transaction((txn) async {
      await txn.update(
        'donations',
        {
          'status': DonationStatus.received.name,
          'handoff_expires_at': null,
          if (hasProof) ...{
            'proof_photo': photo.isEmpty ? null : photo,
            'proof_note': note.isEmpty ? null : note,
            'proof_at': serializeDate(now),
          },
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId ?? donation.donorId,
        action: 'donation.received',
        entityType: 'donation',
        entityId: donationId,
        details: byNgo
            ? (hasProof
                  ? 'NGO confirmed receipt with proof of delivery.'
                  : 'NGO confirmed receipt.')
            : 'Handoff confirmed by the donor.',
        executor: txn,
      );
      if (hasProof) {
        await _db.recordAudit(
          actorId: actorId,
          action: 'donation.proof_added',
          entityType: 'donation',
          entityId: donationId,
          details: note.isEmpty
              ? 'Photo proof of delivery was added.'
              : 'Proof of delivery note: $note',
          executor: txn,
        );
      }
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Donation received',
        body: hasProof
            ? 'The NGO confirmed receipt and added proof of delivery for '
                  '"${donation.title}". Open the donation to see it.'
            : byNgo
            ? 'The NGO confirmed receipt of "${donation.title}".'
            : 'Your handoff of "${donation.title}" is recorded.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      for (final ngoId in await _allocatedNgoIds(txn, donation)) {
        await _notifyNgoUsers(
          txn,
          ngoId: ngoId,
          title: 'Donation received',
          body: '"${donation.title}" is now marked as received.',
          donationId: donationId,
        );
      }
    });
    _db.notifyChanged();
  }

  /// Adds proof of delivery to a donation that is already marked as received
  /// (or completed). The donor is notified and sees the same photo or note.
  Future<void> addProofOfDelivery({
    required String donationId,
    required String actorId,
    String? photo,
    String? note,
  }) async {
    final donation = await _requireDonation(donationId);
    final photoValue = photo?.trim() ?? '';
    final noteValue = note?.trim() ?? '';
    if (photoValue.isEmpty && noteValue.isEmpty) {
      throw const AppException('Add a photo or a short note as proof.');
    }
    if (donation.status != DonationStatus.received &&
        donation.status != DonationStatus.completed) {
      throw const AppException(
        'Proof of delivery can be added after the items are marked as '
        'received.',
      );
    }
    final now = DateTime.now();
    await _db.db.transaction((txn) async {
      await txn.update(
        'donations',
        {
          'proof_photo': photoValue.isEmpty ? null : photoValue,
          'proof_note': noteValue.isEmpty ? null : noteValue,
          'proof_at': serializeDate(now),
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId,
        action: 'donation.proof_added',
        entityType: 'donation',
        entityId: donationId,
        details: noteValue.isEmpty
            ? 'Photo proof of delivery was added.'
            : 'Proof of delivery note: $noteValue',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Proof of delivery added',
        body:
            'The NGO added proof of delivery for "${donation.title}". Open the '
            'donation to see it.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
    });
    _db.notifyChanged();
  }

  Future<void> completeDonation({
    required String donationId,
    String? actorId,
  }) async {
    final donation = await _requireDonation(donationId);
    if (donation.status == DonationStatus.completed) return;
    if (!donation.status.isOpen) {
      throw const AppException('Only active donations can be completed.');
    }
    // Both sides must add their photo before the donation can close.
    if (!donation.hasPickupPhoto) {
      throw const AppException(
        'The donor must add a photo of the pickup before this donation can be '
        'completed.',
      );
    }
    if (!donation.hasReceivedPhoto) {
      throw const AppException(
        'The NGO must add a photo of the received items before this donation '
        'can be completed.',
      );
    }
    await updateStatus(
      donationId: donationId,
      status: DonationStatus.completed,
      actorId: actorId,
      note: 'Handoff completed and confirmed.',
    );
  }

  /// Returns abandoned handoffs to the matching pool and frees the quantity
  /// they had reserved on their NGO request.
  Future<int> expireStaleHandoffs({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final rows = await _db.db.query(
      'donations',
      // `matched` rows only carry a deadline when the match was partial, so the
      // released quantity returns to the NGO request like a stale handoff.
      where:
          "status IN ('matched', 'awaitingPickup', 'inTransit') "
          'AND handoff_expires_at IS NOT NULL '
          'AND handoff_expires_at <= ?',
      whereArgs: [serializeDate(at)],
    );
    for (final row in rows) {
      final donation = Donation.fromMap(row);
      await _db.db.transaction((txn) async {
        // Read the partners before the release clears the accepted matches.
        final allocatedNgos = await _allocatedNgoIds(txn, donation);
        await _releaseCommitment(
          txn,
          donation,
          reason: 'The handoff window expired.',
        );
        await txn.update(
          'donations',
          {
            'status': DonationStatus.queued.name,
            'quantity_fulfilled': 0,
            'assigned_ngo_id': null,
            'request_id': null,
            'handoff_expires_at': null,
            'updated_at': serializeDate(at),
          },
          where: 'id = ?',
          whereArgs: [donation.id],
        );
        await txn.update(
          'matches',
          {'status': MatchStatus.dismissed.name},
          where: "donation_id = ? AND status IN ('suggested', 'accepted')",
          whereArgs: [donation.id],
        );
        await _syncMatches(txn, donation.id);
        await _db.enqueueRow(
          entityType: 'donation',
          table: 'donations',
          id: donation.id,
          executor: txn,
        );
        await _db.recordAudit(
          actorId: donation.donorId,
          action: 'donation.handoff_expired',
          entityType: 'donation',
          entityId: donation.id,
          details:
              'Handoff expired; the donation returned to the matching pool.',
          executor: txn,
        );
        await _db.addNotification(
          userId: donation.donorId,
          title: 'Handoff window expired',
          body:
              '"${donation.title}" returned to your open donations. Pick a new '
              'NGO or reschedule the drop-off.',
          kind: NotificationKind.donation,
          entityType: 'donation',
          entityId: donation.id,
          executor: txn,
        );
        for (final ngoId in allocatedNgos) {
          await _notifyNgoUsers(
            txn,
            ngoId: ngoId,
            title: 'Handoff not completed',
            body:
                'The handoff window for "${donation.title}" expired and the '
                'items were released.',
            donationId: donation.id,
          );
        }
      });
    }
    if (rows.isNotEmpty) {
      await _db.recordAudit(
        action: 'automation.handoffs_expired',
        entityType: 'donation',
        entityId: 'batch',
        details: '${rows.length} abandoned handoff(s) were released.',
      );
      _db.notifyChanged();
    }
    return rows.length;
  }

  Future<void> reassignNgo({
    required String donationId,
    required String ngoId,
    String? actorId,
  }) async {
    final donation = await _requireDonation(donationId);
    if (donation.status.isFinished) {
      throw const AppException('Finished donations cannot be reassigned.');
    }
    final ngoRows = await _db.db.query(
      'ngos',
      where: 'id = ?',
      whereArgs: [ngoId],
      limit: 1,
    );
    final ngo = ngoRows.isEmpty ? null : Ngo.fromMap(ngoRows.first);
    if (ngo == null ||
        !ngo.active ||
        !ngo.verificationStatus.canReceiveDonations) {
      throw const AppException('Choose an active, verified NGO partner.');
    }
    final now = DateTime.now();
    await _db.db.transaction((txn) async {
      await _releaseCommitment(
        txn,
        donation,
        reason: 'Administrator reassigned the donation.',
      );
      await txn.update(
        'donations',
        {
          'assigned_ngo_id': ngoId,
          'request_id': null,
          'quantity_fulfilled': donation.quantity,
          'status': DonationStatus.awaitingPickup.name,
          'handoff_expires_at': serializeDate(
            now.add(const Duration(hours: 2)),
          ),
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await txn.update(
        'matches',
        {'status': MatchStatus.dismissed.name},
        where: "donation_id = ? AND status IN ('suggested', 'accepted')",
        whereArgs: [donationId],
      );
      await _syncMatches(txn, donationId);
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId,
        action: 'donation.reassigned',
        entityType: 'donation',
        entityId: donationId,
        details: 'Reassigned to NGO $ngoId.',
        executor: txn,
      );
      await _notifyNgoUsers(
        txn,
        ngoId: ngoId,
        title: 'Donation assigned',
        body:
            '${donation.quantity} ${donation.unit} of ${donation.title} are '
            'assigned to your organisation.',
        donationId: donationId,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Donation reassigned',
        body: 'An administrator assigned "${donation.title}" to a new NGO.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
    });
    _db.notifyChanged();
  }

  Future<void> cancelDonation({
    required String donationId,
    String? actorId,
    String? reason,
  }) async {
    final donation = await _requireDonation(donationId);
    if (!donation.status.canCancel) {
      throw const AppException(
        'This donation can no longer be cancelled. Contact an administrator.',
      );
    }
    final trimmed = reason?.trim() ?? '';
    if (trimmed.isEmpty) {
      throw const AppException(
        'Please choose or enter a reason for cancelling this donation.',
      );
    }
    final now = DateTime.now();
    await _db.db.transaction((txn) async {
      // Read the partners before the release dismisses the accepted matches.
      final allocatedNgos = await _allocatedNgoIds(txn, donation);
      await _releaseCommitment(txn, donation, reason: trimmed);
      await txn.update(
        'donations',
        {
          'status': DonationStatus.cancelled.name,
          'cancel_reason': trimmed,
          'cancelled_at': serializeDate(now),
          'cancelled_by': actorId ?? donation.donorId,
          'handoff_expires_at': null,
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [donationId],
      );
      await txn.update(
        'matches',
        {'status': MatchStatus.dismissed.name},
        where: "donation_id = ? AND status IN ('suggested', 'accepted')",
        whereArgs: [donationId],
      );
      await _syncMatches(txn, donationId);
      await _db.enqueueRow(
        entityType: 'donation',
        table: 'donations',
        id: donationId,
        executor: txn,
      );
      await _db.recordAudit(
        actorId: actorId ?? donation.donorId,
        action: 'donation.cancelled',
        entityType: 'donation',
        entityId: donationId,
        details: 'Cancelled: $trimmed',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Donation cancelled',
        body: '"${donation.title}" was cancelled. Reason: $trimmed',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      for (final ngoId in allocatedNgos) {
        await _notifyNgoUsers(
          txn,
          ngoId: ngoId,
          title: 'Donation cancelled',
          body:
              '"${donation.title}" was cancelled by the donor. '
              'Reason: $trimmed',
          donationId: donationId,
        );
      }
    });
    _db.notifyChanged();
  }

  Future<bool> hasDonationForRun(
    String scheduleId,
    DateTime scheduledFor,
  ) async {
    final rows = await _db.db.query(
      'donations',
      columns: ['id'],
      where: 'schedule_id = ? AND scheduled_for = ?',
      whereArgs: [scheduleId, serializeDate(scheduledFor)],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Materialises a due schedule into a donation, honouring the schedule's
  /// auto-match / auto-queue preferences.
  ///
  /// [scheduledFor] defaults to the schedule's next run. Manual "generate now"
  /// runs pass the current time so they never collide with the automatic run
  /// for the same slot (the `donations (schedule_id, scheduled_for)` index is
  /// unique).
  Future<Donation?> createFromSchedule(
    DonationSchedule schedule, {
    String? actorId,
    DateTime? scheduledFor,
  }) async {
    final runAt = scheduledFor ?? schedule.nextRunAt;
    final donation = await createDonation(
      donorId: schedule.donorId,
      title: schedule.title,
      category: schedule.category,
      description: schedule.description,
      quantity: schedule.quantity,
      unit: schedule.unit,
      pickupAddress: schedule.pickupAddress,
      lat: schedule.lat,
      lng: schedule.lng,
      status: schedule.autoQueue ? DonationStatus.queued : DonationStatus.draft,
      source: DonationSource.scheduled,
      preferredNgoId: schedule.preferredNgoId,
      scheduleId: schedule.id,
      scheduledFor: runAt,
      generateMatches: schedule.autoMatch,
      actorId: actorId ?? schedule.donorId,
    );
    await _db.recordAudit(
      actorId: actorId ?? schedule.donorId,
      action: 'schedule.generated_donation',
      entityType: 'schedule',
      entityId: schedule.id,
      details: 'Created donation ${donation.id} for $runAt.',
    );
    await _db.addNotification(
      userId: schedule.donorId,
      title: 'Scheduled donation created',
      body:
          '"${schedule.title}" generated a new donation of '
          '${schedule.quantity} ${schedule.unit}.',
      kind: NotificationKind.schedule,
      entityType: 'donation',
      entityId: donation.id,
    );
    _db.notifyChanged();
    return donation;
  }
}
