import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/schedule.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import 'donation_detail_screen.dart';
import 'donation_composer_screen.dart';
import 'ngo_requests_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.user,
    required this.onDonate,
    this.onOpenSchedules,
    this.onOpenNgos,
    this.onOpenHistory,
    this.onManageRequests,
  });

  final AppUser user;
  final void Function({String? categoryId, String? ngoId}) onDonate;
  final VoidCallback? onOpenSchedules;
  final VoidCallback? onOpenNgos;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onManageRequests;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return user.isNgo
        ? _NgoHome(user: user)
        : _DonorHome(
            user: user,
            onDonate: onDonate,
            onOpenSchedules: onOpenSchedules,
            onOpenNgos: onOpenNgos,
            onOpenHistory: onOpenHistory,
          );
  }
}

class _DonorHome extends ConsumerWidget {
  const _DonorHome({
    required this.user,
    required this.onDonate,
    this.onOpenSchedules,
    this.onOpenNgos,
    this.onOpenHistory,
  });

  final AppUser user;
  final void Function({String? categoryId, String? ngoId}) onDonate;
  final VoidCallback? onOpenSchedules;
  final VoidCallback? onOpenNgos;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final donationsAsync = ref.watch(donorDonationsProvider(user.id));
    final donations = donationsAsync.asData?.value ?? const <DonationView>[];
    final schedules =
        ref.watch(donorSchedulesProvider(user.id)).asData?.value ??
        const <DonationSchedule>[];
    final requestsAsync = ref.watch(openRequestsProvider);
    final requests = requestsAsync.asData?.value ?? const [];
    final ngosAsync = ref.watch(verifiedNgosProvider);
    final ngos = ngosAsync.asData?.value ?? const [];

