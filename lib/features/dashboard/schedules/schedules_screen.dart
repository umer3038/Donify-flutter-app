import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/enums.dart';
import '../../../core/formatting.dart';
import '../../../core/ui_helpers.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../domain/automation/automation_engine.dart';
import '../../../domain/models/auto_rule.dart';
import '../../../domain/models/schedule.dart';
import '../../../domain/models/user.dart';
import '../../../domain/scheduling/schedule_calculator.dart';
import '../../../styles/app_styles.dart';
import 'schedule_editor.dart';

/// Short label for what a rule does when a request fits.
String _ruleModeLabel(AutoRule rule) {
  if (rule.notifyOnly) return 'Notify only';
  return rule.autoQueue ? 'Auto-queue' : 'Draft only';
}

String _ruleModeName(RuleAction mode) => switch (mode) {
  RuleAction.notify => 'Notify me first',
  RuleAction.draft => 'Make a draft',
  RuleAction.queue => 'Queue automatically',
  RuleAction.none => 'Do nothing',
};

String _ruleModeHelp(RuleAction mode) => switch (mode) {
  RuleAction.notify =>
    'Sends one note: "3 food requests fit your rule. Donate now?" '
        'No donation is made for you.',
  RuleAction.draft =>
    'Creates a draft donation. It waits until you review and send it.',
  RuleAction.queue =>
    'Creates a queued donation at once. NGOs can accept it immediately.',
  RuleAction.none => '',
};

class SchedulesScreen extends ConsumerWidget {
  const SchedulesScreen({super.key, required this.user});

  final AppUser user;

  Future<void> _openEditor(
    BuildContext context, {
    DonationSchedule? schedule,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ScheduleEditorScreen(user: user, schedule: schedule),
    ),
  );

