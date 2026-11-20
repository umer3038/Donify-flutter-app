import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/donation_repository.dart';
import '../../data/repositories/ngo_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../matching/matching_service.dart';
import '../models/match.dart';

class AutomationReport {
  const AutomationReport({
    required this.ranAt,
    required this.donationsCreated,
    required this.rulesTriggered,
    required this.schedulesProcessed,
  });

  final DateTime ranAt;
  final int donationsCreated;
  final int rulesTriggered;
  final int schedulesProcessed;

  static AutomationReport empty() => AutomationReport(
    ranAt: DateTime.now(),
    donationsCreated: 0,
    rulesTriggered: 0,
    schedulesProcessed: 0,
  );
}

/// Evaluates due schedules and auto-donation rules.
///
/// Runs on app launch, on resume, on a foreground tick, and from explicit
/// "run now" actions. It is intentionally idempotent: a schedule run is keyed
/// by (scheduleId, scheduledFor) and auto rules have a 24 hour cooldown.
class AutomationEngine {
  AutomationEngine({
    required this.database,
    required this.donations,
    required this.schedules,
    required this.ngos,
    required this.matching,
  });

  final AppDatabase database;
  final DonationRepository donations;
  final ScheduleRepository schedules;
  final NgoRepository ngos;
  final MatchingService matching;

  Future<AutomationReport> runDue({DateTime? now}) async {
    final at = now ?? DateTime.now();
    var created = 0;
    var rulesTriggered = 0;
    var processed = 0;

    // Abandoned handoffs must return to the pool before new work is created.
    await donations.expireStaleHandoffs(now: at);

    final due = await schedules.dueSchedules(at);
    for (final schedule in due) {
      if (!schedule.isActive) continue;
      final alreadyCreated = await donations.hasDonationForRun(
        schedule.id,
        schedule.nextRunAt,
      );
      if (!alreadyCreated) {
        final donation = await donations.createFromSchedule(schedule);
        if (donation != null) created++;
      }
      await schedules.markRun(schedule, schedule.nextRunAt, nextAfter: at);
      processed++;
    }

    for (final rule in await schedules.enabledAutoRules()) {
      if (!rule.enabled) continue;

      final monthKey = _monthKey(at);
      final used = rule.monthKey == monthKey ? rule.monthCount : 0;
      if (used >= rule.monthlyLimit) continue;
      if (await _onCooldown(rule.id, at)) continue;

      final donorRows = await database.db.query(
        'users',
        columns: ['name', 'address', 'lat', 'lng'],
        where: 'id = ?',
        whereArgs: [rule.donorId],
        limit: 1,
      );
      if (donorRows.isEmpty) continue;
      final donor = donorRows.first;

      final requests = await ngos.listRequestViews(
        openOnly: true,
        category: rule.category,
      );
      final eligible = requests
          .where(
            (view) => view.request.urgency.weight >= rule.minUrgency.weight,
          )
          .toList();
      if (eligible.isEmpty) continue;

      final matches = matching.rank(
        donation: DonationDraft(
          category: rule.category,
          title: rule.name,
          description: 'Automatically queued by the "${rule.name}" rule.',
          quantity: rule.minQuantity,
          unit: 'items',
          lat: (donor['lat'] as num?)?.toDouble(),
          lng: (donor['lng'] as num?)?.toDouble(),
        ),
        requests: eligible,
        maxDistanceKm: rule.maxDistanceKm,
      );
      if (matches.isEmpty) continue;

      final best = matches.first;
      await donations.createDonation(
        donorId: rule.donorId,
        title: rule.name,
        category: rule.category,
        description:
            'Auto-queued for ${best.ngo.name}: ${best.request.title}. '
            '${best.reasons.take(2).join(' · ')}',
        quantity: rule.minQuantity,
        unit: best.request.unit,
        pickupAddress: (donor['address'] as String?) ?? '',
        lat: (donor['lat'] as num?)?.toDouble(),
        lng: (donor['lng'] as num?)?.toDouble(),
        status: rule.autoQueue ? DonationStatus.queued : DonationStatus.draft,
        source: DonationSource.autoRule,
        preferredNgoId: best.ngo.id,
        actorId: rule.donorId,
      );
      await schedules.incrementRuleUsage(rule, at);
      await database.addNotification(
        userId: rule.donorId,
        title: 'Auto-donation queued',
        body:
            '${rule.name} queued ${rule.minQuantity} ${best.request.unit} '
            'for ${best.ngo.name}.',
        kind: NotificationKind.schedule,
      );
      await database.recordAudit(
        actorId: rule.donorId,
        action: 'automation.queued',
        entityType: 'auto_rule',
        entityId: rule.id,
        details:
            '${rule.name} queued ${rule.minQuantity} ${best.request.unit} '
            'for ${best.ngo.name} (match ${best.scorePercent}%).',
      );
      created++;
      rulesTriggered++;
    }

    database.notifyChanged();
    return AutomationReport(
      ranAt: at,
      donationsCreated: created,
      rulesTriggered: rulesTriggered,
      schedulesProcessed: processed,
    );
  }

  Future<String?> runScheduleNow(
    String scheduleId, {
    String? actorId,
  }) async {
    final schedule = await schedules.findSchedule(scheduleId);
    if (schedule == null) return null;
    final ranAt = DateTime.now();
    final donation = await donations.createFromSchedule(
      schedule,
      actorId: actorId,
      scheduledFor: ranAt,
    );
    await schedules.markRun(schedule, ranAt, nextAfter: ranAt);
    return donation?.id;
  }

  Future<bool> _onCooldown(String ruleId, DateTime now) async {
    final since = serializeDate(now.subtract(const Duration(hours: 24)));
    final rows = await database.db.query(
      'audit_logs',
      columns: ['id'],
      where:
          "action = 'automation.queued' AND entity_type = 'auto_rule' "
          'AND entity_id = ? AND created_at > ?',
      whereArgs: [ruleId, since],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
}