    final itemsDonated = donations
        .where(
          (view) =>
              view.donation.status.isOpen ||
              view.donation.status == DonationStatus.completed,
        )
        .fold<int>(0, (sum, view) => sum + view.donation.quantity);
    final completed = donations
        .where((view) => view.donation.status == DonationStatus.completed)
        .length;
    final posted = donations
        .where((view) => view.donation.status != DonationStatus.draft)
        .length;
    final activeDonation = _firstWhereOrNull(
      donations,
      (view) => view.donation.status.isOpen,
    );
    final activeSchedules = schedules.where((s) => s.isActive).toList()
      ..sort((a, b) => a.nextRunAt.compareTo(b.nextRunAt));
    final nextSchedule = activeSchedules.isEmpty ? null : activeSchedules.first;
    final level = user.computedLevel;
    final points = user.points;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(openRequestsProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
        children: [
          Reveal(
            index: 0,
            child: _WelcomeCard(
              name: user.name,
              subtitle: 'Your kindness makes a difference 💚',
              badge: 'Level $level · $points points',
              isNgo: false,
            ),
          ),
          const SizedBox(height: 18),
          Reveal(
            index: 1,
            child: Row(
              children: [
                Expanded(
                  child: _SummaryCard(
                    title: 'Total donated',
                    value: '$itemsDonated items',
                    detail: '$posted donations',
                    icon: Icons.inventory_2_outlined,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _SummaryCard(
                    title: 'Completed',
                    value: '$completed pickups',
                    detail: '100% verified',
                    icon: Icons.check_circle_outline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (nextSchedule != null) ...[
            SectionHeading(
              title: 'Next scheduled donation',
              action: 'Manage',
              onAction: onOpenSchedules,
            ),
            const SizedBox(height: 10),
            AppCard(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                onTap: onOpenSchedules,
                leading: CircleAvatar(
                  backgroundColor: context.palette.primarySoft,
                  child: Icon(
                    Icons.event_repeat,
                    color: context.palette.primary,
                  ),
                ),
                title: Text(
                  nextSchedule.title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${formatDateTime(nextSchedule.nextRunAt)} · '
                  '${quantityLabel(nextSchedule.quantity, nextSchedule.unit)}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: const Icon(Icons.chevron_right),
              ),
            ),
            const SizedBox(height: 20),
          ],
          SectionHeading(
            title: 'My donations',
            action: 'View all',
            onAction: onOpenHistory,
          ),
          const SizedBox(height: 10),
          if (donationsAsync.isLoading && !donationsAsync.hasValue)
            const SkeletonCard()
          else if (activeDonation != null)
            DonationTile(
              view: activeDonation,
              onTap: () => _openDonationDetail(
                context,
                activeDonation.donation.id,
                user,
              ),
            )
          else
            AppCard(
              child: EmptyState(
                icon: Icons.volunteer_activism_outlined,
                title: 'No active donation',
                message: 'Post what you can give and we will match it with a verified NGO requesting it.',
                actionLabel: 'Post a donation',
                onAction: () => onDonate(),
              ),
            ),
          const SizedBox(height: 20),
          SectionHeading(
            title: 'NGOs requesting items',
            action: 'View all',
            onAction: onOpenNgos,
          ),
          const SizedBox(height: 4),
          Text(
            'Matched by category, urgency, quantity and distance.',
            style: TextStyle(color: context.palette.textLight, fontSize: 11),
          ),
          const SizedBox(height: 10),
          if (requestsAsync.isLoading && !requestsAsync.hasValue)
            const SkeletonCard()
          else if (requests.isEmpty)
            AppCard(
              child: EmptyState(
                icon: Icons.handshake_outlined,
                title: 'No open requests right now',
                message: 'Verified NGOs will appear here as soon as they post a need.',
              ),
            )
          else
            ...requests
                .take(2)
                .map(
                  (view) => RequestTile(
                    view: view,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DonationComposerScreen(
                          user: user,
                          initialNgoId: view.ngo.id,
                        ),
                      ),
                    ),
                  ),
                ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => onDonate(),
            icon: const Icon(Icons.add),
            label: const Text('Post a new donation'),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(
                Icons.verified_outlined,
                size: 16,
                color: context.palette.textLight,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ngosAsync.hasValue
                      ? '${ngos.length} verified NGOs are active on Donify near you.'
                      : 'Checking for verified NGOs near you…',
                  style: TextStyle(
                    color: context.palette.textLight,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openDonationDetail(
    BuildContext context,
    String donationId,
    AppUser user,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            DonationDetailScreen(donationId: donationId, user: user),
      ),
    );
  }
}

class _NgoHome extends ConsumerWidget {
  const _NgoHome({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ngoId = user.ngoId;
    if (ngoId == null) {
      return const Center(
        child: Text('No NGO profile linked to this account.'),
      );
    }

    final requests =
        ref.watch(ngoRequestsProvider(ngoId)).asData?.value ??
        const <NgoRequestView>[];
    final donations =
        ref.watch(ngoDonationsProvider(ngoId)).asData?.value ??
        const <DonationView>[];
    final ngo = ref.watch(ngoProvider(ngoId)).asData?.value;
    final openRequests = requests.where((view) => view.request.isOpen).toList();
    final incoming = donations
        .where((view) => view.donation.status.isOpen)
        .toList();
    final activeRequest = openRequests.isEmpty ? null : openRequests.first;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        _WelcomeCard(
          name: ngo?.name ?? user.name,
          subtitle: 'Your work turns donations into hope 💚',
          badge: 'Verified NGO partner',
          isNgo: true,
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                title: 'Open requests',
                value: '${openRequests.length}',
                detail: openRequests.isEmpty
                    ? 'All needs covered'
                    : 'Awaiting donors',
                icon: Icons.campaign_outlined,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SummaryCard(
                title: 'Incoming',
                value: '${incoming.length} donations',
                detail: '${donations.length} all time',
                icon: Icons.local_shipping_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        SectionHeading(
          title: 'Active campaign',
          action: 'Manage',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => NgoRequestsScreen(user: user, showAppBar: true),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (activeRequest == null)
          AppCard(
            child: EmptyState(
              icon: Icons.campaign_outlined,
              title: 'No open request',
              message: 'Tell donors what your community needs next.',
              actionLabel: 'Create a request',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      NgoRequestsScreen(user: user, showAppBar: true),
                ),
              ),
            ),
          )
        else
          _ActiveNeedCard(
            view: activeRequest,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      NgoRequestsScreen(user: user, showAppBar: true),
                ),
              );
            },
          ),
        const SizedBox(height: 20),
        SectionHeading(
          title: 'Campaign Feed',
          action: 'View all',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => NgoRequestsScreen(user: user, showAppBar: true),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (openRequests.isEmpty)
          Text(
            'Your published requests will appear here.',
            style: TextStyle(color: context.palette.textLight, fontSize: 12),
          )
        else
          ...openRequests
              .take(3)
              .map(
                (view) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: backgroundForUrgency(
                        context,
                        view.request.urgency,
                      ),
                      child: Icon(
                        iconForCategory(view.request.category),
                        color: colorForUrgency(context, view.request.urgency),
                      ),
                    ),
                    title: Text(
                      view.request.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      '${view.request.remaining} ${view.request.unit} still needed · '
                      '${formatRelative(view.request.neededBy)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: StatusPill(
                      label: view.request.urgency.label,
                      color: colorForUrgency(context, view.request.urgency),
                      background: backgroundForUrgency(
                        context,
                        view.request.urgency,
                      ),
                    ),
                  ),
                ),
              ),
        const SizedBox(height: 12),
        if (donations.isNotEmpty) ...[
          const SectionHeading(title: 'Recent donations received'),
          const SizedBox(height: 8),
          ...donations
              .take(2)
              .map(
                (view) => DonationTile(
                  view: view,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DonationDetailScreen(
                        donationId: view.donation.id,
                        user: user,
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ],
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({
    required this.name,
    required this.subtitle,
    required this.badge,
    required this.isNgo,
  });

  final String name;
  final String subtitle;
  final String badge;
  final bool isNgo;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.isDark
              ? const [Color(0xFF14532D), Color(0xFF166534)]
              : [palette.primary, palette.primaryDark],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: palette.primary.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hello, $name 👋',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isNgo
                      ? Icons.verified_outlined
                      : Icons.workspace_premium_outlined,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.value,
    required this.detail,
    required this.icon,
  });

  final String title;
  final String value;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.textLight,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: palette.primarySoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: palette.primary, size: 17),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: palette.textDark,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: TextStyle(
              color: palette.primary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveNeedCard extends StatelessWidget {
  const _ActiveNeedCard({required this.view, this.onTap});

  final NgoRequestView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final request = view.request;
    return AppCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: backgroundForUrgency(
                      context,
                      request.urgency,
                    ),
                    child: Icon(
                      iconForCategory(request.category),
                      color: colorForUrgency(context, request.urgency),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      request.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  StatusPill(
                    label: request.urgency.label,
                    color: colorForUrgency(context, request.urgency),
                    background: backgroundForUrgency(context, request.urgency),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${request.quantityFulfilled} of ${request.quantityRequested} ${request.unit}',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.palette.textLight,
                    ),
                  ),
                  Text(
                    '${request.remaining} remaining',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.palette.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: request.progress,
                  minHeight: 7,
                  color: context.palette.primary,
                  backgroundColor: context.palette.primarySoft,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                request.neededBy == null
                    ? 'No deadline set'
                    : 'Needed by ${formatDate(request.neededBy)}',
                style: TextStyle(
                  color: context.palette.textLight,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

T? _firstWhereOrNull<T>(Iterable<T> values, bool Function(T) test) {
  for (final value in values) {
    if (test(value)) return value;
  }
  return null;
}
