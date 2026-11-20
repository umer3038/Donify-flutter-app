import 'package:flutter_application_1/core/enums.dart';
import 'package:flutter_application_1/core/formatting.dart';
import 'package:flutter_application_1/data/db/app_database.dart';
import 'package:flutter_application_1/data/repositories/donation_repository.dart';
import 'package:flutter_application_1/data/repositories/ngo_repository.dart';
import 'package:flutter_application_1/data/repositories/schedule_repository.dart';
import 'package:flutter_application_1/domain/automation/automation_engine.dart';
import 'package:flutter_application_1/domain/matching/matching_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late DonationRepository donations;
  late ScheduleRepository schedules;
  late AutomationEngine engine;

  setUp(() async {
    database = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    const matching = MatchingService();
    donations = DonationRepository(database, matching);
    schedules = ScheduleRepository(database);
    engine = AutomationEngine(
      database: database,
      donations: donations,
      schedules: schedules,
      ngos: NgoRepository(database),
      matching: matching,
    );
    // Keep these tests focused on schedules: auto rules have their own
    // cooldown/limit behaviour and would add background donations.
    await database.db.update('auto_rules', {'enabled': 0});
  });

  tearDown(() => database.close());

  Future<String> scheduleFor(String title) async {
    final schedule = await schedules.createSchedule(
      donorId: 'user-sarah',
      title: title,
      category: ItemCategory.food,
      description: 'Automation test schedule.',
      quantity: 5,
      unit: 'meal boxes',
      pickupAddress: '12 Ring Road, Accra',
      recurrence: ScheduleRecurrence.daily,
      timeMinutes: 9 * 60,
      startsOn: DateTime.now(),
      autoMatch: true,
      autoQueue: true,
      lat: 5.6037,
      lng: -0.1870,
    );
    return schedule.id;
  }

  Future<void> makeDue(String scheduleId) async {
    await database.db.update(
      'schedules',
      {
        'next_run_at': serializeDate(
          DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      },
      where: 'id = ?',
      whereArgs: [scheduleId],
    );
  }

  Future<int> donationCount(String scheduleId) async {
    final rows = await database.db.rawQuery(
      'SELECT COUNT(*) AS count FROM donations WHERE schedule_id = ?',
      [scheduleId],
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  test('runDue materialises a due schedule once and advances it', () async {
    final scheduleId = await scheduleFor('Daily breakfast boxes');
    await makeDue(scheduleId);

    final first = await engine.runDue();
    expect(first.schedulesProcessed, 1);
    expect(await donationCount(scheduleId), 1);

    final updated = await schedules.findSchedule(scheduleId);
    expect(updated!.nextRunAt.isAfter(DateTime.now()), isTrue);
    expect(updated.lastRunAt, isNotNull);

    final second = await engine.runDue();
    expect(second.schedulesProcessed, 0);
    expect(await donationCount(scheduleId), 1);
  });

  test('duplicate schedule runs cannot create two donations for one slot', () async {
    final scheduleId = await scheduleFor('Daily breakfast boxes');
    await makeDue(scheduleId);
    final schedule = await schedules.findSchedule(scheduleId);

    await donations.createFromSchedule(schedule!);
    await expectLater(
      donations.createFromSchedule(schedule),
      throwsA(isA<DatabaseException>()),
    );
    expect(await donationCount(scheduleId), 1);
  });

  test('manual "generate now" runs never collide with the scheduled slot', () async {
    final scheduleId = await scheduleFor('Manual run boxes');

    final first = await engine.runScheduleNow(scheduleId);
    final second = await engine.runScheduleNow(scheduleId);

    expect(first, isNotNull);
    expect(second, isNotNull);
    expect(first, isNot(second));
    expect(await donationCount(scheduleId), 2);
  });

  test('schedule writes are queued for sync and audited', () async {
    final scheduleId = await scheduleFor('Audit trail boxes');

    final outbox = await database.db.query(
      'sync_outbox',
      where: 'entity_id = ?',
      whereArgs: [scheduleId],
    );
    expect(outbox, hasLength(1));
    expect(outbox.single['operation'], 'upsert');

    final audit = await database.db.query(
      'audit_logs',
      where: 'entity_id = ?',
      whereArgs: [scheduleId],
    );
    expect(audit.map((row) => row['action']), contains('schedule.created'));
  });
}
