import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../domain/models/auto_rule.dart';
import '../../domain/models/schedule.dart';
import '../../domain/scheduling/schedule_calculator.dart';
import '../db/app_database.dart';

class ScheduleRepository {
  ScheduleRepository(this._db);

  final AppDatabase _db;

  // ------------------------------------------------------------- Schedules
  Stream<List<DonationSchedule>> watchDonorSchedules(String donorId) =>
      _db.watch(() => listSchedules(donorId: donorId));

  Stream<List<DonationSchedule>> watchAllSchedules() =>
      _db.watch(listSchedules);

  Future<List<DonationSchedule>> listSchedules({String? donorId}) async {
    final rows = await _db.db.query(
      'schedules',
      where: donorId == null ? null : 'donor_id = ?',
      whereArgs: donorId == null ? null : [donorId],
      orderBy: "CASE status WHEN 'active' THEN 0 WHEN 'paused' THEN 1 ELSE 2 END, next_run_at ASC",
    );
    return rows.map(DonationSchedule.fromMap).toList();
  }

  Future<DonationSchedule?> findSchedule(String scheduleId) async {
    final rows = await _db.db.query(
      'schedules',
      where: 'id = ?',
      whereArgs: [scheduleId],
      limit: 1,
    );
    return rows.isEmpty ? null : DonationSchedule.fromMap(rows.first);
  }

  Future<List<DonationSchedule>> dueSchedules(DateTime at) async {
    final rows = await _db.db.query(
      'schedules',
      where: "status = 'active' AND next_run_at <= ?",
      whereArgs: [serializeDate(at)],
      orderBy: 'next_run_at ASC',
    );
    return rows.map(DonationSchedule.fromMap).toList();
  }

  Future<DonationSchedule> createSchedule({
    required String donorId,
    required String title,
    required ItemCategory category,
    required String description,
    required int quantity,
    required String unit,
    required String pickupAddress,
    required ScheduleRecurrence recurrence,
    required int timeMinutes,
    required DateTime startsOn,
    DateTime? endsOn,
    List<int> daysOfWeek = const <int>[],
    int? dayOfMonth,
    required bool autoMatch,
    required bool autoQueue,
    String? preferredNgoId,
    double? lat,
    double? lng,
  }) async {
    if (title.trim().isEmpty) {
      throw const AppException('Give the schedule a short title.');
    }
    if (quantity <= 0) {
      throw const AppException('Quantity must be greater than zero.');
    }

    final now = DateTime.now();
    final nextRun = ScheduleCalculator.nextRun(
      recurrence: recurrence,
      timeMinutes: timeMinutes,
      startsOn: startsOn,
      endsOn: endsOn,
      daysOfWeek: daysOfWeek,
      dayOfMonth: dayOfMonth,
      after: now.subtract(const Duration(minutes: 1)),
    );
    if (nextRun == null) {
      throw const AppException(
        'That schedule has no future run. Choose a later start date or end date.',
      );
    }

    final id = _db.newId();
    final schedule = DonationSchedule(
      id: id,
      donorId: donorId,
      title: title.trim(),
      category: category,
      description: description.trim(),
      quantity: quantity,
      unit: unit.trim().isEmpty ? 'items' : unit.trim(),
      pickupAddress: pickupAddress.trim(),
      recurrence: recurrence,
      timeMinutes: timeMinutes,
      startsOn: startsOn,
      endsOn: endsOn,
      nextRunAt: nextRun,
      status: ScheduleStatus.active,
      autoMatch: autoMatch,
      autoQueue: autoQueue,
      daysOfWeek: daysOfWeek,
      dayOfMonth: dayOfMonth,
      preferredNgoId: preferredNgoId,
      lat: lat,
      lng: lng,
      createdAt: now,
      updatedAt: now,
    );
    await _db.db.insert('schedules', schedule.toMap());
    await _db.enqueueSync(
      entityType: 'schedule',
      entityId: id,
      operation: 'upsert',
      payload: schedule.toMap(),
    );
    await _db.recordAudit(
      actorId: donorId,
      action: 'schedule.created',
      entityType: 'schedule',
      entityId: id,
      details: '$title · ${schedule.recurrence.label}.',
    );
    _db.notifyChanged();
    return schedule;
  }

