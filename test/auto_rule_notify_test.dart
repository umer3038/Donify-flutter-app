import 'package:donify/core/enums.dart';
import 'package:donify/data/db/app_database.dart';
import 'package:donify/data/repositories/donation_repository.dart';
import 'package:donify/data/repositories/ngo_repository.dart';
import 'package:donify/data/repositories/schedule_repository.dart';
import 'package:donify/domain/automation/automation_engine.dart';
import 'package:donify/domain/matching/matching_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/seeded_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late ScheduleRepository schedules;
  late AutomationEngine engine;

  setUp(() async {
    database = await openSeededDatabase(factory: databaseFactoryFfi);
    const matching = MatchingService();
    final donations = DonationRepository(database, matching);
    schedules = ScheduleRepository(database);
    engine = AutomationEngine(
      database: database,
      donations: donations,
      schedules: schedules,
      ngos: NgoRepository(database),
      matching: matching,
    );
    // The tests below create the only rule they need.
    await database.db.update('auto_rules', {'enabled': 0});
  });

  tearDown(() => database.close());

  Future<String> notifyRule() async {
    final rule = await schedules.createAutoRule(
      donorId: 'user-sarah',
      name: 'Food for the week',
      category: ItemCategory.food,
      minQuantity: 5,
      minUrgency: Urgency.low,
      maxDistanceKm: 100,
      monthlyLimit: 4,
      autoQueue: true,
      notifyOnly: true,
    );
    return rule.id;
  }

  Future<int> countRows(String table, {String? where, List<Object?>? args}) async {
    final rows = await database.db.rawQuery(
      'SELECT COUNT(*) AS count FROM $table${where == null ? '' : ' WHERE $where'}',
      args,
    );
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  test('a notify-only rule sends one note and creates no donation', () async {
    final ruleId = await notifyRule();
    final before = await countRows('donations');

    final report = await engine.runDue();

    expect(report.notificationsSent, 1);
    expect(report.donationsCreated, 0);
    expect(await countRows('donations'), before);
    expect(await countRows('donations', where: 'source = ?', args: ['autoRule']), 0);

    final notes = await database.db.query(
      'notifications',
      where: "entity_type = 'auto_rule' AND entity_id = ?",
      whereArgs: [ruleId],
    );
    expect(notes, hasLength(1));
    expect(notes.single['title'], contains('fit your rule'));
    expect(notes.single['body'], contains('Donate now?'));

    // The same day must not send a copy on the next one-minute pass.
    final again = await engine.runDue();
    expect(again.notificationsSent, 0);
    expect(
      await countRows(
        'notifications',
        where: "entity_type = 'auto_rule' AND entity_id = ?",
        args: [ruleId],
      ),
      1,
    );
  });

  test('the preview reports the match and writes nothing', () async {
    final ruleId = await notifyRule();
    final rules = await schedules.listAutoRules(donorId: 'user-sarah');
    final rule = rules.firstWhere((item) => item.id == ruleId);
    final notesBefore = await countRows('notifications');
    final donationsBefore = await countRows('donations');

    final preview = await engine.previewRule(rule);

    expect(preview.action, RuleAction.notify);
    expect(preview.fittingRequests, greaterThan(0));
    expect(preview.ngoName, isNotNull);
    expect(preview.blockedReason, isNull);
    expect(await countRows('notifications'), notesBefore);
    expect(await countRows('donations'), donationsBefore);
  });

  test('a queued rule still creates one donation', () async {
    await schedules.createAutoRule(
      donorId: 'user-sarah',
      name: 'Queue food',
      category: ItemCategory.food,
      minQuantity: 5,
      minUrgency: Urgency.low,
      maxDistanceKm: 100,
      monthlyLimit: 4,
      autoQueue: true,
    );

    final report = await engine.runDue();

    expect(report.donationsCreated, 1);
    expect(report.notificationsSent, 0);
    expect(await countRows('donations', where: 'source = ?', args: ['autoRule']), 1);
  });
}
