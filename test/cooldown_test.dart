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
    database = await openSeededDatabase(
      factory: databaseFactoryFfiNoIsolate,
    );
    ngos = NgoRepository(database);
  });

  tearDown(() => database.close());

  Future<String> createRequest(
    String ngoId,
    ItemCategory category,
  ) => ngos.createRequest(
    ngoId: ngoId,
    title: 'Another ${category.label.toLowerCase()} request',
    category: category,
    description: 'Needed by the community this week.',
    quantityRequested: 10,
    unit: 'items',
    urgency: Urgency.normal,
  );

  test('closing a request starts a one-hour same-category cooldown', () async {
    expect(await database.listCooldowns(ngoId: 'ngo-warm'), isEmpty);

    await ngos.closeRequest(requestId: 'req-jackets', actorId: 'user-admin');

    final active = await database.activeCooldown(
      ngoId: 'ngo-warm',
      category: ItemCategory.clothing,
    );
    expect(active, isNotNull);
    expect(active!.requestId, 'req-jackets');
    expect(
      active.expiresAt.difference(active.startedAt),
      AppDatabase.categoryCooldownDuration,
    );

    await expectLater(
      createRequest('ngo-warm', ItemCategory.clothing),
      throwsA(isA<AppException>()),
    );

    // A different category is unaffected.
    final allowed = await createRequest('ngo-warm', ItemCategory.hygiene);
    expect(allowed, isNotEmpty);

    // Once the hour elapses the category is available again.
    final later = DateTime.now().add(const Duration(minutes: 61));
    expect(
      await database.activeCooldown(
        ngoId: 'ngo-warm',
        category: ItemCategory.clothing,
        at: later,
      ),
      isNull,
    );
    expect(await database.listCooldowns(ngoId: 'ngo-warm', at: later), isEmpty);
  });

  test('fulfilling a request through an update starts the cooldown', () async {
    final rows = await database.db.query(
      'ngo_requests',
      where: 'id = ?',
      whereArgs: ['req-water'],
      limit: 1,
    );
    final stored = NgoRequest.fromMap(rows.single);
    final fulfilled = NgoRequest(
      id: stored.id,
      ngoId: stored.ngoId,
      title: stored.title,
      category: stored.category,
      quantityRequested: stored.quantityRequested,
      quantityFulfilled: stored.quantityRequested,
      unit: stored.unit,
      urgency: stored.urgency,
      status: stored.status,
      description: stored.description,
      neededBy: stored.neededBy,
      createdAt: stored.createdAt,
      updatedAt: stored.updatedAt,
    );

    await ngos.updateRequest(fulfilled, actorId: 'user-grace');

    final cooldown = await database.activeCooldown(
      ngoId: 'ngo-hope',
      category: ItemCategory.food,
    );
    expect(cooldown, isNotNull);
    expect(cooldown!.requestId, 'req-water');

    await expectLater(
      createRequest('ngo-hope', ItemCategory.food),
      throwsA(isA<AppException>()),
    );
  });

  test('a pending NGO cannot publish until an admin verifies it', () async {
    await expectLater(
      createRequest('ngo-bright', ItemCategory.education),
      throwsA(isA<AppException>()),
    );

    await ngos.setVerification(
      ngoId: 'ngo-bright',
      status: VerificationStatus.verified,
      actorId: 'user-admin',
    );

    expect(
      await createRequest('ngo-bright', ItemCategory.education),
      isNotEmpty,
    );
  });

  test('reopening a request lifts its cooldown', () async {
    await ngos.closeRequest(requestId: 'req-jackets');

    expect(
      await database.activeCooldown(
        ngoId: 'ngo-warm',
        category: ItemCategory.clothing,
      ),
      isNotNull,
    );

    await database.clearCategoryCooldownForRequest('req-jackets');

    expect(
      await database.activeCooldown(
        ngoId: 'ngo-warm',
        category: ItemCategory.clothing,
      ),
      isNull,
    );
    expect(await createRequest('ngo-warm', ItemCategory.clothing), isNotEmpty);
  });
}