  Future<void> updateSchedule(
    DonationSchedule schedule, {
    String? actorId,
  }) async {
    final nextRun = schedule.status == ScheduleStatus.active
        ? ScheduleCalculator.nextRunFor(
            schedule,
            DateTime.now().subtract(const Duration(minutes: 1)),
          )
        : null;
    final updated = DonationSchedule(
      id: schedule.id,
      donorId: schedule.donorId,
      title: schedule.title,
      category: schedule.category,
      description: schedule.description,
      quantity: schedule.quantity,
      unit: schedule.unit,
      pickupAddress: schedule.pickupAddress,
      recurrence: schedule.recurrence,
      timeMinutes: schedule.timeMinutes,
      startsOn: schedule.startsOn,
      endsOn: schedule.endsOn,
      nextRunAt: nextRun ?? schedule.nextRunAt,
      lastRunAt: schedule.lastRunAt,
      status: schedule.status,
      autoMatch: schedule.autoMatch,
      autoQueue: schedule.autoQueue,
      daysOfWeek: schedule.daysOfWeek,
      dayOfMonth: schedule.dayOfMonth,
      preferredNgoId: schedule.preferredNgoId,
      lat: schedule.lat,
      lng: schedule.lng,
      createdAt: schedule.createdAt,
      updatedAt: DateTime.now(),
    );
    await _db.db.update(
      'schedules',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [schedule.id],
    );
    await _db.enqueueSync(
      entityType: 'schedule',
      entityId: schedule.id,
      operation: 'upsert',
      payload: updated.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId ?? schedule.donorId,
      action: 'schedule.updated',
      entityType: 'schedule',
      entityId: schedule.id,
      details: '${schedule.title} updated.',
    );
    _db.notifyChanged();
  }

