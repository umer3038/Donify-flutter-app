import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

class ImpactTab extends ConsumerWidget {
  const ImpactTab({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (user.isNgo && user.ngoId != null) {
      return _NgoImpact(user: user, ngoId: user.ngoId!);
    }
    return _DonorImpact(user: user);
  }
}

class _DonorImpact extends ConsumerWidget {
  const _DonorImpact({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final donations =
        ref.watch(donorDonationsProvider(user.id)).asData?.value ??
        const <DonationView>[];
    final completed = donations
        .where((view) => view.donation.status == DonationStatus.completed)
        .toList();
    final items = donations
        .where(
          (view) =>
              view.donation.status.isOpen ||
              view.donation.status == DonationStatus.completed,
        )
        .fold<int>(0, (sum, view) => sum + view.donation.quantity);
    final ngoIds = donations
        .map((view) => view.donation.assignedNgoId)
        .whereType<String>()
        .toSet();
    final level = 1 + (completed.length ~/ 3);
    final progress = (completed.length % 3) / 3;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        const Text(
          'Your impact',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Small actions, meaningful change.',
          style: TextStyle(color: context.palette.textLight),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Community Helper',
                  style: TextStyle(color: context.palette.textLight),
                ),
                const SizedBox(height: 4),
                Text(
                  'Level $level',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 9,
                    color: context.palette.primary,
                    backgroundColor: context.palette.primarySoft,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  level == 1 && completed.isEmpty
                      ? 'Complete 3 donations to reach Level 2'
                      : '${3 - (completed.length % 3)} more donations to reach Level ${level + 1}',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.palette.textLight,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _ImpactMetric(
                value: '${donations.length}',
                label: 'Donations',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ImpactMetric(value: '$items', label: 'Items given'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ImpactMetric(
                value: '${ngoIds.length}',
                label: 'NGOs supported',
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.eco_outlined, color: context.palette.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your latest contribution was '
                    '${formatRelative(donations.isEmpty ? null : donations.first.donation.createdAt)}. '
                    'Scheduled donations keep the impact going automatically.',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.palette.textLight,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NgoImpact extends ConsumerWidget {
  const _NgoImpact({required this.user, required this.ngoId});

  final AppUser user;
  final String ngoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests =
        ref.watch(ngoRequestsProvider(ngoId)).asData?.value ?? const [];
    final donations =
        ref.watch(ngoDonationsProvider(ngoId)).asData?.value ??
        const <DonationView>[];
    final delivered = donations
        .where(
          (view) =>
              view.donation.status == DonationStatus.received ||
              view.donation.status == DonationStatus.completed,
        )
        .toList();
    final received = delivered.fold<int>(
      0,
      (sum, view) => sum + view.donation.quantity,
    );
    final donors = delivered.map((view) => view.donation.donorId).toSet();
    final fulfilled = requests
        .where((view) => view.request.status == RequestStatus.fulfilled)
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        const Text(
          'Community impact',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'How donors are showing up for your mission.',
          style: TextStyle(color: context.palette.textLight),
        ),
        const SizedBox(height: 18),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Requests published',
                  style: TextStyle(color: context.palette.textLight),
                ),
                const SizedBox(height: 4),
                Text(
                  '${requests.length}',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$fulfilled fully fulfilled',
                  style: TextStyle(
                    color: context.palette.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _ImpactMetric(
                value: '$received',
                label: 'Items received',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ImpactMetric(
                value: '${donors.length}',
                label: 'Donors',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ImpactMetric(
                value: '${delivered.length}',
                label: 'Deliveries',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ImpactMetric extends StatelessWidget {
  const _ImpactMetric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: context.palette.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: context.palette.textLight),
          ),
        ],
      ),
    ),
  );
}
