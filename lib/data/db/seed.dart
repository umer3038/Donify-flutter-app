import 'package:sqflite_common/sqlite_api.dart';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/hash_runner.dart';
import '../../core/hashing.dart';

/// Idempotent demo data so every new install has a coherent, browsable state.
///
/// Returns `true` when this call inserted the demo rows, so the caller can
/// queue them for remote sync.
Future<bool> seedDemoData(Database db, String Function() newId) async {
  final alreadySeeded = await db.query(
    'app_meta',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: ['seeded'],
    limit: 1,
  );
  if (alreadySeeded.isNotEmpty) return false;

  final now = DateTime.now();
  final nowIso = serializeDate(now);
  final iterations = currentPasswordIterations;
  const recoveryQuestion = 'What city is Donify based in?';

  await db.transaction((txn) async {
    // ---------------------------------------------------------------- NGOs
    await txn.insert('ngos', {
      'id': 'ngo-hope',
      'name': 'Hope NGO',
      'description':
          'Runs community kitchens and a weekly food bank for families in downtown Accra.',
      'cause_category': ItemCategory.food.name,
      'address': '18 Unity Road, Accra',
      'lat': 5.6185,
      'lng': -0.1725,
      'verification_status': VerificationStatus.verified.name,
      'contact_email': 'hope_ngo@donify.org',
      'active': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 240))),
      'updated_at': nowIso,
    });
    await txn.insert('ngos', {
      'id': 'ngo-warm',
      'name': 'Warm Hearts Foundation',
      'description':
          'Collects winter clothing and blankets for shelters and street outreach.',
      'cause_category': ItemCategory.clothing.name,
      'address': '7 Cedar Lane, Accra',
      'lat': 5.6300,
      'lng': -0.1610,
      'verification_status': VerificationStatus.verified.name,
      'contact_email': 'warm_ngo@donify.org',
      'active': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 200))),
      'updated_at': nowIso,
    });
    await txn.insert('ngos', {
      'id': 'ngo-green',
      'name': 'Green Steps Collective',
      'description':
          'Supplies schools and clinics with learning materials, hygiene kits and essentials.',
      'cause_category': ItemCategory.essentials.name,
      'address': '42 Palm Avenue, Accra',
      'lat': 5.6450,
      'lng': -0.1420,
      'verification_status': VerificationStatus.verified.name,
      'contact_email': 'green_ngo@donify.org',
      'active': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 180))),
      'updated_at': nowIso,
    });
    await txn.insert('ngos', {
      'id': 'ngo-bright',
      'name': 'Bright Futures Trust',
      'description':
          'A new literacy programme awaiting verification before receiving donations.',
      'cause_category': ItemCategory.education.name,
      'address': '3 Scholar Close, Accra',
      'lat': 5.6100,
      'lng': -0.1800,
      'verification_status': VerificationStatus.pending.name,
      'contact_email': 'bright@donify.org',
      'active': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 12))),
      'updated_at': nowIso,
    });

    // --------------------------------------------------------------- Users
    Future<void> insertUser({
      required String id,
      required String name,
      required String email,
      required String password,
      required UserRole role,
      String? ngoId,
      String? address,
      double? lat,
      double? lng,
      AccountStatus status = AccountStatus.active,
    }) async {
      final salt = generateSalt();
      final answerSalt = generateSalt();
      final passwordHash = await hashPasswordInBackground(
        password,
        salt,
        iterations,
      );
      final answerHash = await hashPasswordInBackground(
        'accra',
        answerSalt,
        iterations,
      );
      await txn.insert('users', {
        'id': id,
        'name': name,
        'email': email,
        'password_hash': passwordHash,
        'password_salt': salt,
        'password_iterations': iterations,
        'failed_attempts': 0,
        'locked_until': null,
        'recovery_question': recoveryQuestion,
        'recovery_answer_hash': answerHash,
        'recovery_answer_salt': answerSalt,
        'role': role.name,
        'ngo_id': ngoId,
        'phone': null,
        'address': address,
        'lat': lat,
        'lng': lng,
        'status': status.name,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
    }

    await insertUser(
      id: 'user-sarah',
      name: 'Sarah',
      email: 'donor@donify.org',
      password: 'pass123',
      role: UserRole.donor,
      address: '12 Green Street, Downtown',
      lat: 5.6037,
      lng: -0.1870,
    );
    await insertUser(
      id: 'user-daniel',
      name: 'Daniel Mensah',
      email: 'daniel@donify.org',
      password: 'pass123',
      role: UserRole.donor,
      address: '89 Market Road, Accra',
      lat: 5.5980,
      lng: -0.2010,
    );
    await insertUser(
      id: 'user-grace',
      name: 'Grace Owusu',
      email: 'hope_ngo@donify.org',
      password: 'pass123',
      role: UserRole.ngoAdmin,
      ngoId: 'ngo-hope',
      address: '18 Unity Road, Accra',
      lat: 5.6185,
      lng: -0.1725,
    );
    await insertUser(
      id: 'user-ama',
      name: 'Ama Boateng',
      email: 'warm_ngo@donify.org',
      password: 'pass123',
      role: UserRole.ngoAdmin,
      ngoId: 'ngo-warm',
      address: '7 Cedar Lane, Accra',
      lat: 5.6300,
      lng: -0.1610,
    );
    await insertUser(
      id: 'user-kwame',
      name: 'Kwame Asare',
      email: 'green_ngo@donify.org',
      password: 'pass123',
      role: UserRole.ngoAdmin,
      ngoId: 'ngo-green',
      address: '42 Palm Avenue, Accra',
      lat: 5.6450,
      lng: -0.1420,
    );
    await insertUser(
      id: 'user-bright',
      name: 'Esi Tetteh',
      email: 'bright@donify.org',
      password: 'pass123',
      role: UserRole.ngoAdmin,
      ngoId: 'ngo-bright',
      address: '3 Scholar Close, Accra',
      lat: 5.6100,
      lng: -0.1800,
    );
    await insertUser(
      id: 'user-admin',
      name: 'Platform Admin',
      email: 'admin@donify.org',
      password: 'admin123',
      role: UserRole.admin,
    );

    // ------------------------------------------------------------ Requests
    Future<void> insertRequest({
      required String id,
      required String ngoId,
      required String title,
      required ItemCategory category,
      required int requested,
      required int fulfilled,
      required String unit,
      required Urgency urgency,
      required String description,
      required int neededInDays,
      RequestStatus status = RequestStatus.open,
    }) async {
      await txn.insert('ngo_requests', {
        'id': id,
        'ngo_id': ngoId,
        'title': title,
        'category': category.name,
        'description': description,
        'quantity_requested': requested,
        'quantity_fulfilled': fulfilled,
        'unit': unit,
        'urgency': urgency.name,
        'needed_by': serializeDate(now.add(Duration(days: neededInDays))),
        'status': status.name,
        'created_at': serializeDate(now.subtract(Duration(days: neededInDays))),
        'updated_at': nowIso,
      });
    }

    await insertRequest(
      id: 'req-food',
      ngoId: 'ngo-hope',
      title: 'Hot meal boxes for the community kitchen',
      category: ItemCategory.food,
      requested: 30,
      fulfilled: 28,
      unit: 'meal boxes',
      urgency: Urgency.critical,
      description:
          'We are serving 120 people this week and need ready-to-eat meal boxes by Friday.',
      neededInDays: 2,
      status: RequestStatus.partiallyFulfilled,
    );
    await insertRequest(
      id: 'req-water',
      ngoId: 'ngo-hope',
      title: 'Bottled water packs',
      category: ItemCategory.food,
      requested: 50,
      fulfilled: 10,
      unit: 'packs',
      urgency: Urgency.high,
      description: 'Safe drinking water for the weekend outreach team.',
      neededInDays: 3,
    );
    await insertRequest(
      id: 'req-jackets',
      ngoId: 'ngo-warm',
      title: 'Winter jackets for shelter residents',
      category: ItemCategory.clothing,
      requested: 20,
      fulfilled: 4,
      unit: 'jackets',
      urgency: Urgency.high,
      description:
          'Adult sizes are most useful. Gently used jackets in good condition are welcome.',
      neededInDays: 5,
    );
    await insertRequest(
      id: 'req-blankets',
      ngoId: 'ngo-warm',
      title: 'Warm blankets',
      category: ItemCategory.clothing,
      requested: 15,
      fulfilled: 0,
      unit: 'blankets',
      urgency: Urgency.normal,
      description: 'Clean blankets for the overnight shelter.',
      neededInDays: 9,
    );
    await insertRequest(
      id: 'req-school',
      ngoId: 'ngo-green',
      title: 'School supply packs',
      category: ItemCategory.education,
      requested: 40,
      fulfilled: 12,
      unit: 'packs',
      urgency: Urgency.normal,
      description:
          'Exercise books, pencils and erasers packed for primary school pupils.',
      neededInDays: 6,
    );
    await insertRequest(
      id: 'req-hygiene',
      ngoId: 'ngo-green',
      title: 'Hygiene kits',
      category: ItemCategory.hygiene,
      requested: 25,
      fulfilled: 0,
      unit: 'kits',
      urgency: Urgency.high,
      description: 'Soap, toothpaste and sanitary supplies for a clinic drive.',
      neededInDays: 4,
    );
    await insertRequest(
      id: 'req-books',
      ngoId: 'ngo-bright',
      title: 'Reading books for the literacy club',
      category: ItemCategory.education,
      requested: 60,
      fulfilled: 0,
      unit: 'books',
      urgency: Urgency.low,
      description:
          'Pending verification. Books for ages 6–11 will be collected once approved.',
      neededInDays: 14,
    );

    // ----------------------------------------------------------- Donations
    await txn.insert('donations', {
      'id': 'don-food-active',
      'donor_id': 'user-sarah',
      'title': 'Packed meal boxes',
      'category': ItemCategory.food.name,
      'description': '20 ready-to-eat meal boxes, packed this morning.',
      'quantity': 20,
      'unit': 'meal boxes',
      'condition': 'Freshly packed',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'status': DonationStatus.awaitingPickup.name,
      'source': DonationSource.manual.name,
      'preferred_ngo_id': 'ngo-hope',
      'assigned_ngo_id': 'ngo-hope',
      'request_id': 'req-food',
      'schedule_id': null,
      'scheduled_for': null,
      'handoff_expires_at': serializeDate(
        now.add(const Duration(hours: 1, minutes: 40)),
      ),
      'created_at': serializeDate(now.subtract(const Duration(hours: 2))),
      'updated_at': nowIso,
    });
    await txn.insert('donations', {
      'id': 'don-jackets',
      'donor_id': 'user-sarah',
      'title': 'Winter jackets',
      'category': ItemCategory.clothing.name,
      'description': 'Six clean adult jackets in good condition.',
      'quantity': 6,
      'unit': 'jackets',
      'condition': 'Good',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'status': DonationStatus.completed.name,
      'source': DonationSource.manual.name,
      'assigned_ngo_id': 'ngo-warm',
      'request_id': 'req-jackets',
      'handoff_expires_at': null,
      'created_at': serializeDate(now.subtract(const Duration(days: 32))),
      'updated_at': serializeDate(now.subtract(const Duration(days: 30))),
    });
    await txn.insert('donations', {
      'id': 'don-school',
      'donor_id': 'user-sarah',
      'title': 'School supplies',
      'category': ItemCategory.education.name,
      'description': 'Fifteen prepared school supply packs.',
      'quantity': 15,
      'unit': 'packs',
      'condition': 'New',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'status': DonationStatus.completed.name,
      'source': DonationSource.manual.name,
      'assigned_ngo_id': 'ngo-green',
      'request_id': 'req-school',
      'handoff_expires_at': null,
      'created_at': serializeDate(now.subtract(const Duration(days: 49))),
      'updated_at': serializeDate(now.subtract(const Duration(days: 47))),
    });
    await txn.insert('donations', {
      'id': 'don-water-cancelled',
      'donor_id': 'user-sarah',
      'title': 'Bottled water',
      'category': ItemCategory.essentials.name,
      'description': 'Cancelled because the pickup address changed.',
      'quantity': 10,
      'unit': 'packs',
      'condition': 'New',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'status': DonationStatus.cancelled.name,
      'source': DonationSource.manual.name,
      'handoff_expires_at': null,
      'created_at': serializeDate(now.subtract(const Duration(days: 12))),
      'updated_at': serializeDate(now.subtract(const Duration(days: 11))),
    });

    // ----------------------------------------------------------- Schedules
    final nextMonday = _nextWeekday(DateTime.monday, 9 * 60, now);
    final nextMonthFirst = DateTime(now.year, now.month + 1, 1, 10);
    await txn.insert('schedules', {
      'id': 'sch-weekly',
      'donor_id': 'user-sarah',
      'title': 'Weekly packed meals',
      'category': ItemCategory.food.name,
      'description': 'Ten meal boxes delivered every Monday morning.',
      'quantity': 10,
      'unit': 'meal boxes',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'recurrence': ScheduleRecurrence.weekly.name,
      'days_of_week': '${DateTime.monday}',
      'day_of_month': null,
      'time_minutes': 9 * 60,
      'starts_on': serializeDate(now.subtract(const Duration(days: 21))),
      'ends_on': null,
      'next_run_at': serializeDate(nextMonday),
      'last_run_at': serializeDate(nextMonday.subtract(const Duration(days: 7))),
      'status': ScheduleStatus.active.name,
      'auto_match': 1,
      'auto_queue': 0,
      'preferred_ngo_id': 'ngo-hope',
      'created_at': serializeDate(now.subtract(const Duration(days: 21))),
      'updated_at': nowIso,
    });
    await txn.insert('schedules', {
      'id': 'sch-monthly',
      'donor_id': 'user-sarah',
      'title': 'Monthly clothing drop-off',
      'category': ItemCategory.clothing.name,
      'description': 'Five items of warm clothing on the first of each month.',
      'quantity': 5,
      'unit': 'items',
      'pickup_address': '12 Green Street, Downtown',
      'lat': 5.6037,
      'lng': -0.1870,
      'recurrence': ScheduleRecurrence.monthly.name,
      'days_of_week': '',
      'day_of_month': 1,
      'time_minutes': 10 * 60,
      'starts_on': serializeDate(now.subtract(const Duration(days: 60))),
      'ends_on': null,
      'next_run_at': serializeDate(nextMonthFirst),
      'last_run_at': null,
      'status': ScheduleStatus.paused.name,
      'auto_match': 1,
      'auto_queue': 1,
      'preferred_ngo_id': 'ngo-warm',
      'created_at': serializeDate(now.subtract(const Duration(days: 60))),
      'updated_at': nowIso,
    });

    // ---------------------------------------------------------- Auto rules
    await txn.insert('auto_rules', {
      'id': 'rule-medical',
      'donor_id': 'user-sarah',
      'name': 'Medical supply watch',
      'enabled': 1,
      'category': ItemCategory.medical.name,
      'min_quantity': 5,
      'min_urgency': Urgency.high.name,
      'max_distance_km': 15.0,
      'monthly_limit': 4,
      'month_key': _monthKey(now),
      'month_count': 0,
      'auto_queue': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 8))),
      'updated_at': nowIso,
    });
    await txn.insert('auto_rules', {
      'id': 'rule-food',
      'donor_id': 'user-sarah',
      'name': 'Urgent food response',
      'enabled': 0,
      'category': ItemCategory.food.name,
      'min_quantity': 10,
      'min_urgency': Urgency.high.name,
      'max_distance_km': 10.0,
      'monthly_limit': 2,
      'month_key': _monthKey(now),
      'month_count': 1,
      'auto_queue': 1,
      'created_at': serializeDate(now.subtract(const Duration(days: 20))),
      'updated_at': nowIso,
    });

    // ------------------------------------------------------------- Matches
    await txn.insert('matches', {
      'id': 'match-seed-food',
      'donation_id': 'don-food-active',
      'ngo_request_id': 'req-food',
      'ngo_id': 'ngo-hope',
      'score': 0.93,
      'reasons':
          'Food category match||Critical urgency||Covers 20 of 28 pledged||2.3 km away||Needed by '
              '${formatDate(now.add(const Duration(days: 2)))}',
      'status': MatchStatus.accepted.name,
      'created_at': nowIso,
    });

    // ------------------------------------------------------- Notifications
    Future<void> insertNotification({
      required String id,
      required String userId,
      required String title,
      required String body,
      required NotificationKind kind,
      String? entityType,
      String? entityId,
      DateTime? readAt,
      required DateTime createdAt,
    }) async {
      await txn.insert('notifications', {
        'id': id,
        'user_id': userId,
        'title': title,
        'body': body,
        'kind': kind.name,
        'entity_type': entityType,
        'entity_id': entityId,
        'read_at': serializeDate(readAt),
        'created_at': serializeDate(createdAt),
      });
    }

    await insertNotification(
      id: 'notif-welcome-sarah',
      userId: 'user-sarah',
      title: 'Welcome to Donify',
      body:
          'Your generosity is now connected to verified NGOs in your area.',
      kind: NotificationKind.system,
      readAt: now.subtract(const Duration(days: 1)),
      createdAt: now.subtract(const Duration(days: 2)),
    );
    await insertNotification(
      id: 'notif-handoff-sarah',
      userId: 'user-sarah',
      title: 'Handoff window open',
      body:
          'Hope NGO is expecting your packed meal boxes. Confirm the drop-off before the timer ends.',
      kind: NotificationKind.donation,
      entityType: 'donation',
      entityId: 'don-food-active',
      createdAt: now.subtract(const Duration(minutes: 20)),
    );
    await insertNotification(
      id: 'notif-assigned-hope',
      userId: 'user-grace',
      title: 'New donation assigned',
      body:
          'Sarah is bringing 20 meal boxes for "Hot meal boxes for the community kitchen".',
      kind: NotificationKind.donation,
      entityType: 'donation',
      entityId: 'don-food-active',
      createdAt: now.subtract(const Duration(minutes: 20)),
    );
    await insertNotification(
      id: 'notif-application-admin',
      userId: 'user-admin',
      title: 'NGO application awaiting review',
      body: 'Bright Futures Trust submitted an application to join Donify.',
      kind: NotificationKind.account,
      entityType: 'ngo',
      entityId: 'ngo-bright',
      createdAt: now.subtract(const Duration(days: 12)),
    );

    // --------------------------------------------------------------- Audit
    await txn.insert('audit_logs', {
      'id': newId(),
      'actor_id': 'user-admin',
      'action': 'ngo.verified',
      'entity_type': 'ngo',
      'entity_id': 'ngo-hope',
      'details': 'Hope NGO approved as a verified partner.',
      'created_at': serializeDate(now.subtract(const Duration(days: 21))),
    });
    await txn.insert('audit_logs', {
      'id': newId(),
      'actor_id': 'user-admin',
      'action': 'ngo.pending',
      'entity_type': 'ngo',
      'entity_id': 'ngo-bright',
      'details': 'Bright Futures Trust submitted an application for review.',
      'created_at': serializeDate(now.subtract(const Duration(days: 12))),
    });
    await txn.insert('audit_logs', {
      'id': newId(),
      'actor_id': 'user-sarah',
      'action': 'donation.completed',
      'entity_type': 'donation',
      'entity_id': 'don-jackets',
      'details': 'Winter jackets handed off to Warm Hearts Foundation.',
      'created_at': serializeDate(now.subtract(const Duration(days: 30))),
    });

    // ---------------------------------------------------------------- Meta
    await txn.insert('app_meta', {'key': 'seeded', 'value': '1'});
    await txn.insert('app_meta', {'key': 'seeded_at', 'value': nowIso});
  });
  return true;
}

DateTime _nextWeekday(int weekday, int minutes, DateTime from) {
  var candidate = DateTime(
    from.year,
    from.month,
    from.day,
    minutes ~/ 60,
    minutes % 60,
  );
  while (candidate.weekday != weekday || !candidate.isAfter(from)) {
    final next = candidate.add(const Duration(days: 1));
    candidate = DateTime(
      next.year,
      next.month,
      next.day,
      minutes ~/ 60,
      minutes % 60,
    );
  }
  return candidate;
}

String _monthKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';
