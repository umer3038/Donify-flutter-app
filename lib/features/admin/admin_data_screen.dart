import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

/// Read-only overview of every synced collection.
///
/// Detailed records live in the other admin tabs; this screen answers "where is
/// all the data?" by showing the local mirror totals and the Firestore
/// collection names that hold the shared copy.
class AdminDataScreen extends ConsumerWidget {
  const AdminDataScreen({super.key, required this.user});

  final AppUser user;

  static const _collections = <_Collection>[
    _Collection(
      table: 'users',
      label: 'Users',
      detail: 'Accounts, roles and account status',
      icon: Icons.people_outline,
    ),
    _Collection(
      table: 'ngos',
      label: 'NGO partners',
      detail: 'Profiles, verification and activation',
      icon: Icons.business_outlined,
    ),
    _Collection(
      table: 'ngo_requests',
      label: 'Requests',
      detail: 'Needs published by partners',
      icon: Icons.campaign_outlined,
    ),
    _Collection(
      table: 'donations',
      label: 'Donations',
      detail: 'Gifts and their lifecycle',
      icon: Icons.volunteer_activism_outlined,
    ),
    _Collection(
      table: 'schedules',
      label: 'Schedules',
      detail: 'Recurring and one-time giving plans',
      icon: Icons.event_repeat_outlined,
    ),
    _Collection(
      table: 'auto_rules',
      label: 'Auto rules',
      detail: 'Automation triggers per donor',
      icon: Icons.auto_awesome_outlined,
    ),
    _Collection(
      table: 'matches',
      label: 'Matches',
      detail: 'Donation and request pairs',
      icon: Icons.link_outlined,
    ),
    _Collection(
      table: 'notifications',
      label: 'Notifications',
      detail: 'In-app messages and read state',
      icon: Icons.notifications_none,
    ),
    _Collection(
      table: 'audit_logs',
      label: 'Audit entries',
      detail: 'Who changed what and when',
      icon: Icons.history,
    ),
    _Collection(
      table: 'ngo_category_cooldowns',
      label: 'Cooldowns',
      detail: 'Active one-hour publishing blocks',
      icon: Icons.timer_outlined,
    ),
    _Collection(
      table: 'sync_outbox',
      label: 'Pending uploads',
      detail: 'Local changes waiting for Firestore',
      icon: Icons.cloud_upload_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts =
        ref.watch(adminCollectionCountsProvider).asData?.value ??
        const <String, int>{};
    final totalRecords = _collections
        .where((collection) => collection.table != 'sync_outbox')
        .fold<int>(0, (sum, collection) => sum + (counts[collection.table] ?? 0));

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
      children: [
        const Text(
          'Workspace data',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          '$totalRecords record(s) in the local mirror. '
          'The same rows are shared through Firestore.',
          style: const TextStyle(color: AppColors.textLight, fontSize: 12),
        ),
        const SizedBox(height: 16),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.storage_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Where the data lives',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const _DataLocation(
                  title: 'On this device',
                  detail:
                      'SQLite keeps the offline copy, so every screen works '
                      'without a connection.',
                ),
                const _DataLocation(
                  title: 'Shared backend',
                  detail:
                      'Firebase Firestore stores the synced copy in the '
                      'donify_* collections.',
                ),
                const _DataLocation(
                  title: 'Admin tabs',
                  detail:
                      'Overview, Partners, Donations, Schedules and Users show '
                      'the records and actions for each area.',
                ),
                const _DataLocation(
                  title: 'Raw export',
                  detail:
                      'Firebase Console → Firestore Database → donify_* shows '
                      'every document and field.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeading(title: 'Collection totals'),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.35,
          children: [
            for (final collection in _collections)
              _CollectionCard(
                collection: collection,
                count: counts[collection.table] ?? 0,
              ),
          ],
        ),
        const SizedBox(height: 16),
        AppCard(
          child: ListTile(
            leading: const Icon(
              Icons.info_outline,
              color: AppColors.primary,
            ),
            title: const Text(
              'Counts refresh automatically',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            subtitle: const Text(
              'A new registration, donation or verification updates this page '
              'and every connected device through sync.',
              style: TextStyle(fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }
}

class _Collection {
  const _Collection({
    required this.table,
    required this.label,
    required this.detail,
    required this.icon,
  });

  final String table;
  final String label;
  final String detail;
  final IconData icon;
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.collection, required this.count});

  final _Collection collection;
  final int count;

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
                  collection.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textLight,
                  ),
                ),
              ),
              Icon(collection.icon, size: 18, color: AppColors.primary),
            ],
          ),
          const Spacer(),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            collection.detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9,
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _DataLocation extends StatelessWidget {
  const _DataLocation({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 3),
          child: Icon(
            Icons.check_circle_outline,
            size: 14,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$title: ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: detail),
              ],
            ),
            style: const TextStyle(
              fontSize: 11,
              height: 1.35,
              color: AppColors.textDark,
            ),
          ),
        ),
      ],
    ),
  );
}
