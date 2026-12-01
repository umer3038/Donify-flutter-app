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
import '../db/app_database.dart';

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

  Stream<List<DonationView>> watchAllDonations() =>
      _db.watch(listAllDonations);

  Future<List<DonationView>> listAllDonations() async {
    final rows = await _db.db.rawQuery(
      '$_joinedSelect ORDER BY d.created_at DESC',
    );
    return rows.map(DonationView.fromJoinedMap).toList();
  }

  Stream<List<DonationView>> watchNgoDonations(String ngoId) =>
      _db.watch(() => listNgoDonations(ngoId));

  Future<List<DonationView>> listNgoDonations(String ngoId) async {
    final rows = await _db.db.rawQuery(
      '$_joinedSelect WHERE d.assigned_ngo_id = ? ORDER BY d.created_at DESC',
      [ngoId],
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
      for (final row in requestRows) row['id'] as String: NgoRequest.fromMap(row),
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
      donation: DonationDraft(
        category: donation.category,
        title: donation.title,
        description: donation.description,
        quantity: donation.quantity,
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

  Future<List<NgoRequestView>> _openRequestViews(ItemCategory category) async {
    final requestRows = await _db.db.query(
      'ngo_requests',
      where:
          "status IN ('open', 'partiallyFulfilled') AND category = ?",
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
    final matchRows = await _db.db.query(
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

    final donation = await findDonation(donationId);
    if (donation == null) {
      throw const AppException('Donation not found.');
    }
    if (!donation.status.isAssignable) {
      throw const AppException(
        'This donation has already moved past the matching stage.',
      );
    }
    final requestRows = await _db.db.query(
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
    final ngoRows = await _db.db.query(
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
    final now = DateTime.now();
    final newFulfilled = math.min(
      request.quantityRequested,
      request.quantityFulfilled + donation.quantity,
    );
    final requestStatus = newFulfilled >= request.quantityRequested
        ? RequestStatus.fulfilled
        : RequestStatus.partiallyFulfilled;

    await _db.db.transaction((txn) async {
      await txn.update(
        'ngo_requests',
        {
          'quantity_fulfilled': newFulfilled,
          'status': requestStatus.name,
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [request.id],
      );
      await txn.update(
        'donations',
        {
          'assigned_ngo_id': match.ngoId,
          'request_id': request.id,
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
        {'status': MatchStatus.accepted.name},
        where: 'id = ?',
        whereArgs: [matchId],
      );
      await txn.update(
        'matches',
        {'status': MatchStatus.dismissed.name},
        where:
            "donation_id = ? AND id != ? AND status = 'suggested'",
        whereArgs: [donationId, matchId],
      );
      if (requestStatus == RequestStatus.fulfilled &&
          request.status != RequestStatus.fulfilled) {
        await _db.startCategoryCooldown(
          ngoId: request.ngoId,
          category: request.category,
          requestId: request.id,
          reason: 'Request fulfilled',
          startedAt: now,
          executor: txn,
        );
      }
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
        details: '${donation.title} assigned to ${match.ngoId}.',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Match confirmed',
        body:
            'Your ${donation.quantity} ${donation.unit} are reserved for '
            '"${request.title}". Drop off the donation within 2 hours.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      final ngoUserIds = await txn.query(
        'users',
        columns: ['id'],
        where: 'ngo_id = ? AND status = ?',
        whereArgs: [match.ngoId, AccountStatus.active.name],
      );
      for (final row in ngoUserIds) {
        await _db.addNotification(
          userId: row['id']! as String,
          title: 'New donation assigned',
          body:
              '${donation.quantity} ${donation.unit} of ${donation.title} '
              'are on the way for "${request.title}".',
          kind: NotificationKind.donation,
          entityType: 'donation',
          entityId: donationId,
          executor: txn,
        );
      }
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
    final rows = await executor.query(
      'users',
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

  /// Releases the quantity this donation had reserved on its NGO request.
  Future<void> _releaseCommitment(
    DatabaseExecutor executor,
    Donation donation, {
    required String reason,
  }) async {
    final requestId = donation.requestId;
    if (requestId == null) return;
    final rows = await executor.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final request = NgoRequest.fromMap(rows.first);
    final fulfilled = math.max(
      0,
      request.quantityFulfilled - donation.quantity,
    );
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
      await _db.clearCategoryCooldownForRequest(
        requestId,
        executor: executor,
      );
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
          '${donation.quantity} ${donation.unit} released from '
          '"${request.title}": $reason',
      executor: executor,
    );
  }

  Future<void> updateStatus({
    required String donationId,
    required DonationStatus status,
    String? actorId,
    String? note,
  }) async {
    final donation = await _requireDonation(donationId);
    if (donation.status == status) return;
    if (donation.status.isFinished) {
      throw const AppException(
        'This donation is already finished and cannot change status.',
      );
    }
    final now = DateTime.now();
    await _db.db.transaction((txn) async {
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
          where:
              "donation_id = ? AND status IN ('suggested', 'accepted')",
          whereArgs: [donationId],
        );
        await _syncMatches(txn, donationId);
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
      if (donation.assignedNgoId != null) {
        await _notifyNgoUsers(
          txn,
          ngoId: donation.assignedNgoId!,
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
  }) async {
    final donation = await _requireDonation(donationId);
    if (donation.status != DonationStatus.awaitingPickup) {
      throw const AppException(
        'Only donations awaiting pickup can start a handoff.',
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
        details: 'Donor started the drop-off.',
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
  Future<void> confirmReceipt({
    required String donationId,
    String? actorId,
    bool byNgo = false,
  }) async {
    final donation = await _requireDonation(donationId);
    if (donation.status != DonationStatus.awaitingPickup &&
        donation.status != DonationStatus.inTransit) {
      throw const AppException(
        'This donation is not waiting for a handoff confirmation.',
      );
    }
    await _db.db.transaction((txn) async {
      await txn.update(
        'donations',
        {
          'status': DonationStatus.received.name,
          'handoff_expires_at': null,
          'updated_at': serializeDate(DateTime.now()),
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
            ? 'NGO confirmed receipt.'
            : 'Handoff confirmed by the donor.',
        executor: txn,
      );
      await _db.addNotification(
        userId: donation.donorId,
        title: 'Donation received',
        body: byNgo
            ? 'The NGO confirmed receipt of "${donation.title}".'
            : 'Your handoff of "${donation.title}" is recorded.',
        kind: NotificationKind.donation,
        entityType: 'donation',
        entityId: donationId,
        executor: txn,
      );
      if (donation.assignedNgoId != null) {
        await _notifyNgoUsers(
          txn,
          ngoId: donation.assignedNgoId!,
          title: 'Donation received',
          body: '"${donation.title}" is now marked as received.',
          donationId: donationId,
        );
      }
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
      where:
          "status IN ('awaitingPickup', 'inTransit') "
          'AND handoff_expires_at IS NOT NULL '
          'AND handoff_expires_at <= ?',
      whereArgs: [serializeDate(at)],
    );
    for (final row in rows) {
      final donation = Donation.fromMap(row);
      await _db.db.transaction((txn) async {
        await _releaseCommitment(
          txn,
          donation,
          reason: 'The handoff window expired.',
        );
        await txn.update(
          'donations',
          {
            'status': DonationStatus.queued.name,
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
          where:
              "donation_id = ? AND status IN ('suggested', 'accepted')",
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
        if (donation.assignedNgoId != null) {
          await _notifyNgoUsers(
            txn,
            ngoId: donation.assignedNgoId!,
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
      throw const AppException(
        'Finished donations cannot be reassigned.',
      );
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
      throw const AppException(
        'Choose an active, verified NGO partner.',
      );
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
        where:
            "donation_id = ? AND status IN ('suggested', 'accepted')",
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
  }) async {
    final donation = await _requireDonation(donationId);
    if (!donation.status.canCancel) {
      throw const AppException(
        'This donation can no longer be cancelled. Contact an administrator.',
      );
    }
    await updateStatus(
      donationId: donationId,
      status: DonationStatus.cancelled,
      actorId: actorId,
      note: 'Donation cancelled.',
    );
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
      status: schedule.autoQueue
          ? DonationStatus.queued
          : DonationStatus.draft,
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
