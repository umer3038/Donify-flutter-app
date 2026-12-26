import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/enums.dart';
import '../core/location_service.dart';
import '../data/db/app_database.dart';
import '../data/repositories/admin_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/donation_repository.dart';
import '../data/repositories/matching_repository.dart';
import '../data/repositories/ngo_repository.dart';
import '../data/repositories/notification_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/sync/firebase_auth_service.dart';
import '../data/sync/remote_api.dart';
import '../data/sync/sync_service.dart';
import '../domain/automation/automation_engine.dart';
import '../domain/matching/match_weights.dart';
import '../domain/matching/matching_service.dart';
import '../domain/models/app_notification.dart';
import '../domain/models/auto_rule.dart';
import '../domain/models/cooldown.dart';
import '../domain/models/donation.dart';
import '../domain/models/match.dart';
import '../domain/models/metrics.dart';
import '../domain/models/ngo.dart';
import '../domain/models/ngo_request.dart';
import '../domain/models/schedule.dart';
import '../domain/models/user.dart';
import '../domain/parsing/donation_parse_service.dart';

/// Overridden in `main()` with the opened database. Tests override it with an
/// in-memory database.
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden at startup');
});

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(databaseProvider),
    firebase: ref.watch(firebaseAuthServiceProvider),
    remote: ref.watch(remoteApiProvider),
  ),
);

final firebaseAuthServiceProvider = Provider<FirebaseAuthService>(
  (ref) => FirebaseAuthService(),
);

final matchingServiceProvider = Provider<MatchingService>(
  (ref) => const MatchingService(),
);

final locationServiceProvider = Provider<LocationService>(
  (ref) => const LocationService(),
);

/// Reads free text into donation fields. Uses the AI proxy only when the build
/// sets `DONIFY_AI_URL`; otherwise the local word list does the work.
final donationParseServiceProvider = Provider<DonationParseService>(
  (ref) => DonationParseService(),
);

final ngoRepositoryProvider = Provider<NgoRepository>(
  (ref) => NgoRepository(ref.watch(databaseProvider)),
);

final donationRepositoryProvider = Provider<DonationRepository>(
  (ref) => DonationRepository(
    ref.watch(databaseProvider),
    ref.watch(matchingServiceProvider),
  ),
);

final scheduleRepositoryProvider = Provider<ScheduleRepository>(
  (ref) => ScheduleRepository(ref.watch(databaseProvider)),
);

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepository(ref.watch(databaseProvider)),
);

final matchingRepositoryProvider = Provider<MatchingRepository>(
  (ref) => MatchingRepository(ref.watch(databaseProvider)),
);

/// Weights the whole app scores with. Admin edits reach every screen through
/// this stream, and the sync layer carries them to other phones.
final matchWeightsProvider = StreamProvider<MatchWeights>(
  (ref) => ref.watch(matchingRepositoryProvider).watchWeights(),
);

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(databaseProvider)),
);

final remoteApiProvider = Provider<RemoteApi>((ref) => const NoopRemoteApi());

final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(
    database: ref.watch(databaseProvider),
    remote: ref.watch(remoteApiProvider),
  ),
);

final automationEngineProvider = Provider<AutomationEngine>(
  (ref) => AutomationEngine(
    database: ref.watch(databaseProvider),
    donations: ref.watch(donationRepositoryProvider),
    schedules: ref.watch(scheduleRepositoryProvider),
    ngos: ref.watch(ngoRepositoryProvider),
    matching: ref.watch(matchingServiceProvider),
  ),
);

// ------------------------------------------------------------------ Session
final currentUserProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authRepositoryProvider).watchCurrentUser(),
);

/// False on a brand-new install, which unlocks the one-time administrator
/// setup. Hides the setup entry point once an administrator exists locally or
/// on the shared backend, so additional devices do not offer first-run setup
/// after the workspace has already been claimed.
final administratorExistsProvider = StreamProvider<bool>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  // Probe the backend at most once per provider lifetime; the local stream
  // re-emits on every database change.
  bool? remoteAdmin;
  return repository.watchHasAdministrator().asyncMap((local) async {
    if (local) return true;
    return remoteAdmin ??= await repository.administratorExistsEverywhere();
  });
});

// --------------------------------------------------------------------- NGOs
final ngosProvider = StreamProvider<List<Ngo>>(
  (ref) => ref.watch(ngoRepositoryProvider).watchNgos(),
);