  Future<void> _runAutomation(BuildContext context, WidgetRef ref) async {
    try {
      final report = await ref.read(automationEngineProvider).runDue();
      if (!context.mounted) return;
      final parts = <String>[
        if (report.donationsCreated > 0)
          '${report.donationsCreated} donation(s) created',
        if (report.notificationsSent > 0)
          '${report.notificationsSent} note(s) sent',
      ];
      showMessage(
        context,
        parts.isEmpty
            ? 'Automation checked ${report.schedulesProcessed} schedules · nothing was due.'
            : 'Automation: ${parts.join(', ')}.',
      );
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _runNow(
    BuildContext context,
    WidgetRef ref,
    DonationSchedule schedule,
  ) async {
    try {
      final id = await ref
          .read(automationEngineProvider)
          .runScheduleNow(schedule.id, actorId: user.id);
      if (!context.mounted) return;
      showMessage(
        context,
        id == null ? 'Schedule not found.' : 'Donation generated from schedule.',
      );
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    DonationSchedule schedule,
  ) async {
    try {
      await ref
          .read(scheduleRepositoryProvider)
          .setStatus(
            scheduleId: schedule.id,
            status: schedule.isActive
                ? ScheduleStatus.paused
                : ScheduleStatus.active,
            actorId: user.id,
          );
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    DonationSchedule schedule,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete schedule?'),
        content: Text(
          '"${schedule.title}" will stop generating donations. '
          'Donations it already created stay in your history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(scheduleRepositoryProvider)
          .deleteSchedule(schedule.id, actorId: user.id);
      if (context.mounted) showMessage(context, 'Schedule deleted.');
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _editRule(
    BuildContext context,
    WidgetRef ref, {
    AutoRule? rule,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AutoRuleSheet(user: user, rule: rule),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedules =
        ref.watch(donorSchedulesProvider(user.id)).asData?.value ??
        const <DonationSchedule>[];
    final rules =
        ref.watch(autoRulesProvider(user.id)).asData?.value ??
        const <AutoRule>[];
    final active = schedules.where((item) => item.isActive).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Scheduled giving',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$active active · ${schedules.length} total',
                    style: TextStyle(
                      color: context.palette.textLight,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Run automation now',
              onPressed: () => _runAutomation(context, ref),
              icon: const Icon(Icons.play_circle_outline),
            ),
            FilledButton.icon(
              onPressed: () => _openEditor(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Automation runs when Donify opens, resumes, and every minute while active.',
          style: TextStyle(color: context.palette.textLight, fontSize: 11),
        ),
        const SizedBox(height: 16),
        if (schedules.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.event_repeat_outlined,
              title: 'No schedules yet',
              message:
                  'Set a one-time or recurring donation and Donify will prepare it for you.',
              actionLabel: 'Create a schedule',
              onAction: () => _openEditor(context),
            ),
          )
        else
          ...schedules.map(
            (schedule) => _ScheduleCard(
              schedule: schedule,
              onRun: () => _runNow(context, ref, schedule),
              onToggle: () => _toggle(context, ref, schedule),
              onEdit: () => _openEditor(context, schedule: schedule),
              onDelete: () => _delete(context, ref, schedule),
            ),
          ),
        const SizedBox(height: 24),
        SectionHeading(
          title: 'Auto-donation rules',
          action: 'New rule',
          onAction: () => _editRule(context, ref),
        ),
        const SizedBox(height: 4),
        Text(
          'When a matching request appears, you choose what happens: a note, '
          'a draft, or an automatic donation.',
          style: TextStyle(color: context.palette.textLight, fontSize: 11),
        ),
        const SizedBox(height: 10),
        if (rules.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.auto_awesome_outlined,
              title: 'No auto rules',
              message:
                  'Create a rule to respond automatically when requests match your cause.',
              actionLabel: 'Create a rule',
              onAction: () => _editRule(context, ref),
            ),
          )
        else
          ...rules.map(
            (rule) => _AutoRuleCard(
              rule: rule,
              onToggle: (enabled) async {
                try {
                  await ref
                      .read(scheduleRepositoryProvider)
                      .setAutoRuleEnabled(
                        ruleId: rule.id,
                        enabled: enabled,
                        actorId: user.id,
                      );
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
              onEdit: () => _editRule(context, ref, rule: rule),
              onDelete: () async {
                try {
                  await ref
                      .read(scheduleRepositoryProvider)
                      .deleteAutoRule(rule.id, actorId: user.id);
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
            ),
          ),
      ],
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.onRun,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final DonationSchedule schedule;
  final VoidCallback onRun;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  Color _statusColor(BuildContext context) => switch (schedule.status) {
    ScheduleStatus.active => context.palette.primary,
    ScheduleStatus.paused => context.palette.amberText,
    ScheduleStatus.completed => context.palette.textLight,
    ScheduleStatus.cancelled => context.palette.danger,
  };

  Color _statusBackground(BuildContext context) => switch (schedule.status) {
    ScheduleStatus.active => context.palette.primarySoft,
    ScheduleStatus.paused => context.palette.amber,
    ScheduleStatus.completed => context.palette.surfaceAlt,
    ScheduleStatus.cancelled => context.palette.dangerSoft,
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: context.palette.primarySoft,
                    child: Icon(
                      iconForCategory(schedule.category),
                      color: context.palette.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          schedule.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${quantityLabel(schedule.quantity, schedule.unit)} · '
                          '${schedule.category.label}',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: schedule.status.label,
                    color: _statusColor(context),
                    background: _statusBackground(context),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Schedule actions',
                    onSelected: (value) => switch (value) {
                      'edit' => onEdit(),
                      'run' => onRun(),
                      'delete' => onDelete(),
                      _ => null,
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      const PopupMenuItem(
                        value: 'run',
                        child: Text('Generate now'),
                      ),
                      if (schedule.status != ScheduleStatus.cancelled)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.repeat,
                    size: 15,
                    color: context.palette.textLight,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      describeSchedule(schedule),
                      style: TextStyle(
                        fontSize: 12,
                        color: context.palette.textDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.schedule,
                    size: 15,
                    color: context.palette.textLight,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      schedule.isActive
                          ? 'Next run ${formatDateTime(schedule.nextRunAt)}'
                          : 'Paused'
                                '${schedule.lastRunAt == null ? '' : ' · last run ${formatDate(schedule.lastRunAt)}'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.palette.textLight,
                      ),
                    ),
                  ),
                ],
              ),
              if (schedule.autoMatch || schedule.autoQueue) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (schedule.autoMatch)
                      const _MiniTag(label: 'Auto-match'),
                    if (schedule.autoQueue)
                      const _MiniTag(label: 'Auto-queue'),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onToggle,
                      icon: Icon(
                        schedule.isActive
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                        size: 16,
                      ),
                      label: Text(
                        schedule.isActive ? 'Pause' : 'Resume',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onRun,
                      icon: const Icon(Icons.bolt, size: 16),
                      label: const Text(
                        'Generate now',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: context.palette.bg,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 9, color: context.palette.textDark),
    ),
  );
}

class _AutoRuleCard extends StatelessWidget {
  const _AutoRuleCard({
    required this.rule,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final AutoRule rule;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: rule.enabled
                    ? context.palette.primarySoft
                    : context.palette.surfaceAlt,
                child: Icon(
                  Icons.auto_awesome,
                  color: rule.enabled
                      ? context.palette.primary
                      : context.palette.textLight,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${rule.category.label} · ${rule.minUrgency.label}+ urgency · '
                      'within ${rule.maxDistanceKm.round()} km',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.palette.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_ruleModeLabel(rule)} · '
                      '${rule.monthCount} of ${rule.monthlyLimit} used this month',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.palette.textLight,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(value: rule.enabled, onChanged: onToggle),
              PopupMenuButton<String>(
                tooltip: 'Rule actions',
                onSelected: (value) => switch (value) {
                  'edit' => onEdit(),
                  'delete' => onDelete(),
                  _ => null,
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit rule')),
                  PopupMenuItem(value: 'delete', child: Text('Delete rule')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AutoRuleSheet extends ConsumerStatefulWidget {
  const _AutoRuleSheet({required this.user, this.rule});

  final AppUser user;
  final AutoRule? rule;

  @override
  ConsumerState<_AutoRuleSheet> createState() => _AutoRuleSheetState();
}

class _AutoRuleSheetState extends ConsumerState<_AutoRuleSheet> {
  final _nameCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController(text: '5');
  final _limitCtrl = TextEditingController(text: '4');
  late ItemCategory _category;
  late Urgency _urgency;
  late double _distance;
  late RuleAction _mode;
  RulePreview? _preview;
  bool _previewLoading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _nameCtrl.text = rule?.name ?? '';
    _quantityCtrl.text = '${rule?.minQuantity ?? 5}';
    _limitCtrl.text = '${rule?.monthlyLimit ?? 4}';
    _category = rule?.category ?? ItemCategory.food;
    _urgency = rule?.minUrgency ?? Urgency.high;
    _distance = rule?.maxDistanceKm ?? 15;
    _mode = rule == null
        ? RuleAction.notify
        : (rule.notifyOnly
              ? RuleAction.notify
              : (rule.autoQueue ? RuleAction.queue : RuleAction.draft));
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPreview());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quantityCtrl.dispose();
    _limitCtrl.dispose();
    super.dispose();
  }

  /// Builds a rule from the current form, so the preview uses the same values
  /// that a save would write. Nothing is stored.
  AutoRule _draftRule() {
    final quantity = int.tryParse(_quantityCtrl.text.trim()) ?? 0;
    final limit = int.tryParse(_limitCtrl.text.trim()) ?? 0;
    final name = _nameCtrl.text.trim();
    return AutoRule(
      id: widget.rule?.id ?? 'preview-rule',
      donorId: widget.user.id,
      name: name.isEmpty ? 'This rule' : name,
      enabled: true,
      category: _category,
      minQuantity: quantity <= 0 ? 1 : quantity,
      minUrgency: _urgency,
      maxDistanceKm: _distance,
      monthlyLimit: limit <= 0 ? 1 : limit,
      monthKey: widget.rule?.monthKey ?? '',
      monthCount: widget.rule?.monthCount ?? 0,
      autoQueue: _mode == RuleAction.queue,
      notifyOnly: _mode == RuleAction.notify,
    );
  }

  Future<void> _refreshPreview() async {
    if (!mounted) return;
    setState(() => _previewLoading = true);
    try {
      final preview = await ref
          .read(automationEngineProvider)
          .previewRule(_draftRule());
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _previewLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _previewLoading = false);
    }
  }

  void _setMode(RuleAction mode) {
    if (_mode == mode) return;
    setState(() => _mode = mode);
    _refreshPreview();
  }

  String _previewText() {
    final preview = _preview;
    if (preview == null) return 'Checking what this rule would do now…';
    final fits = preview.fittingRequests == 0
        ? ''
        : ' ${preview.fittingRequests} '
              '${preview.fittingRequests == 1 ? 'request' : 'requests'} fit.';
    if (preview.action == RuleAction.none) {
      return '${preview.blockedReason ?? 'Nothing would happen now.'}$fits';
    }
    final target =
        '${preview.ngoName} · ${preview.requestTitle} '
        '(${preview.scorePercent}% match)';
    return switch (preview.action) {
      RuleAction.notify => 'This rule would send you one note now about $target.$fits',
      RuleAction.queue => 'This rule would create 1 donation now for $target.$fits',
      RuleAction.draft => 'This rule would create 1 draft now for $target.$fits',
      RuleAction.none => '',
    };
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showMessage(context, 'Give the rule a short name.');
      return;
    }
    final quantity = int.tryParse(_quantityCtrl.text.trim()) ?? 0;
    final limit = int.tryParse(_limitCtrl.text.trim()) ?? 0;
    if (quantity <= 0 || limit <= 0) {
      showMessage(context, 'Quantity and monthly limit must be positive.');
      return;
    }

    setState(() => _saving = true);
    try {
      final repository = ref.read(scheduleRepositoryProvider);
      final existing = widget.rule;
      if (existing == null) {
        await repository.createAutoRule(
          donorId: widget.user.id,
          name: name,
          category: _category,
          minQuantity: quantity,
          minUrgency: _urgency,
          maxDistanceKm: _distance,
          monthlyLimit: limit,
          autoQueue: _mode == RuleAction.queue,
          notifyOnly: _mode == RuleAction.notify,
        );
      } else {
        await repository.updateAutoRule(
          existing.copyWith(
            name: name,
            category: _category,
            minQuantity: quantity,
            minUrgency: _urgency,
            maxDistanceKm: _distance,
            monthlyLimit: limit,
            autoQueue: _mode == RuleAction.queue,
            notifyOnly: _mode == RuleAction.notify,
          ),
          actorId: widget.user.id,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(
        context,
        existing == null ? 'Auto rule created.' : 'Auto rule updated.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.rule == null ? 'New auto rule' : 'Edit auto rule',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'When an open request fits the rule, you choose what happens next.',
              style: TextStyle(color: context.palette.textLight, fontSize: 11),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Rule name',
                hintText: 'e.g. Weekend food response',
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Category',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            CategoryChips(
              selected: _category,
              onSelected: (value) {
                setState(() => _category = value);
                _refreshPreview();
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<Urgency>(
              initialValue: _urgency,
              decoration: const InputDecoration(
                labelText: 'Minimum urgency',
              ),
              items: [
                for (final urgency in Urgency.values)
                  DropdownMenuItem(
                    value: urgency,
                    child: Text('${urgency.label} and above'),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _urgency = value);
                _refreshPreview();
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _quantityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantity per donation',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _limitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Monthly limit',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Maximum distance · ${_distance.round()} km',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            Slider(
              value: _distance,
              min: 1,
              max: 100,
              divisions: 33,
              label: '${_distance.round()} km',
              onChanged: (value) => setState(() => _distance = value),
              onChangeEnd: (_) => _refreshPreview(),
            ),
            const Text(
              'What should the rule do?',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in const [
                  RuleAction.notify,
                  RuleAction.draft,
                  RuleAction.queue,
                ])
                  ChoiceChip(
                    label: Text(_ruleModeName(mode)),
                    selected: _mode == mode,
                    onSelected: (_) => _setMode(mode),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _ruleModeHelp(_mode),
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                color: context.palette.textLight,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
              decoration: BoxDecoration(
                color: context.palette.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: context.palette.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _previewLoading ? 'Checking matches…' : _previewText(),
                      style: const TextStyle(fontSize: 12, height: 1.4),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Check again',
                    onPressed: _previewLoading ? null : _refreshPreview,
                    icon: const Icon(Icons.refresh, size: 16),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                          color: context.scheme.onPrimary,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(widget.rule == null ? 'Create rule' : 'Save rule'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
