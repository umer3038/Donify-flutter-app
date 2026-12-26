import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/app_notification.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../../domain/models/auto_rule.dart';
import '../dashboard/donation_composer_screen.dart';
import '../dashboard/donation_detail_screen.dart';

/// Bell button with an unread badge, shared by the donor and admin shells.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread =
        ref.watch(unreadNotificationCountProvider(user.id)).asData?.value ?? 0;
    return IconButton(
      tooltip: unread == 0 ? 'Notifications' : '$unread unread notifications',
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NotificationsScreen(user: user),
        ),
      ),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none),
      ),
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(notificationsProvider(user.id));

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await ref
                  .read(notificationRepositoryProvider)
                  .markAllRead(user.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('All notifications marked read.')),
                );
              }
            },
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 40),
                const SizedBox(height: 10),
                Text('Could not load notifications.\n$error',
                    textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(notificationsProvider(user.id)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(18),
              children: const [
                AppCard(
                  child: EmptyState(
                    icon: Icons.notifications_none,
                    title: 'No notifications yet',
                    message:
                        'Handoffs, schedule runs and account updates will show '
                        'up here.',
                  ),
                ),
              ],
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 30),
            itemCount: items.length,
            itemBuilder: (context, index) => _NotificationTile(
              notification: items[index],
              onTap: () async {
                await ref
                    .read(notificationRepositoryProvider)
                    .markRead(items[index].id);
                if (!context.mounted) return;
                final notification = items[index];
                if (notification.entityType == 'donation' &&
                    notification.entityId != null) {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DonationDetailScreen(
                        donationId: notification.entityId!,
                        user: user,
                      ),
                    ),
                  );
                } else if (notification.entityType == 'auto_rule') {
                  // A rule note opens the composer for the rule's category, so
                  // "Donate now?" is one tap away.
                  AutoRule? rule;
                  for (final item in await ref
                      .read(scheduleRepositoryProvider)
                      .listAutoRules()) {
                    if (item.id == notification.entityId) {
                      rule = item;
                      break;
                    }
                  }
                  if (!context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DonationComposerScreen(
                        user: user,
                        initialCategory: rule?.category,
                      ),
                    ),
                  );
                }
              },
            ),
          );
        },
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.onTap,
  });

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: notification.isRead
              ? context.palette.surfaceAlt
              : context.palette.primarySoft,
          child: Icon(
            _iconFor(notification.kind),
            color: notification.isRead
                ? context.palette.textLight
                : context.palette.primary,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                notification.title,
                style: TextStyle(
                  fontWeight: notification.isRead
                      ? FontWeight.w600
                      : FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
            if (!notification.isRead)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: context.palette.primary,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            '${notification.body}\n${formatRelative(notification.createdAt)}',
            style: const TextStyle(fontSize: 11, height: 1.4),
          ),
        ),
      ),
    );
  }

  IconData _iconFor(NotificationKind kind) => switch (kind) {
    NotificationKind.donation => Icons.volunteer_activism_outlined,
    NotificationKind.schedule => Icons.event_repeat,
    NotificationKind.account => Icons.person_outline,
    NotificationKind.system => Icons.info_outline,
  };
}
