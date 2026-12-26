import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/user.dart';
import '../db/app_database.dart';

class NgoRepository {
  NgoRepository(this._db);

  final AppDatabase _db;

  // ------------------------------------------------------------------ NGOs
  Stream<List<Ngo>> watchNgos({bool onlyVerified = false}) =>
      _db.watch(() => listNgos(onlyVerified: onlyVerified));

  Future<List<Ngo>> listNgos({bool onlyVerified = false}) async {
    final rows = await _db.db.query(
      'ngos',
      where: onlyVerified ? 'verification_status = ? AND active = 1' : null,
      whereArgs: onlyVerified ? [VerificationStatus.verified.name] : null,
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(Ngo.fromMap).toList();
  }

  Stream<Ngo?> watchNgo(String ngoId) => _db.watch(() => findNgo(ngoId));

  Future<Ngo?> findNgo(String ngoId) async {
    final rows = await _db.db.query(
      'ngos',
      where: 'id = ?',
      whereArgs: [ngoId],
      limit: 1,
    );
    return rows.isEmpty ? null : Ngo.fromMap(rows.first);
  }

  Future<Ngo?> findNgoForUser(String userId) async {
    final rows = await _db.db.rawQuery(
      '''
      SELECT n.* FROM ngos n
      JOIN users u ON u.ngo_id = n.id
      WHERE u.id = ?
      LIMIT 1
      ''',
      [userId],
    );
    return rows.isEmpty ? null : Ngo.fromMap(rows.first);
  }

  Future<String> createNgo({
    required String name,
    required ItemCategory causeCategory,
    required String description,
    required String address,
    required String contactEmail,
    double? lat,
    double? lng,
    VerificationStatus status = VerificationStatus.pending,
    String? actorId,
  }) async {
    if (name.trim().isEmpty) {
      throw const AppException('NGO name is required.');
    }
    final id = _db.newId();
    final now = DateTime.now();
    final ngo = Ngo(
      id: id,
      name: name.trim(),
      causeCategory: causeCategory,
      verificationStatus: status,
      description: description.trim(),
      address: address.trim(),
      contactEmail: contactEmail.trim().toLowerCase(),
      active: true,
      lat: lat,
      lng: lng,
      createdAt: now,
      updatedAt: now,
    );
    await _db.db.insert('ngos', ngo.toMap());
    await _db.enqueueSync(
      entityType: 'ngo',
      entityId: id,
      operation: 'upsert',
      payload: ngo.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'ngo.created',
      entityType: 'ngo',
      entityId: id,
      details: '${ngo.name} added to the platform.',
    );
    _db.notifyChanged();
    return id;
  }

  Future<void> updateNgo(Ngo ngo, {String? actorId}) async {
    final updated = Ngo(
      id: ngo.id,
      name: ngo.name,
      causeCategory: ngo.causeCategory,
      verificationStatus: ngo.verificationStatus,
      description: ngo.description,
      address: ngo.address,
      contactEmail: ngo.contactEmail,
      active: ngo.active,
      phone: ngo.phone,
      registrationNumber: ngo.registrationNumber,
      photoUrl: ngo.photoUrl,
      lat: ngo.lat,
      lng: ngo.lng,
      createdAt: ngo.createdAt,
      updatedAt: DateTime.now(),
    );
    await _db.db.update(
      'ngos',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [ngo.id],
    );
    await _db.enqueueSync(
      entityType: 'ngo',
      entityId: ngo.id,
      operation: 'upsert',
      payload: updated.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'ngo.updated',
      entityType: 'ngo',
      entityId: ngo.id,
      details: '${ngo.name} profile updated.',
    );
    _db.notifyChanged();
  }

  /// Editable partner profile.
  ///
  /// Coordinates are copied to the linked user rows so the donation/request
  /// forms can prefill the NGO's collection point. Existing donations and
  /// requests keep their own snapshot of the address and never change.
  Future<void> updateNgoProfile({
    required String ngoId,
    required String name,
    required String address,
    String? phone,
    String? registrationNumber,
    String? photoUrl,
    double? lat,
    double? lng,
    String? actorId,
  }) async {
    final rows = await _db.db.query(
      'ngos',
      where: 'id = ?',
      whereArgs: [ngoId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('NGO profile not found.');
    }
    final existing = Ngo.fromMap(rows.first);
    if (name.trim().isEmpty) {
      throw const AppException('Organisation name is required.');
    }
    if (address.trim().isEmpty) {
      throw const AppException('Add the address where items are collected.');
    }
    final updated = existing.copyWith(
      name: name.trim(),
      address: address.trim(),
      phone: phone?.trim(),
      registrationNumber: registrationNumber?.trim(),
      photoUrl: photoUrl,
      lat: lat,
      lng: lng,
    );
    await updateNgo(updated, actorId: actorId);
    await _db.db.update(
      'users',
      {
        'address': updated.address,
        'phone': updated.phone,
        'lat': updated.lat,
        'lng': updated.lng,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'ngo_id = ?',
      whereArgs: [ngoId],
    );
    final userRows = await _db.db.query(
      'users',
      where: 'ngo_id = ?',
      whereArgs: [ngoId],
    );
    for (final row in userRows) {
      final user = AppUser.fromMap(row);
      await _db.enqueueSync(
        entityType: 'user',
        entityId: user.id,
        operation: 'upsert',
        payload: user.toSyncMap(),
      );
    }
  }

  Future<void> setVerification({
    required String ngoId,
    required VerificationStatus status,
    String? actorId,
  }) async {
    await _db.db.update(
      'ngos',
      {
        'verification_status': status.name,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [ngoId],
    );
    await _db.enqueueRow(entityType: 'ngo', table: 'ngos', id: ngoId);
    await _db.recordAudit(
      actorId: actorId,
      action: 'ngo.${status.name}',
      entityType: 'ngo',
      entityId: ngoId,
      details: 'Verification changed to ${status.label}.',
    );
    final ngo = await findNgo(ngoId);
    if (ngo != null) {
      for (final userId in await _db.userIdsForNgo(ngoId)) {
        await _db.addNotification(
          userId: userId,
          title: 'Partner verification updated',
          body: status == VerificationStatus.verified
              ? '${ngo.name} is verified. You can publish requests and receive '
                    'donations.'
              : '${ngo.name} is now marked ${status.label.toLowerCase()}. '
                    'Contact the Donify administrator if you have questions.',
          kind: NotificationKind.account,
          entityType: 'ngo',
          entityId: ngoId,
        );
      }
    }
    _db.notifyChanged();
  }

  Future<void> setActive({
    required String ngoId,
    required bool active,
    String? actorId,
  }) async {
    await _db.db.update(
      'ngos',
      {'active': active ? 1 : 0, 'updated_at': serializeDate(DateTime.now())},
      where: 'id = ?',
      whereArgs: [ngoId],
    );
    await _db.enqueueRow(entityType: 'ngo', table: 'ngos', id: ngoId);
    await _db.recordAudit(
      actorId: actorId,
      action: active ? 'ngo.reactivated' : 'ngo.suspended',
      entityType: 'ngo',
      entityId: ngoId,
    );
    final ngo = await findNgo(ngoId);
    if (ngo != null) {
      for (final userId in await _db.userIdsForNgo(ngoId)) {
        await _db.addNotification(
          userId: userId,
          title: active
              ? 'Partner account reactivated'
              : 'Partner account suspended',
          body: active
              ? '${ngo.name} can receive donations again.'
              : '${ngo.name} was suspended and cannot receive new donations.',
          kind: NotificationKind.account,
          entityType: 'ngo',
          entityId: ngoId,
        );
      }
    }
    _db.notifyChanged();
  }

  // -------------------------------------------------------------- Requests
  Stream<List<NgoRequestView>> watchRequestViews({
    String? ngoId,
    bool openOnly = false,
    ItemCategory? category,
  }) => _db.watch(
    () =>
        listRequestViews(ngoId: ngoId, openOnly: openOnly, category: category),
  );

  Future<List<NgoRequestView>> listRequestViews({
    String? ngoId,
    bool openOnly = false,
    ItemCategory? category,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (ngoId != null) {
      clauses.add('ngo_id = ?');
      args.add(ngoId);
    }
    if (openOnly) {
      clauses.add("status IN ('open', 'partiallyFulfilled')");
    }
    if (category != null) {
      clauses.add('category = ?');
      args.add(category.name);
    }

    final rows = await _db.db.query(
      'ngo_requests',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy:
          "CASE urgency WHEN 'critical' THEN 0 WHEN 'high' THEN 1 "
          "WHEN 'normal' THEN 2 ELSE 3 END, needed_by ASC",
    );
    if (rows.isEmpty) return const [];

    final ngoIds = rows.map((row) => row['ngo_id'] as String).toSet();
    final placeholders = List.filled(ngoIds.length, '?').join(',');
    final ngoRows = await _db.db.query(
      'ngos',
      where: 'id IN ($placeholders)',
      whereArgs: ngoIds.toList(),
    );
    final ngosById = {
      for (final row in ngoRows) row['id'] as String: Ngo.fromMap(row),
    };

    return [
      for (final row in rows)
        if (ngosById[row['ngo_id']] != null)
          NgoRequestView(
            request: NgoRequest.fromMap(row),
            ngo: ngosById[row['ngo_id']]!,
          ),
    ];
  }

  Stream<NgoRequestView?> watchRequestView(String requestId) =>
      _db.watch(() => findRequestView(requestId));

  Future<NgoRequestView?> findRequestView(String requestId) async {
    final rows = await _db.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final request = NgoRequest.fromMap(rows.first);
    final ngo = await findNgo(request.ngoId);
    if (ngo == null) return null;
    return NgoRequestView(request: request, ngo: ngo);
  }

  Future<String> createRequest({
    required String ngoId,
    required String title,
    required ItemCategory category,
    required String description,
    required int quantityRequested,
    required String unit,
    required Urgency urgency,
    DateTime? neededBy,
    String? pickupAddress,
    double? lat,
    double? lng,
    String? actorId,
  }) async {
    if (title.trim().isEmpty) {
      throw const AppException('Give the request a short title.');
    }
    if (quantityRequested <= 0) {
      throw const AppException('Quantity must be greater than zero.');
    }
    final requester = await findNgo(ngoId);
    if (requester == null) {
      throw const AppException('NGO profile not found.');
    }
    if (!requester.active) {
      throw const AppException('This NGO account is suspended.');
    }
    if (!requester.verificationStatus.canReceiveDonations) {
      throw const AppException(
        'Your organisation must be verified before publishing requests.',
      );
    }
    final cooldown = await _db.activeCooldown(ngoId: ngoId, category: category);
    if (cooldown != null) {
      throw AppException(
        'You recently completed a ${category.label.toLowerCase()} request. '
        'To give other needs a fair chance, you can publish another '
        '${category.label.toLowerCase()} request after '
        '${formatDateTime(cooldown.expiresAt)}.',
      );
    }

    final id = _db.newId();
    final now = DateTime.now();
    final request = NgoRequest(
      id: id,
      ngoId: ngoId,
      title: title.trim(),
      category: category,
      quantityRequested: quantityRequested,
      quantityFulfilled: 0,
      unit: unit.trim().isEmpty ? 'items' : unit.trim(),
      urgency: urgency,
      status: RequestStatus.open,
      description: description.trim(),
      pickupAddress: (pickupAddress ?? '').trim(),
      lat: lat,
      lng: lng,
      neededBy: neededBy,
      createdAt: now,
      updatedAt: now,
    );
    await _db.db.insert('ngo_requests', request.toMap());
    await _db.enqueueSync(
      entityType: 'ngo_request',
      entityId: id,
      operation: 'upsert',
      payload: request.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'request.created',
      entityType: 'ngo_request',
      entityId: id,
      details: '${request.title} added by ${requester.name}.',
    );
    _db.notifyChanged();
    return id;
  }

  Future<void> updateRequest(NgoRequest request, {String? actorId}) async {
    final rows = await _db.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [request.id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Request not found.');
    }
    final existing = NgoRequest.fromMap(rows.first);
    if (existing.status == RequestStatus.closed) {
      throw const AppException('A closed request cannot be changed.');
    }
    if (request.quantityRequested <= 0) {
      throw const AppException('Quantity must be greater than zero.');
    }
    if (request.quantityFulfilled < 0 ||
        request.quantityFulfilled > request.quantityRequested) {
      throw const AppException(
        'Fulfilled quantity must be between zero and the requested amount.',
      );
    }
    if (request.quantityFulfilled < existing.quantityFulfilled) {
      throw const AppException(
        'Reserved items can only be released through their donation.',
      );
    }
    if (request.status == RequestStatus.closed) {
      throw const AppException('Use Close request to close a request.');
    }

    var status = request.status;
    if (request.quantityFulfilled >= request.quantityRequested) {
      status = RequestStatus.fulfilled;
    } else if (request.quantityFulfilled > 0) {
      status = RequestStatus.partiallyFulfilled;
    } else {
      status = RequestStatus.open;
    }

    // Ownership, category and creation time are fixed once published. Keeping
    // the stored pickup location when an update omits it stops an edit (or an
    // administrator action) from blanking where the items should be collected.
    final updated = NgoRequest(
      id: existing.id,
      ngoId: existing.ngoId,
      title: request.title,
      category: existing.category,
      quantityRequested: request.quantityRequested,
      quantityFulfilled: request.quantityFulfilled,
      unit: request.unit,
      urgency: request.urgency,
      status: status,
      description: request.description,
      pickupAddress: request.pickupAddress.trim().isEmpty
          ? existing.pickupAddress
          : request.pickupAddress,
      lat: request.lat ?? existing.lat,
      lng: request.lng ?? existing.lng,
      neededBy: request.neededBy,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
    );
    await _db.db.update(
      'ngo_requests',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [existing.id],
    );
    await _db.enqueueSync(
      entityType: 'ngo_request',
      entityId: existing.id,
      operation: 'upsert',
      payload: updated.toMap(),
    );
    if (updated.status == RequestStatus.fulfilled &&
        existing.status != RequestStatus.fulfilled) {
      await _db.startCategoryCooldown(
        ngoId: updated.ngoId,
        category: updated.category,
        requestId: updated.id,
        reason: 'Request fulfilled',
      );
    }
    await _db.recordAudit(
      actorId: actorId,
      action: 'request.updated',
      entityType: 'ngo_request',
      entityId: existing.id,
      details: '${updated.title} was updated.',
    );
    _db.notifyChanged();
  }

  Future<void> closeRequest({
    required String requestId,
    String? actorId,
  }) async {
    final rows = await _db.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Request not found.');
    }
    final request = NgoRequest.fromMap(rows.first);
    if (request.status == RequestStatus.closed) {
      throw const AppException('This request is already closed.');
    }
    if (request.status == RequestStatus.fulfilled) {
      throw const AppException(
        'A fulfilled request is already complete and cannot be closed.',
      );
    }
    await _db.db.transaction((txn) async {
      await txn.update(
        'ngo_requests',
        {
          'status': RequestStatus.closed.name,
          'updated_at': serializeDate(DateTime.now()),
        },
        where: 'id = ?',
        whereArgs: [requestId],
      );
      await _db.enqueueRow(
        entityType: 'ngo_request',
        table: 'ngo_requests',
        id: requestId,
        executor: txn,
      );
      if (request.status != RequestStatus.closed) {
        await _db.startCategoryCooldown(
          ngoId: request.ngoId,
          category: request.category,
          requestId: request.id,
          reason: 'Request closed',
          executor: txn,
        );
      }
      await _db.recordAudit(
        actorId: actorId,
        action: 'request.closed',
        entityType: 'ngo_request',
        entityId: requestId,
        executor: txn,
      );
    });
    _db.notifyChanged();
  }
}