final verifiedNgosProvider = StreamProvider<List<Ngo>>(
  (ref) => ref.watch(ngoRepositoryProvider).watchNgos(onlyVerified: true),
);

final ngoProvider = StreamProvider.family<Ngo?, String>(
  (ref, ngoId) => ref.watch(ngoRepositoryProvider).watchNgo(ngoId),
);

final ngoForUserProvider = StreamProvider.family<Ngo?, String>((ref, userId) {
  final repository = ref.watch(ngoRepositoryProvider);
  return ref
      .watch(databaseProvider)
      .watch(() => repository.findNgoForUser(userId));
});

// ----------------------------------------------------------------- Requests
final openRequestsProvider = StreamProvider<List<NgoRequestView>>(
  (ref) => ref.watch(ngoRepositoryProvider).watchRequestViews(openOnly: true),
);

final allRequestsProvider = StreamProvider<List<NgoRequestView>>(
  (ref) => ref.watch(ngoRepositoryProvider).watchRequestViews(),
);

final openRequestsByCategoryProvider =
    StreamProvider.family<List<NgoRequestView>, ItemCategory>(
      (ref, category) => ref
          .watch(ngoRepositoryProvider)
          .watchRequestViews(openOnly: true, category: category),
    );

final ngoRequestsProvider = StreamProvider.family<List<NgoRequestView>, String>(
  (ref, ngoId) =>
      ref.watch(ngoRepositoryProvider).watchRequestViews(ngoId: ngoId),
);

final ngoCooldownsProvider =
    StreamProvider.family<List<CategoryCooldown>, String>(
      (ref, ngoId) => ref.watch(databaseProvider).watchCooldowns(ngoId),
    );

// ---------------------------------------------------------------- Donations
final donorDonationsProvider =
    StreamProvider.family<List<DonationView>, String>(
      (ref, donorId) =>
          ref.watch(donationRepositoryProvider).watchDonorDonations(donorId),
    );

final ngoDonationsProvider = StreamProvider.family<List<DonationView>, String>(
  (ref, ngoId) =>
      ref.watch(donationRepositoryProvider).watchNgoDonations(ngoId),
);

final allDonationsProvider = StreamProvider<List<DonationView>>(
  (ref) => ref.watch(donationRepositoryProvider).watchAllDonations(),
);

final donationViewProvider = StreamProvider.family<DonationView?, String>(
  (ref, donationId) =>
      ref.watch(donationRepositoryProvider).watchDonationView(donationId),
);

final matchesProvider = StreamProvider.family<List<ScoredMatch>, String>(
  (ref, donationId) =>
      ref.watch(donationRepositoryProvider).watchMatches(donationId),
);

// ---------------------------------------------------------------- Schedules
final donorSchedulesProvider =
    StreamProvider.family<List<DonationSchedule>, String>(
      (ref, donorId) =>
          ref.watch(scheduleRepositoryProvider).watchDonorSchedules(donorId),
    );

final allSchedulesProvider = StreamProvider<List<DonationSchedule>>(
  (ref) => ref.watch(scheduleRepositoryProvider).watchAllSchedules(),
);

final autoRulesProvider = StreamProvider.family<List<AutoRule>, String>(
  (ref, donorId) =>
      ref.watch(scheduleRepositoryProvider).watchAutoRules(donorId),
);

// -------------------------------------------------------------------- Admin
final adminMetricsProvider = StreamProvider<AdminMetrics>(
  (ref) => ref.watch(adminRepositoryProvider).watchMetrics(),
);

final allUsersProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(adminRepositoryProvider).watchUsers(),
);

final userDonationCountsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(adminRepositoryProvider).watchDonationCountsByUser(),
);

final auditLogsProvider = StreamProvider<List<AuditEntry>>(
  (ref) => ref.watch(adminRepositoryProvider).watchAudit(),
);

final pendingSyncCountProvider = StreamProvider<int>(
  (ref) => ref.watch(syncServiceProvider).watchPendingCount(),
);

// ------------------------------------------------------------ Notifications
final notificationsProvider =
    StreamProvider.family<List<AppNotification>, String>(
      (ref, userId) =>
          ref.watch(notificationRepositoryProvider).watchForUser(userId),
    );

final unreadNotificationCountProvider = StreamProvider.family<int, String>(
  (ref, userId) =>
      ref.watch(notificationRepositoryProvider).watchUnreadCount(userId),
);