  Future<void> setStatus({
    required String scheduleId,
    required ScheduleStatus status,
    String? actorId,
  }) async {
    final schedule = await findSchedule(scheduleId);
    if (schedule == null) {
      throw const AppException('Schedule not found.');
    }

    DateTime nextRun = schedule.nextRunAt;
    if (status == ScheduleStatus.active) {
      final computed = ScheduleCalculator.nextRunFor(
        schedule,
        DateTime.now().subtract(const Duration(minutes: 1)),
      );
      if (computed == null) {
        throw const AppException(
          'This schedule has no remaining dates. Edit it before resuming.',
        );
      }
      nextRun = computed;
    }

    await _db.db.update(
      'schedules',
      {
        'status': status.name,
        'next_run_at': serializeDate(nextRun),
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [scheduleId],
    );
    await _db.enqueueRow(
      entityType: 'schedule',
      table: 'schedules',
      id: scheduleId,
    );
    await _db.recordAudit(
      actorId: actorId ?? schedule.donorId,
      action: 'schedule.${status.name}',
      entityType: 'schedule',
      entityId: scheduleId,
      details: '${schedule.title} is now ${status.label.toLowerCase()}.',
    );
    _db.notifyChanged();
  }

  Future<void> markRun(
    DonationSchedule schedule,
    DateTime runAt, {
    DateTime? nextAfter,
  }) async {
    final after = nextAfter ?? runAt.add(const Duration(seconds: 1));
    final next = ScheduleCalculator.nextRunFor(schedule, after);
    await _db.db.update(
      'schedules',
      {
        'last_run_at': serializeDate(runAt),
        'next_run_at': serializeDate(next ?? runAt),
        'status': next == null
            ? ScheduleStatus.completed.name
            : schedule.status.name,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [schedule.id],
    );
    await _db.enqueueRow(
      entityType: 'schedule',
      table: 'schedules',
      id: schedule.id,
    );
    _db.notifyChanged();
  }

  Future<void> deleteSchedule(String scheduleId, {String? actorId}) async {
    await _db.db.delete(
      'schedules',
      where: 'id = ?',
      whereArgs: [scheduleId],
    );
    await _db.enqueueDelete(
      entityType: 'schedule',
      entityId: scheduleId,
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'schedule.deleted',
      entityType: 'schedule',
      entityId: scheduleId,
    );
    _db.notifyChanged();
  }

  // ------------------------------------------------------------ Auto rules
  Stream<List<AutoRule>> watchAutoRules(String donorId) =>
      _db.watch(() => listAutoRules(donorId: donorId));

  Future<List<AutoRule>> listAutoRules({String? donorId}) async {
    final rows = await _db.db.query(
      'auto_rules',
      where: donorId == null ? null : 'donor_id = ?',
      whereArgs: donorId == null ? null : [donorId],
      orderBy: 'created_at DESC',
    );
    return rows.map(AutoRule.fromMap).toList();
  }

  Future<List<AutoRule>> enabledAutoRules() async {
    final rows = await _db.db.query(
      'auto_rules',
      where: 'enabled = 1',
      orderBy: 'created_at ASC',
    );
    return rows.map(AutoRule.fromMap).toList();
  }

  Future<AutoRule> createAutoRule({
    required String donorId,
    required String name,
    required ItemCategory category,
    required int minQuantity,
    required Urgency minUrgency,
    required double maxDistanceKm,
    required int monthlyLimit,
    required bool autoQueue,
    bool notifyOnly = false,
  }) async {
    if (name.trim().isEmpty) {
      throw const AppException('Give the rule a short name.');
    }
    final now = DateTime.now();
    final rule = AutoRule(
      id: _db.newId(),
      donorId: donorId,
      name: name.trim(),
      enabled: true,
      category: category,
      minQuantity: minQuantity.clamp(1, 10000),
      minUrgency: minUrgency,
      maxDistanceKm: maxDistanceKm.clamp(1, 500),
      monthlyLimit: monthlyLimit.clamp(1, 31),
      monthKey: _monthKey(now),
      monthCount: 0,
      autoQueue: autoQueue,
      notifyOnly: notifyOnly,
      createdAt: now,
      updatedAt: now,
    );
    await _db.db.insert('auto_rules', rule.toMap());
    await _db.enqueueSync(
      entityType: 'auto_rule',
      entityId: rule.id,
      operation: 'upsert',
      payload: rule.toMap(),
    );
    await _db.recordAudit(
      actorId: donorId,
      action: 'auto_rule.created',
      entityType: 'auto_rule',
      entityId: rule.id,
      details: rule.name,
    );
    _db.notifyChanged();
    return rule;
  }

  Future<void> updateAutoRule(AutoRule rule, {String? actorId}) async {
    final updated = AutoRule(
      id: rule.id,
      donorId: rule.donorId,
      name: rule.name,
      enabled: rule.enabled,
      category: rule.category,
      minQuantity: rule.minQuantity,
      minUrgency: rule.minUrgency,
      maxDistanceKm: rule.maxDistanceKm,
      monthlyLimit: rule.monthlyLimit,
      monthKey: rule.monthKey,
      monthCount: rule.monthCount,
      autoQueue: rule.autoQueue,
      notifyOnly: rule.notifyOnly,
      createdAt: rule.createdAt,
      updatedAt: DateTime.now(),
    );
    await _db.db.update(
      'auto_rules',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
    await _db.enqueueSync(
      entityType: 'auto_rule',
      entityId: rule.id,
      operation: 'upsert',
      payload: updated.toMap(),
    );
    await _db.recordAudit(
      actorId: actorId ?? rule.donorId,
      action: 'auto_rule.updated',
      entityType: 'auto_rule',
      entityId: rule.id,
      details: rule.name,
    );
    _db.notifyChanged();
  }

  Future<void> setAutoRuleEnabled({
    required String ruleId,
    required bool enabled,
    String? actorId,
  }) async {
    await _db.db.update(
      'auto_rules',
      {'enabled': enabled ? 1 : 0, 'updated_at': serializeDate(DateTime.now())},
      where: 'id = ?',
      whereArgs: [ruleId],
    );
    await _db.enqueueRow(
      entityType: 'auto_rule',
      table: 'auto_rules',
      id: ruleId,
    );
    _db.notifyChanged();
    await _db.recordAudit(
      actorId: actorId,
      action: enabled ? 'auto_rule.enabled' : 'auto_rule.disabled',
      entityType: 'auto_rule',
      entityId: ruleId,
    );
  }

  Future<void> deleteAutoRule(String ruleId, {String? actorId}) async {
    await _db.db.delete(
      'auto_rules',
      where: 'id = ?',
      whereArgs: [ruleId],
    );
    await _db.enqueueDelete(
      entityType: 'auto_rule',
      entityId: ruleId,
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'auto_rule.deleted',
      entityType: 'auto_rule',
      entityId: ruleId,
    );
    _db.notifyChanged();
  }

  Future<void> incrementRuleUsage(AutoRule rule, DateTime now) async {
    final key = _monthKey(now);
    final count = rule.monthKey == key ? rule.monthCount + 1 : 1;
    await _db.db.update(
      'auto_rules',
      {
        'month_key': key,
        'month_count': count,
        'updated_at': serializeDate(now),
      },
      where: 'id = ?',
      whereArgs: [rule.id],
    );
    await _db.enqueueRow(
      entityType: 'auto_rule',
      table: 'auto_rules',
      id: rule.id,
    );
    _db.notifyChanged();
  }

  String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
}
