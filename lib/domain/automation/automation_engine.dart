import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/donation_repository.dart';
import '../../data/repositories/matching_repository.dart';
import '../../data/repositories/ngo_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../matching/matching_service.dart';
import '../models/auto_rule.dart';
import '../models/match.dart';

class AutomationReport {
  const AutomationReport({
    required this.ranAt,
    required this.donationsCreated,
    required this.rulesTriggered,
    required this.schedulesProcessed,
    this.notificationsSent = 0,
  });

  final DateTime ranAt;
  final int donationsCreated;
  final int rulesTriggered;
  final int schedulesProcessed;

  /// Notes sent by notify-only rules. No donation was made for these.
  final int notificationsSent;

  static AutomationReport empty() => AutomationReport(
    ranAt: DateTime.now(),
    donationsCreated: 0,
    rulesTriggered: 0,
    schedulesProcessed: 0,
  );
}

/// What a rule would do if it ran at this moment.
enum RuleAction { none, draft, queue, notify }

/// A read-only estimate of one rule. Building it writes nothing.
class RulePreview {
  const RulePreview({
    required this.fittingRequests,
    required this.action,
    this.ngoName,
    this.requestTitle,
    this.scorePercent = 0,
    this.blockedReason,
  });

  /// Open requests that fit the rule's category, urgency and distance.
  final int fittingRequests;

  /// What the rule would do right now. `none` means it would do nothing.
  final RuleAction action;
  final String? ngoName;
  final String? requestTitle;
  final int scorePercent;

  /// Why the rule would not act, even when a request fits.
  final String? blockedReason;

  bool get ready => blockedReason == null && action != RuleAction.none;
}

class _RuleOutcome {
  const _RuleOutcome({
    required this.matches,
    this.donor,
    this.blockedReason,
  });

  final List<ScoredMatch> matches;
  final Map<String, Object?>? donor;
  final String? blockedReason;
}

/// Evaluates due schedules and auto-donation rules.
///
/// Runs on app launch, on resume, on a foreground tick, and from explicit
/// "run now" actions. It is intentionally idempotent: a schedule run is keyed
/// by (scheduleId, scheduledFor) and auto rules have a 24 hour cooldown.
///
/// A rule has three modes:
/// * queue   - creates a queued donation for the donor.
/// * draft   - creates a draft the donor can review and send.
/// * notify  - creates nothing; it sends one note with the match, so the donor
///             decides. This keeps a wrong match from starting a pickup trip.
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
    var notified = 0;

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

      final outcome = await _evaluate(rule, at);
      if (outcome.blockedReason != null || outcome.matches.isEmpty) continue;
      final best = outcome.matches.first;
      final donor = outcome.donor!;

      if (rule.notifyOnly) {
        await _sendRuleNote(rule, outcome.matches.length, best, at);
        notified++;
        continue;
      }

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
        entityType: 'auto_rule',
        entityId: rule.id,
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
      notificationsSent: notified,
    );
  }

  /// Estimates what [rule] would do now. It reads data and writes nothing, so
  /// the rule sheet can show the result before the rule is saved.
  Future<RulePreview> previewRule(AutoRule rule, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final outcome = await _evaluate(rule, at);
    final action = rule.notifyOnly
        ? RuleAction.notify
        : (rule.autoQueue ? RuleAction.queue : RuleAction.draft);

    if (outcome.matches.isEmpty) {
      return RulePreview(
        fittingRequests: 0,
        action: RuleAction.none,
        blockedReason:
            outcome.blockedReason ?? 'No open request fits this rule right now.',
      );
    }

    final best = outcome.matches.first;
    return RulePreview(
      fittingRequests: outcome.matches.length,
      action: outcome.blockedReason == null ? action : RuleAction.none,
      ngoName: best.ngo.name,
      requestTitle: best.request.title,
      scorePercent: best.scorePercent,
      blockedReason: outcome.blockedReason,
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

  Future<void> _sendRuleNote(
    AutoRule rule,
    int fitting,
    ScoredMatch best,
    DateTime at,
  ) async {
    final noun = fitting == 1 ? 'request' : 'requests';
    final category = rule.category.label.toLowerCase();
    await database.addNotification(
      userId: rule.donorId,
      title: '$fitting $category $noun fit your rule',
      body:
          '${best.ngo.name} needs ${best.request.title} '
          '(${best.scorePercent}% match). Donate now?',
      kind: NotificationKind.schedule,
      entityType: 'auto_rule',
      entityId: rule.id,
      // Every signed-in device runs the same scan. The key keeps one note a day
      // per rule, so a synced rule does not fill the inbox with copies.
      dedupeKey: 'auto_rule_note_${rule.id}_${_dayKey(at)}',
    );
    await database.recordAudit(
      actorId: rule.donorId,
      action: 'automation.notified',
      entityType: 'auto_rule',
      entityId: rule.id,
      details:
          '${rule.name} found $fitting $category $noun. '
          'Best: ${best.ngo.name} (match ${best.scorePercent}%).',
    );
  }

  /// Shared scan for both the real run and the preview, so the preview cannot
  /// show a different answer from the one a run would use.
  Future<_RuleOutcome> _evaluate(AutoRule rule, DateTime at) async {
    final monthKey = _monthKey(at);
    final used = rule.monthKey == monthKey ? rule.monthCount : 0;
    final cooldownAction = rule.notifyOnly
        ? 'automation.notified'
        : 'automation.queued';

    final donorRows = await database.db.query(
      'users',
      columns: ['name', 'address', 'lat', 'lng'],
      where: 'id = ?',
      whereArgs: [rule.donorId],
      limit: 1,
    );
    if (donorRows.isEmpty) {
      return const _RuleOutcome(
        matches: [],
        blockedReason: 'The donor account for this rule is missing.',
      );
    }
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
    if (eligible.isEmpty) {
      return const _RuleOutcome(
        matches: [],
        blockedReason: 'No open request fits this rule right now.',
      );
    }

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
      weights: await loadMatchWeights(database),
      ngoReliability: await ngoReliabilityScores(database),
    );
    if (matches.isEmpty) {
      return const _RuleOutcome(
        matches: [],
        blockedReason: 'No open request is inside the distance limit.',
      );
    }

    if (used >= rule.monthlyLimit) {
      return _RuleOutcome(
        matches: matches,
        donor: donor,
        blockedReason:
            'Monthly limit reached ($used of ${rule.monthlyLimit}).',
      );
    }
    if (await _onCooldown(rule.id, at, action: cooldownAction)) {
      return _RuleOutcome(
        matches: matches,
        donor: donor,
        blockedReason: rule.notifyOnly
            ? 'This rule already sent a note in the last 24 hours.'
            : 'This rule already acted in the last 24 hours.',
      );
    }
    return _RuleOutcome(matches: matches, donor: donor);
  }

  Future<bool> _onCooldown(
    String ruleId,
    DateTime now, {
    String action = 'automation.queued',
  }) async {
    final since = serializeDate(now.subtract(const Duration(hours: 24)));
    final rows = await database.db.query(
      'audit_logs',
      columns: ['id'],
      where:
          'action = ? AND entity_type = \'auto_rule\' '
          'AND entity_id = ? AND created_at > ?',
      whereArgs: [action, ruleId, since],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  String _dayKey(DateTime date) =>
      '${date.year}${date.month.toString().padLeft(2, '0')}'
      '${date.day.toString().padLeft(2, '0')}';
}
