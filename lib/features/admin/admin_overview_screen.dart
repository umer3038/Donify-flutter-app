import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/metrics.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

class AdminOverviewScreen extends ConsumerStatefulWidget {
  const AdminOverviewScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<AdminOverviewScreen> createState() =>
      _AdminOverviewScreenState();
}

class _AdminOverviewScreenState extends ConsumerState<AdminOverviewScreen> {
  bool _running = false;

  Future<void> _runAutomation() async {
    setState(() => _running = true);
    try {
      final report = await ref.read(automationEngineProvider).runDue();
      if (!mounted) return;
      showMessage(
        context,
        'Automation: ${report.donationsCreated} donation(s) created, '
        '${report.notificationsSent} note(s) sent, '
        '${report.schedulesProcessed} schedule(s) processed.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _flushSync() async {
    try {
      final report = await ref.read(syncServiceProvider).syncNow();
      if (!mounted) return;
      final detail = report.errors.isEmpty
          ? ''
          : ' First error: ${report.errors.first}';
      showMessage(
        context,
        report.online
            ? 'Synced ${report.pushed} upload(s) and '
                  '${report.pulled} download(s), '
                  '${report.remaining} pending.$detail'
            : 'Not syncing — ${report.remaining} change(s) queued locally.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final metrics =
        ref.watch(adminMetricsProvider).asData?.value ?? AdminMetrics.empty;
    final audit =
        ref.watch(auditLogsProvider).asData?.value ?? const <AuditEntry>[];
    final pendingSync =
        ref.watch(pendingSyncCountProvider).asData?.value ??
        metrics.pendingSyncChanges;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
      children: [
        Text(
          'Welcome back, ${widget.user.name}',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Platform health, partnerships and live operations.',
          style: TextStyle(color: context.palette.textLight, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _running ? null : _runAutomation,
                icon: _running
                    ? SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.scheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.bolt, size: 18),
                label: const Text('Run automation'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _flushSync,
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Sync now'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const SectionHeading(title: 'Key metrics'),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            _MetricCard(
              label: 'Users',
              value: '${metrics.totalUsers}',
              detail: '${metrics.donors} donors · ${metrics.ngoAdmins} NGO',
              icon: Icons.people_outline,
            ),
            _MetricCard(
              label: 'NGO partners',
              value: '${metrics.verifiedNgos}',
              detail: '${metrics.pendingNgos} awaiting review',
              icon: Icons.verified_outlined,
            ),
            _MetricCard(
              label: 'Open requests',
              value: '${metrics.openRequests}',
              detail: '${metrics.totalFulfilledItems} of '
                  '${metrics.totalRequestedItems} items fulfilled',
              icon: Icons.campaign_outlined,
            ),
            _MetricCard(
              label: 'Donations',
              value: '${metrics.totalDonations}',
              detail: '${metrics.completedDonations} completed · '
                  '${metrics.openDonations} open',
              icon: Icons.volunteer_activism_outlined,
            ),
            _MetricCard(
              label: 'Active schedules',
              value: '${metrics.activeSchedules}',
              detail: '${metrics.enabledAutoRules} auto rules enabled',
              icon: Icons.event_repeat_outlined,
            ),
            _MetricCard(
              label: 'Avg match score',
              value: '${(metrics.averageMatchScore * 100).round()}%',
              detail: metrics.matchCount == 0
                  ? 'No ranked matches yet'
                  : 'from ${metrics.matchCount} ranked match(es)',
              icon: Icons.auto_awesome_outlined,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          pendingSync == 0
              ? 'Everything is synced.'
              : '$pendingSync change(s) waiting to sync.',
          style: TextStyle(
            fontSize: 10,
            color: context.palette.textLight,
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Request fulfilment',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '${(metrics.fulfillmentRate * 100).round()}% of requested '
                  'items have been covered.',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textLight,
                  ),
                ),
                SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: metrics.fulfillmentRate,
                    minHeight: 9,
                    color: context.palette.primary,
                    backgroundColor: context.palette.primarySoft,
                  ),
                ),
                if (metrics.byCategory.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Donations by category',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in metrics.byCategory.entries)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: context.palette.bg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${entry.key}: ${entry.value}',
                            style: TextStyle(
                              fontSize: 10,
                              color: context.palette.textDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeading(title: 'Audit trail'),
        const SizedBox(height: 8),
        if (audit.isEmpty)
          Text(
            'Administrative actions will appear here.',
            style: TextStyle(color: context.palette.textLight, fontSize: 12),
          )
        else
          ...audit.take(12).map(
            (entry) => AppCard(
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: context.palette.primarySoft,
                  child: Icon(
                    Icons.history,
                    size: 16,
                    color: context.palette.primary,
                  ),
                ),
                title: Text(
                  _humanize(entry.action),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                subtitle: Text(
                  '${entry.actorName ?? 'System'} · '
                  '${entry.details.isEmpty ? entry.entityType : entry.details}\n'
                  '${formatRelative(entry.createdAt)}',
                  style: const TextStyle(fontSize: 10),
                ),
                isThreeLine: true,
              ),
            ),
          ),
      ],
    );
  }

  static String _humanize(String action) {
    final cleaned = action.replaceAll('_', ' ').replaceAll('.', ' · ');
    if (cleaned.isEmpty) return action;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
  });

  final String label;
  final String value;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textLight,
                  ),
                ),
              ),
              Icon(icon, size: 18, color: context.palette.primary),
            ],
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9,
              color: context.palette.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
