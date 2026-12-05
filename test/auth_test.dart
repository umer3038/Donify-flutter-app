import 'package:donify/core/app_exception.dart';
import 'package:donify/core/enums.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/auth_repository.dart';
import 'package:donify/data/repositories/notification_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late AuthRepository auth;
  late NotificationRepository notifications;

  setUp(() async {
    database = await openSeededDatabase(
      factory: databaseFactoryFfiNoIsolate,
    );
    auth = AuthRepository(database);
    notifications = NotificationRepository(database);
  });

  tearDown(() => database.close());

  test('seeded demo accounts sign in and create a session', () async {
    final donor = await auth.login(
      email: 'donor@donify.org',
      password: 'pass123',
    );
    expect(donor.email, 'donor@donify.org');
    expect(donor.role, UserRole.donor);
    expect(await auth.currentUser(), isNotNull);

    await auth.logout();
    expect(await auth.currentUser(), isNull);

    final ngo = await auth.login(
      email: 'hope_ngo@donify.org',
      password: 'pass123',
    );
    expect(ngo.role, UserRole.ngoAdmin);
    expect(ngo.ngoId, 'ngo-hope');
  });

  test('the first administrator is provisioned once', () async {
    expect(await auth.hasAdministrator(), isFalse);

    final admin = await auth.claimAdministrator(
      name: 'Platform Admin',
      email: 'admin@donify.org',
      password: 'AdminPass123',
    );
    expect(admin.role, UserRole.admin);
    expect(admin.isAdmin, isTrue);
    expect(await auth.hasAdministrator(), isTrue);
    expect((await auth.currentUser())?.id, admin.id);

    await expectLater(
      auth.claimAdministrator(
        name: 'Second Admin',
        email: 'second@donify.org',
        password: 'AnotherPass123',
      ),
      throwsA(
        isA<AppException>().having(
          (error) => error.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
  });

  test('administrator setup rejects a short password', () async {
    await expectLater(
      auth.claimAdministrator(
        name: 'Platform Admin',
        email: 'admin@donify.org',
        password: 'short',
      ),
      throwsA(isA<AppException>()),
    );
  });

  test('repeated failures lock the account for five minutes', () async {
    for (var attempt = 1; attempt <= AuthRepository.maxLoginAttempts; attempt++) {
      await expectLater(
        auth.login(email: 'donor@donify.org', password: 'wrong-password'),
        throwsA(isA<AppException>()),
      );
    }

    final rows = await database.db.query(
      'users',
      columns: ['failed_attempts', 'locked_until'],
      where: 'email = ?',
      whereArgs: ['donor@donify.org'],
      limit: 1,
    );
    expect((rows.single['failed_attempts'] as num).toInt(), 5);
    expect(rows.single['locked_until'], isNotNull);

    await expectLater(
      auth.login(email: 'donor@donify.org', password: 'pass123'),
      throwsA(
        isA<AppException>().having(
          (error) => error.message,
          'message',
          contains('Too many failed attempts'),
        ),
      ),
    );
  });

  test('changing a password rotates the stored credential', () async {
    final donor = await auth.login(
      email: 'donor@donify.org',
      password: 'pass123',
    );
    await auth.changePassword(
      userId: donor.id,
      currentPassword: 'pass123',
      newPassword: 'new-pass-123',
    );
    await auth.logout();

    await expectLater(
      auth.login(email: 'donor@donify.org', password: 'pass123'),
      throwsA(isA<AppException>()),
    );
    final relogin = await auth.login(
      email: 'donor@donify.org',
      password: 'new-pass-123',
    );
    expect(relogin.id, donor.id);
  });

  test('a wrong current password does not change the credential', () async {
    final donor = await auth.login(
      email: 'donor@donify.org',
      password: 'pass123',
    );
    await expectLater(
      auth.changePassword(
        userId: donor.id,
        currentPassword: 'nope',
        newPassword: 'new-pass-123',
      ),
      throwsA(isA<AppException>()),
    );
    await auth.logout();
    expect(
      (await auth.login(email: 'donor@donify.org', password: 'pass123')).id,
      donor.id,
    );
  });

  test('recovery question resets the password', () async {
    expect(
      await auth.recoveryQuestionFor('donor@donify.org'),
      'What city is Donify based in?',
    );

    await expectLater(
      auth.resetPassword(
        email: 'donor@donify.org',
        recoveryAnswer: 'wrong answer',
        newPassword: 'recovered-123',
      ),
      throwsA(isA<AppException>()),
    );

    await auth.resetPassword(
      email: 'donor@donify.org',
      recoveryAnswer: 'Accra',
      newPassword: 'recovered-123',
    );

    final donor = await auth.login(
      email: 'donor@donify.org',
      password: 'recovered-123',
    );
    expect(donor.email, 'donor@donify.org');
  });

  test('administrator reset returns a working temporary password', () async {
    final admin = await auth.claimAdministrator(
      name: 'Platform Admin',
      email: 'admin@donify.org',
      password: 'AdminPass123',
    );
    final temporary = await auth.adminResetPassword(
      userId: 'user-sarah',
      actorId: admin.id,
    );
    expect(temporary.length, greaterThanOrEqualTo(8));

    await auth.logout();
    await expectLater(
      auth.login(email: 'donor@donify.org', password: 'pass123'),
      throwsA(isA<AppException>()),
    );

    final donor = await auth.login(
      email: 'donor@donify.org',
      password: temporary,
    );
    expect(donor.id, 'user-sarah');

    final items = await notifications.listForUser('user-sarah');
    expect(
      items.any(
        (item) => item.title == 'Password reset by an administrator',
      ),
      isTrue,
    );
  });

  test('registering an NGO creates a pending partner for review', () async {
    final admin = await auth.claimAdministrator(
      name: 'Platform Admin',
      email: 'admin@donify.org',
      password: 'AdminPass123',
    );
    final ngoAdmin = await auth.register(
      name: 'Test Partner',
      email: 'partner@example.org',
      password: 'secret123',
      isNgo: true,
      ngoName: 'Test Partner Foundation',
      causeCategory: ItemCategory.education,
      address: '1 Test Road',
      recoveryQuestion: 'Favourite colour?',
      recoveryAnswer: 'Green',
    );
    expect(ngoAdmin.role, UserRole.ngoAdmin);
    expect(ngoAdmin.ngoId, isNotNull);

    final ngoRows = await database.db.query(
      'ngos',
      where: 'id = ?',
      whereArgs: [ngoAdmin.ngoId],
    );
    expect(ngoRows.single['verification_status'], 'pending');
    expect(ngoRows.single['contact_email'], 'partner@example.org');

    final adminItems = await notifications.listForUser(admin.id);
    expect(
      adminItems.any((item) => item.title == 'New NGO application'),
      isTrue,
    );
  });

  test('duplicate email registration is rejected', () async {
    await expectLater(
      auth.register(
        name: 'Someone Else',
        email: 'DONOR@donify.org',
        password: 'secret123',
        isNgo: false,
      ),
      throwsA(isA<AppException>()),
    );
  });

  test('a production database starts without demo accounts or content', () async {
    final production = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      singleInstance: false,
    );
    try {
      expect(await production.db.query('users'), isEmpty);
      expect(await production.db.query('ngos'), isEmpty);
      expect(await production.db.query('donations'), isEmpty);
      expect(await production.db.query('ngo_requests'), isEmpty);
      expect(await production.db.query('app_meta'), isEmpty);
    } finally {
      await production.close();
    }
  });
}
