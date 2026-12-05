import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../dashboard/donation_detail_screen.dart';

class AdminDonationsScreen extends ConsumerStatefulWidget {
  const AdminDonationsScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<AdminDonationsScreen> createState() =>
      _AdminDonationsScreenState();
}

class _AdminDonationsScreenState extends ConsumerState<AdminDonationsScreen> {
  DonationStatus? _filter;

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _setStatus(
    DonationView view,
    DonationStatus status,
  ) async {
    if (status == DonationStatus.completed) {
      final confirmed = await _confirm(
        title: 'Complete this donation?',
        message:
            'This marks "${view.donation.title}" as completed and notifies the '
            'donor and NGO.',
        confirmLabel: 'Mark completed',
      );
      if (!confirmed) return;
    }
    try {
      await ref
          .read(donationRepositoryProvider)
          .updateStatus(
            donationId: view.donation.id,
            status: status,
            actorId: widget.user.id,
            note: 'Administrator set status to ${status.label}.',
          );
      if (mounted) showMessage(context, 'Donation marked ${status.label}.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _cancel(DonationView view) async {
    final confirmed = await _confirm(
      title: 'Cancel this donation?',
      message:
          'The reserved quantity is released and the donor and NGO are '
          'notified. This cannot be undone.',
      confirmLabel: 'Cancel donation',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref
          .read(donationRepositoryProvider)
          .cancelDonation(
            donationId: view.donation.id,
            actorId: widget.user.id,
          );
      if (mounted) showMessage(context, 'Donation cancelled.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _regenerate(DonationView view) async {
    try {
      final count = await ref
          .read(donationRepositoryProvider)
          .generateMatches(view.donation.id);
      if (mounted) {
        showMessage(context, 'Recomputed $count match(es).');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _reassign(DonationView view, List<Ngo> ngos) async {
    if (ngos.isEmpty) {
      showMessage(context, 'No verified NGOs are available.');
      return;
    }
    final selected = await showModalBottomSheet<Ngo>(
      context: context,
      useSafeArea: true,
      builder: (context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Reassign donation',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Choose a verified NGO for "${view.donation.title}".',
            style: TextStyle(
              fontSize: 11,
              color: context.palette.textLight,
            ),
          ),
          SizedBox(height: 12),
          for (final ngo in ngos)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: context.palette.primarySoft,
                child: Icon(
                  iconForCategory(ngo.causeCategory),
                  color: context.palette.primary,
                  size: 20,
                ),
              ),
              title: Text(
                ngo.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${ngo.causeCategory.label} · ${ngo.address}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: view.donation.assignedNgoId == ngo.id
                  ? Icon(Icons.check, color: context.palette.primary)
                  : null,
              onTap: () => Navigator.pop(context, ngo),
            ),
        ],
      ),
    );
    if (selected == null) return;
    try {
      await ref
          .read(donationRepositoryProvider)
          .reassignNgo(
            donationId: view.donation.id,
            ngoId: selected.id,
            actorId: widget.user.id,
          );
      if (mounted) showMessage(context, 'Reassigned to ${selected.name}.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _openDetail(DonationView view) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DonationDetailScreen(
          donationId: view.donation.id,
          user: widget.user,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final donations =
        ref.watch(allDonationsProvider).asData?.value ??
        const <DonationView>[];
    final verifiedNgos =
        ref.watch(verifiedNgosProvider).asData?.value ?? const <Ngo>[];
    final visible = _filter == null
        ? donations
        : donations
              .where((view) => view.donation.status == _filter)
              .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [
        Text(
          '${donations.length} donations · '
          '${donations.where((view) => view.donation.status.isOpen).length} open',
          style: TextStyle(color: context.palette.textLight, fontSize: 12),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('All'),
                  selected: _filter == null,
                  selectedColor: context.palette.primarySoft,
                  onSelected: (_) => setState(() => _filter = null),
                ),
              ),
              for (final status in DonationStatus.values)
                Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(status.label),
                    selected: _filter == status,
                    selectedColor: context.palette.primarySoft,
                    onSelected: (_) => setState(() => _filter = status),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (visible.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.volunteer_activism_outlined,
              title: 'No donations to show',
              message: 'Donations matching this filter will appear here.',
            ),
          )
        else
          ...visible.map(
            (view) => _AdminDonationCard(
              view: view,
              onOpen: () => _openDetail(view),
              onComplete: () => _setStatus(view, DonationStatus.completed),
              onCancel: () => _cancel(view),
              onReassign: () => _reassign(view, verifiedNgos),
              onRegenerate: () => _regenerate(view),
            ),
          ),
      ],
    );
  }
}

class _AdminDonationCard extends StatelessWidget {
  const _AdminDonationCard({
    required this.view,
    required this.onOpen,
    required this.onComplete,
    required this.onCancel,
    required this.onReassign,
    required this.onRegenerate,
  });

  final DonationView view;
  final VoidCallback onOpen;
  final VoidCallback onComplete;
  final VoidCallback onCancel;
  final VoidCallback onReassign;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext context) {
    final donation = view.donation;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: backgroundForDonationStatus(context, donation.status),
                  child: Icon(
                    iconForCategory(donation.category),
                    color: colorForDonationStatus(context, donation.status),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        donation.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${view.donorName} → '
                        '${view.ngoName ?? 'unassigned'} · '
                        '${quantityLabel(donation.quantity, donation.unit)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: context.palette.textLight,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${donation.source.label} · '
                        '${formatRelative(donation.createdAt)}',
                        style: TextStyle(
                          fontSize: 9,
                          color: context.palette.textLight,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: donation.status.label,
                  color: colorForDonationStatus(context, donation.status),
                  background: backgroundForDonationStatus(context, donation.status),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Donation actions',
                  onSelected: (value) => switch (value) {
                    'complete' => onComplete(),
                    'cancel' => onCancel(),
                    'reassign' => onReassign(),
                    'matches' => onRegenerate(),
                    'open' => onOpen(),
                    _ => null,
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'open',
                      child: Text('View details'),
                    ),
                    if (!donation.status.isFinished)
                      const PopupMenuItem(
                        value: 'complete',
                        child: Text('Mark completed'),
                      ),
                    if (!donation.status.isFinished)
                      const PopupMenuItem(
                        value: 'reassign',
                        child: Text('Reassign NGO'),
                      ),
                    const PopupMenuItem(
                      value: 'matches',
                      child: Text('Recompute matches'),
                    ),
                    if (donation.status.canCancel)
                      const PopupMenuItem(
                        value: 'cancel',
                        child: Text('Cancel donation'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
