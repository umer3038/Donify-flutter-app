import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/schedule.dart';
import '../../domain/models/user.dart';
import '../../domain/scheduling/schedule_calculator.dart';
import '../../styles/app_styles.dart';
import '../dashboard/schedules/schedule_editor.dart';

class AdminSchedulesScreen extends ConsumerWidget {
  const AdminSchedulesScreen({super.key, required this.user});

  final AppUser user;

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
        id == null ? 'Schedule not found.' : 'Donation generated.',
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
          'Remove "${schedule.title}" permanently. Generated donations remain.',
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

  void _edit(BuildContext context, DonationSchedule schedule) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScheduleEditorScreen(user: user, schedule: schedule),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedules =
        ref.watch(allSchedulesProvider).asData?.value ??
        const <DonationSchedule>[];
    final users =
        ref.watch(allUsersProvider).asData?.value ?? const <AppUser>[];
    final namesById = {for (final account in users) account.id: account.name};
    final active = schedules.where((item) => item.isActive).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [
        Text(
          '$active active · ${schedules.length} schedules platform-wide',
          style: TextStyle(color: context.palette.textLight, fontSize: 12),
        ),
        const SizedBox(height: 12),
        if (schedules.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.event_repeat_outlined,
              title: 'No schedules yet',
              message: 'Donor schedules will appear here for oversight.',
            ),
          )
        else
          ...schedules.map(
            (schedule) => _AdminScheduleCard(
              schedule: schedule,
              donorName: namesById[schedule.donorId] ?? 'Donor',
              onToggle: () => _toggle(context, ref, schedule),
              onRun: () => _runNow(context, ref, schedule),
              onEdit: () => _edit(context, schedule),
              onDelete: () => _delete(context, ref, schedule),
            ),
          ),
      ],
    );
  }
}

class _AdminScheduleCard extends StatelessWidget {
  const _AdminScheduleCard({
    required this.schedule,
    required this.donorName,
    required this.onToggle,
    required this.onRun,
    required this.onEdit,
    required this.onDelete,
  });

  final DonationSchedule schedule;
  final String donorName;
  final VoidCallback onToggle;
  final VoidCallback onRun;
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
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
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
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$donorName · '
                      '${quantityLabel(schedule.quantity, schedule.unit)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.palette.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      describeSchedule(schedule),
                      style: TextStyle(
                        fontSize: 10,
                        color: context.palette.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      schedule.isActive
                          ? 'Next ${formatDateTime(schedule.nextRunAt)}'
                          : 'Paused',
                      style: TextStyle(
                        fontSize: 10,
                        color: _statusColor(context),
                        fontWeight: FontWeight.w600,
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
                  'toggle' => onToggle(),
                  'run' => onRun(),
                  'edit' => onEdit(),
                  'delete' => onDelete(),
                  _ => null,
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(schedule.isActive ? 'Pause' : 'Resume'),
                  ),
                  const PopupMenuItem(
                    value: 'run',
                    child: Text('Generate now'),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit schedule'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete'),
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
