import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import 'donation_detail_screen.dart';

class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<HistoryTab> {
  DonationStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final async = widget.user.isNgo && widget.user.ngoId != null
        ? ref.watch(ngoDonationsProvider(widget.user.ngoId!))
        : ref.watch(donorDonationsProvider(widget.user.id));
    final donations = async.asData?.value ?? const <DonationView>[];
    final filtered = _filter == null
        ? donations
        : donations
              .where((view) => view.donation.status == _filter)
              .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        Text(
          widget.user.isNgo ? 'Donations received' : 'History',
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          widget.user.isNgo
              ? 'Every handoff your organisation completes.'
              : 'Every contribution leaves a trace of good.',
          style: const TextStyle(color: AppColors.textLight),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: _filter == null,
                  selectedColor: AppColors.primarySoft,
                  onSelected: (_) => setState(() => _filter = null),
                ),
              ),
              for (final status in [
                DonationStatus.queued,
                DonationStatus.awaitingPickup,
                DonationStatus.completed,
                DonationStatus.cancelled,
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(status.label),
                    selected: _filter == status,
                    selectedColor: AppColors.primarySoft,
                    onSelected: (_) => setState(() => _filter = status),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.history,
              title: 'Nothing here yet',
              message: widget.user.isNgo
                  ? 'Donations assigned to your NGO will appear here.'
                  : 'Post your first donation to start building your history.',
            ),
          )
        else
          ...filtered.map(
            (view) => DonationTile(
              view: view,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DonationDetailScreen(
                    donationId: view.donation.id,
                    user: widget.user,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
