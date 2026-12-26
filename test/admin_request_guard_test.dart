import 'package:donify/core/app_exception.dart';
import 'package:donify/core/enums.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/ngo_repository.dart';
import 'package:donify/domain/models/ngo_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late NgoRepository ngos;

  setUp(() async {
    database = await openSeededDatabase(factory: databaseFactoryFfiNoIsolate);
    ngos = NgoRepository(database);
  });

  tearDown(() => database.close());

  Future<NgoRequest> storedRequest(String requestId) async {
    final rows = await database.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    return NgoRequest.fromMap(rows.single);
  }

  Future<String> publishedRequest() => ngos.createRequest(
    ngoId: 'ngo-hope',
    title: 'Winter food boxes',
    category: ItemCategory.food,
    description: 'Family food boxes.',
    quantityRequested: 10,
    unit: 'boxes',
    urgency: Urgency.normal,
    pickupAddress: '18 Unity Road, Accra',
    lat: 5.6185,
    lng: -0.1725,
    actorId: 'user-grace',
  );

  NgoRequest editedCopy(
    NgoRequest original, {
    int? quantityRequested,
    int? quantityFulfilled,
    RequestStatus? status,
    String pickupAddress = '',
    double? lat,
    double? lng,
  }) => NgoRequest(
    id: original.id,
    ngoId: 'ngo-warm',
    title: 'Winter food parcels',
    category: ItemCategory.clothing,
    quantityRequested: quantityRequested ?? original.quantityRequested,
    quantityFulfilled: quantityFulfilled ?? original.quantityFulfilled,
    unit: 'parcels',
    urgency: Urgency.high,
    status: status ?? original.status,
    description: 'Updated description.',
    pickupAddress: pickupAddress,
    lat: lat,
    lng: lng,
    neededBy: original.neededBy,
    createdAt: original.createdAt,
    updatedAt: original.updatedAt,
  );

  test(
    'editing a request keeps its pickup location and fixed fields',
    () async {
      final requestId = await publishedRequest();
      final original = await storedRequest(requestId);
      expect(original.pickupAddress, '18 Unity Road, Accra');
      expect(original.lat, 5.6185);
      expect(original.lng, -0.1725);

      await ngos.updateRequest(editedCopy(original), actorId: 'user-admin');

      final saved = await storedRequest(requestId);
      expect(saved.title, 'Winter food parcels');
      expect(saved.quantityRequested, 10);
      expect(saved.unit, 'parcels');
      expect(saved.urgency, Urgency.high);
      // Missing pickup details from an edit or an old client never erase where
      // the donation should be collected.
      expect(saved.pickupAddress, '18 Unity Road, Accra');
      expect(saved.lat, 5.6185);
      expect(saved.lng, -0.1725);
      // Ownership and category are fixed once published.
      expect(saved.ngoId, 'ngo-hope');
      expect(saved.category, ItemCategory.food);
    },
  );

  test(
    'fulfilling a request starts the cooldown and locks the close action',
    () async {
      final requestId = await publishedRequest();
      final original = await storedRequest(requestId);

      await ngos.updateRequest(
        editedCopy(
          original,
          quantityFulfilled: original.quantityRequested,
          status: RequestStatus.open,
        ),
        actorId: 'user-admin',
      );

      final fulfilled = await storedRequest(requestId);
      expect(fulfilled.status, RequestStatus.fulfilled);
      expect(fulfilled.quantityFulfilled, fulfilled.quantityRequested);
      expect(fulfilled.pickupAddress, '18 Unity Road, Accra');
      final cooldown = await database.activeCooldown(
        ngoId: 'ngo-hope',
        category: ItemCategory.food,
      );
      expect(cooldown, isNotNull);
      expect(cooldown!.requestId, requestId);

      await expectLater(
        ngos.closeRequest(requestId: requestId, actorId: 'user-admin'),
        throwsA(isA<AppException>()),
      );
      expect((await storedRequest(requestId)).status, RequestStatus.fulfilled);
    },
  );

  test('a closed request rejects later edits and a second close', () async {
    final requestId = await publishedRequest();

    await ngos.closeRequest(requestId: requestId, actorId: 'user-admin');
    final closed = await storedRequest(requestId);
    expect(closed.status, RequestStatus.closed);
    expect(closed.pickupAddress, '18 Unity Road, Accra');

    await expectLater(
      ngos.updateRequest(editedCopy(closed), actorId: 'user-admin'),
      throwsA(isA<AppException>()),
    );
    await expectLater(
      ngos.closeRequest(requestId: requestId, actorId: 'user-admin'),
      throwsA(isA<AppException>()),
    );
    await expectLater(
      ngos.updateRequest(
        editedCopy(closed, status: RequestStatus.closed),
        actorId: 'user-admin',
      ),
      throwsA(isA<AppException>()),
    );
  });

  test('impossible fulfilled quantities are rejected', () async {
    final requestId = await publishedRequest();
    final original = await storedRequest(requestId);

    await expectLater(
      ngos.updateRequest(
        editedCopy(original, quantityFulfilled: 11),
        actorId: 'user-admin',
      ),
      throwsA(isA<AppException>()),
    );
    await expectLater(
      ngos.updateRequest(
        editedCopy(original, quantityRequested: 0),
        actorId: 'user-admin',
      ),
      throwsA(isA<AppException>()),
    );

    // Reserve three boxes, then try to release them through a plain edit.
    await ngos.updateRequest(
      editedCopy(original, quantityFulfilled: 3),
      actorId: 'user-admin',
    );
    final partial = await storedRequest(requestId);
    expect(partial.status, RequestStatus.partiallyFulfilled);
    await expectLater(
      ngos.updateRequest(
        editedCopy(partial, quantityFulfilled: 1),
        actorId: 'user-admin',
      ),
      throwsA(isA<AppException>()),
    );
    await expectLater(
      ngos.updateRequest(
        editedCopy(partial, quantityRequested: 2, quantityFulfilled: 3),
        actorId: 'user-admin',
      ),
      throwsA(isA<AppException>()),
    );
  });
}
