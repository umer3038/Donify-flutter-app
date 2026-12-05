import 'package:flutter/material.dart';
import 'package:donify/app/app.dart';
import 'package:donify/app/providers.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

// sqflite runs on a background isolate, so every database call has to happen
// in `tester.runAsync`; otherwise the fake-async test clock never lets the
// isolate response through and the test hangs until it times out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(sqfliteFfiInit);

  Future<AppDatabase> openDatabase(WidgetTester tester) async {
    final database = await tester.runAsync(
      // The no-isolate factory keeps database futures on the test's own event
      // loop, which avoids fake-async timers leaking out of the widget tree.
      () => openSeededDatabase(factory: databaseFactoryFfiNoIsolate),
    );
    return database!;
  }

  Future<void> settle(
    WidgetTester tester,
    bool Function() done, {
    int attempts = 200,
  }) async {
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (done()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    fail('The app did not reach the expected state.');
  }

  Future<void> pumpApp(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const DonifyApp(),
      ),
    );
    await settle(
      tester,
      () =>
          find.text('Welcome back').evaluate().isNotEmpty ||
          find.text('Donify Admin').evaluate().isNotEmpty,
    );
  }

  Future<void> login(
    WidgetTester tester,
    String email,
    String password,
  ) async {
    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), password);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Sign in'));
    await tester.pump();
  }

  Future<void> disposeApp(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(database.close);
  }

  testWidgets('donor credentials open the data-backed dashboard', (
    tester,
  ) async {
    final database = await openDatabase(tester);
    await pumpApp(tester, database);

    expect(find.text('Welcome back'), findsOneWidget);
    // No demo shortcuts ship to users: every account is created through
    // registration or the first-run administrator setup.
    expect(find.text('DEMO ACCOUNTS'), findsNothing);
    expect(find.text('Donor'), findsNothing);
    expect(find.text('NGO'), findsNothing);
    // No administrator is seeded, so first-run setup is offered.
    await settle(
      tester,
      () => find.text('Set up administrator').evaluate().isNotEmpty,
    );
    expect(find.text('Set up administrator'), findsOneWidget);
    await login(tester, 'donor@donify.org', 'pass123');
    await settle(
      tester,
      () => find.text('Hello, Sarah 👋').evaluate().isNotEmpty,
    );

    expect(find.text('Hello, Sarah 👋'), findsOneWidget);
    expect(find.text('My donations'), findsOneWidget);
    expect(find.text('Scheduled giving'), findsNothing);

    await disposeApp(tester, database);
  });

  testWidgets('NGO credentials open the campaign dashboard', (tester) async {
    final database = await openDatabase(tester);
    await pumpApp(tester, database);

    await login(tester, 'hope_ngo@donify.org', 'pass123');
    await settle(
      tester,
      () => find.text('Hello, Hope NGO 👋').evaluate().isNotEmpty,
    );

    expect(find.text('Hello, Hope NGO 👋'), findsOneWidget);
    expect(find.text('Request support'), findsOneWidget);

    await disposeApp(tester, database);
  });

  testWidgets('admin credentials open the role-gated admin panel', (
    tester,
  ) async {
    final database = await openDatabase(tester);
    // No administrator is seeded; provision one the same way first-run setup
    // does, then sign in with those credentials through the UI.
    final auth = AuthRepository(database);
    await tester.runAsync(
      () => auth.claimAdministrator(
        name: 'Platform Admin',
        email: 'admin@donify.org',
        password: 'AdminPass123',
      ),
    );
    await tester.runAsync(auth.logout);

    await pumpApp(tester, database);
    await login(tester, 'admin@donify.org', 'AdminPass123');
    await settle(
      tester,
      () => find.text('Donify Admin').evaluate().isNotEmpty,
    );

    expect(find.text('Donify Admin'), findsOneWidget);
    expect(find.text('Welcome back, Platform Admin'), findsOneWidget);
    expect(find.text('Key metrics'), findsOneWidget);
    expect(find.text('Data'), findsNothing);

    await disposeApp(tester, database);
  });

  testWidgets('invalid credentials stay on the login screen', (tester) async {
    final database = await openDatabase(tester);
    await pumpApp(tester, database);

    await login(tester, 'donor@donify.org', 'wrong-password');
    await settle(
      tester,
      () => find.text('Invalid email or password.').evaluate().isNotEmpty,
    );

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Invalid email or password.'), findsOneWidget);

    await disposeApp(tester, database);
  });

  testWidgets('session persists across a rebuild', (tester) async {
    final database = await openDatabase(tester);
    await pumpApp(tester, database);

    await login(tester, 'donor@donify.org', 'pass123');
    await settle(
      tester,
      () => find.text('Hello, Sarah 👋').evaluate().isNotEmpty,
    );
    // Let the login → dashboard transition finish before rebuilding.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hello, Sarah 👋'), findsOneWidget);

    // Rebuild the app with the same database: the stored session should win.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: const DonifyApp(),
      ),
    );
    await settle(
      tester,
      () => find.text('Hello, Sarah 👋').evaluate().isNotEmpty,
    );

    expect(find.text('Hello, Sarah 👋'), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);

    await disposeApp(tester, database);
  });
}
