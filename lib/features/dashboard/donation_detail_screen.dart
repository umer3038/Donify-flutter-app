import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/cancel_reason_dialog.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../matching/match_card.dart';
import 'proof_of_delivery_sheet.dart';

class DonationDetailScreen extends ConsumerStatefulWidget {
  const DonationDetailScreen({
    super.key,
    required this.donationId,
    required this.user,
  });

  final String donationId;
  final AppUser user;

  @override
  ConsumerState<DonationDetailScreen> createState() =>
      _DonationDetailScreenState();
}

class _DonationDetailScreenState extends ConsumerState<DonationDetailScreen> {
  Timer? _ticker;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(seconds: 30),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _accept(String matchId) async {
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .acceptMatch(
            donationId: widget.donationId,
            matchId: matchId,
            actorId: widget.user.id,
          ),
      success: 'NGO matched. A 2-hour handoff window has started.',
    );
  }

  Future<void> _recompute() async {
    try {
      final count = await ref
          .read(donationRepositoryProvider)
          .generateMatches(widget.donationId);
      if (mounted) {
        showMessage(
          context,
          count == 0
              ? 'No matching NGO requests found right now.'
              : 'Found $count matching NGO requests.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _startTransit() async {
    final proof = await showProofOfDeliverySheet(
      context,
      title: 'Pickup photo',
      ctaLabel: 'Start drop-off',
      message:
          'Take a photo of the items you hand over. The NGO checks it against '
          'what arrives.',
      requirePhoto: true,
    );
    if (proof == null || !mounted) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .markInTransit(
            donationId: widget.donationId,
            actorId: widget.user.id,
            photo: proof.photo,
          ),
      success: 'Drop-off started. The NGO has been notified.',
    );
  }

  Future<void> _confirmHandover() async {
    final confirmed = await _confirm(
      title: 'Confirm the handoff?',
      message:
          'Only confirm once the NGO has the items. This closes the handoff '
          'window and frees you from the expiry timer.',
      confirmLabel: 'Yes, handed over',
    );
    if (!confirmed) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .confirmReceipt(
            donationId: widget.donationId,
            actorId: widget.user.id,
          ),
      success: 'Handoff recorded. The NGO can now complete the donation.',
    );
  }

  Future<void> _confirmReceipt() async {
    final proof = await showProofOfDeliverySheet(
      context,
      ctaLabel: 'Items received',
      message:
          'Take a photo of the items you received. The donor sees it, and the '
          'donation can only complete once both photos are in.',
      requirePhoto: true,
    );
    if (proof == null || !mounted) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .confirmReceipt(
            donationId: widget.donationId,
            actorId: widget.user.id,
            byNgo: true,
            proofPhoto: proof.photo,
            proofNote: proof.note,
          ),
      success: proof.hasContent
          ? 'Receipt confirmed with proof. The donor can see it.'
          : 'Receipt confirmed.',
    );
  }

  /// Adds proof later, for a donation that is already marked as received.
  Future<void> _addProof() async {
    final proof = await showProofOfDeliverySheet(
      context,
      title: 'Add proof of delivery',
      ctaLabel: 'Save proof',
      message: 'The donor sees this proof on the donation.',
      requireContent: true,
    );
    if (proof == null || !mounted) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .addProofOfDelivery(
            donationId: widget.donationId,
            actorId: widget.user.id,
            photo: proof.photo,
            note: proof.note,
          ),
      success: 'Proof saved. The donor can see it.',
    );
  }

  Future<void> _completeDonation() async {
    final confirmed = await _confirm(
      title: 'Complete this donation?',
      message:
          'Mark the handoff complete once the items are recorded in your '
          'inventory.',
      confirmLabel: 'Complete donation',
    );
    if (!confirmed) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .completeDonation(
            donationId: widget.donationId,
            actorId: widget.user.id,
          ),
      success: 'Donation completed. Thank you for the impact!',
    );
  }

  Future<void> _cancel() async {
    final reason = await showCancelReasonDialog(context);
    if (reason == null || !mounted) return;
    await _run(
      () => ref
          .read(donationRepositoryProvider)
          .cancelDonation(
            donationId: widget.donationId,
            actorId: widget.user.id,
            reason: reason,
          ),
      success: 'Donation cancelled.',
    );
  }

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

  Future<void> _run(
    Future<void> Function() action, {
    required String success,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, success);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String label, String? value) async {
    if (value == null || value.trim().isEmpty) {
      showMessage(context, 'No $label is available for this donation.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) showMessage(context, '$label copied: $value');
  }

  @override
  Widget build(BuildContext context) {
    final viewAsync = ref.watch(donationViewProvider(widget.donationId));
    final matchesAsync = ref.watch(matchesProvider(widget.donationId));

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Donation details',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Recompute matches',
            onPressed: _busy ? null : _recompute,
            icon: const Icon(Icons.auto_awesome),
          ),
        ],
      ),
      body: viewAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Could not load this donation.\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (view) {
          if (view == null) {
            return const Center(child: Text('Donation not found.'));
          }
          final donation = view.donation;
          final matches = matchesAsync.asData?.value ?? const [];
          final accepted = matches
              .where((match) => match.status == MatchStatus.accepted)
              .toList();
          final suggestions = matches
              .where((match) => match.status == MatchStatus.suggested)
              .toList();
          final isDonor = widget.user.id == donation.donorId;
          // A split donation belongs to every NGO that holds part of it, not
          // only to the last one that was assigned.
          final isAssignedNgo =
              widget.user.ngoId != null &&
              (widget.user.ngoId == donation.assignedNgoId ||
                  accepted.any((match) => match.ngo.id == widget.user.ngoId));
          final isAdmin = widget.user.isAdmin;
          final activeHandoff =
              (donation.status == DonationStatus.awaitingPickup ||
                  donation.status == DonationStatus.inTransit) &&
              donation.handoffExpiresAt != null &&
              !donation.status.isFinished;
          final ngoAsync = donation.assignedNgoId == null
              ? null
              : ref.watch(ngoProvider(donation.assignedNgoId!));
          final ngo = ngoAsync?.asData?.value;

          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      donation.title,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(
                    label: donation.statusLabel,
                    color: colorForDonationStatus(context, donation.status),
                    background: backgroundForDonationStatus(
                      context,
                      donation.status,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${donation.source.label} · ${formatRelative(donation.createdAt)}',
                style: TextStyle(color: context.palette.textLight),
              ),
              const SizedBox(height: 18),
              _LifecycleTimeline(status: donation.status),
              const SizedBox(height: 16),
              if (activeHandoff)
                AppCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.timer_outlined,
                          color: context.palette.primary,
                          size: 40,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Handoff window remaining',
                          style: TextStyle(color: context.palette.textLight),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          formatCountdown(donation.handoffExpiresAt),
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w800,
                            color: context.palette.primary,
                          ),
                        ),
                        Text(
                          'If the handoff is not confirmed, the donation returns '
                          'to your open donations and the reserved quantity is '
                          'released automatically.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (activeHandoff) const SizedBox(height: 16),
              AppCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      _InfoRow(
                        icon: Icons.inventory_2_outlined,
                        title: 'Quantity',
                        value: donation.quantityFulfilled > 0
                            ? '${donation.quantityFulfilled} of '
                                  '${quantityLabel(donation.quantity, donation.unit)} '
                                  'matched · ${donation.remaining} remaining · '
                                  '${donation.condition}'
                            : '${quantityLabel(donation.quantity, donation.unit)} · '
                                  '${donation.condition}',
                      ),
                      if (!isDonor)
                        _InfoRow(
                          icon: Icons.person_outline,
                          title: 'Donor',
                          value: view.donorName,
                        ),
                      _InfoRow(
                        icon: Icons.verified_outlined,
                        title: 'Matched NGO',
                        value:
                            view.ngoName ??
                            'Not matched yet — choose a suggestion below',
                      ),
                      if (view.requestTitle != null)
                        _InfoRow(
                          icon: Icons.campaign_outlined,
                          title: 'NGO request',
                          value: view.requestTitle!,
                        ),
                      _InfoRow(
                        icon: Icons.location_on_outlined,
                        title: 'Pickup location',
                        value: donation.pickupAddress.isEmpty
                            ? 'Not provided'
                            : donation.pickupAddress,
                      ),
                      if (donation.scheduledFor != null)
                        _InfoRow(
                          icon: Icons.event_repeat,
                          title: 'Scheduled for',
                          value: formatDateTime(donation.scheduledFor),
                        ),
                      _InfoRow(
                        icon: Icons.category_outlined,
                        title: 'Category',
                        value: donation.category.label,
                      ),
                      if (donation.cancelReason != null)
                        _InfoRow(
                          icon: Icons.cancel_outlined,
                          title: 'Cancellation reason',
                          value:
                              '${donation.cancelReason!}'
                              '${donation.cancelledAt == null ? '' : ' · ${formatDateTime(donation.cancelledAt)}'}',
                        ),
                    ],
                  ),
                ),
              ),
              if (donation.hasPickupPhoto) ...[
                AppCard(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.local_shipping_outlined,
                              color: context.palette.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Pickup photo',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (donation.pickupAt != null)
                              Text(
                                formatDateTime(donation.pickupAt),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: context.palette.textLight,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: PhotoImage(
                            photo: donation.pickupPhoto!,
                            width: double.infinity,
                            height: 200,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Added by the donor when the items left for the NGO.',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (donation.hasProof) ...[
                AppCard(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.photo_camera_outlined,
                              color: context.palette.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Proof of delivery',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (donation.proofAt != null)
                              Text(
                                formatDateTime(donation.proofAt),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: context.palette.textLight,
                                ),
                              ),
                          ],
                        ),
                        if (donation.proofPhoto != null &&
                            donation.proofPhoto!.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: PhotoImage(
                              photo: donation.proofPhoto!,
                              width: double.infinity,
                              height: 200,
                            ),
                          ),
                        ],
                        if (donation.proofNote != null &&
                            donation.proofNote!.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            donation.proofNote!,
                            style: const TextStyle(fontSize: 12, height: 1.4),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          isDonor
                              ? 'Added by the NGO when the items arrived.'
                              : 'This proof is visible to the donor.',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              const SizedBox(height: 20),
              ..._actionButtons(
                donation,
                isDonor: isDonor,
                isAssignedNgo: isAssignedNgo,
                isAdmin: isAdmin,
              ),
              if (accepted.isNotEmpty) ...[
                SectionHeading(
                  title: accepted.length > 1
                      ? 'Accepted matches (${accepted.length} NGOs)'
                      : 'Accepted match',
                  subtitle: accepted.length > 1
                      ? 'This donation is split. Each NGO reserved the amount '
                            'shown on its card.'
                      : null,
                ),
                const SizedBox(height: 8),
                for (final match in accepted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: MatchCard(match: match),
                  ),
                const SizedBox(height: 6),
              ],
              if (suggestions.isNotEmpty) ...[
                SectionHeading(
                  title: accepted.isEmpty
                      ? 'Smart NGO matches'
                      : 'Alternative matches',
                  subtitle:
                      'Smart ranking by location distance, category and item '
                      'words. It runs on the device, so it needs no paid service '
                      'and works offline. Each card shows why it matched.',
                  action: 'Refresh',
                  onAction: _recompute,
                ),
                const SizedBox(height: 10),
                for (final match in suggestions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: MatchCard(
                      match: match,
                      action: isDonor && donation.status.isAssignable
                          ? FilledButton.icon(
                              onPressed: match.storedId == null || _busy
                                  ? null
                                  : () => _accept(match.storedId!),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Select NGO'),
                            )
                          : null,
                    ),
                  ),
              ] else if (accepted.isEmpty && donation.status.isAssignable)
                AppCard(
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: 'No matching request yet',
                    message: 'No verified NGO currently needs this item in range. Refresh later or adjust the donation.',
                    actionLabel: 'Find matches',
                    onAction: _recompute,
                  ),
                ),
              const SizedBox(height: 18),
              if (isDonor && view.ngoName != null) ...[
                AppCard(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: context.palette.primarySoft,
                      child: Icon(
                        Icons.mail_outline,
                        color: context.palette.primary,
                      ),
                    ),
                    title: Text(
                      ngo?.contactEmail ?? 'Contact ${view.ngoName}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      ngo == null
                          ? 'Email unavailable'
                          : '${ngo.address.isEmpty ? 'Address not shared' : ngo.address} · ${ngo.contactEmail}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: IconButton(
                      tooltip: 'Copy NGO email',
                      onPressed: () => _copy('NGO email', ngo?.contactEmail),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (!isDonor) ...[
                AppCard(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: context.palette.primarySoft,
                      child: Icon(
                        Icons.mail_outline,
                        color: context.palette.primary,
                      ),
                    ),
                    title: Text(
                      view.donorEmail ?? 'Donor contact unavailable',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: const Text(
                      'Coordinate the pickup directly with the donor.',
                      style: TextStyle(fontSize: 11),
                    ),
                    trailing: IconButton(
                      tooltip: 'Copy donor email',
                      onPressed: () => _copy('Donor email', view.donorEmail),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: context.palette.primarySoft,
                      child: Icon(
                        Icons.location_on_outlined,
                        color: context.palette.primary,
                      ),
                    ),
                    title: const Text(
                      'Copy pickup details',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      donation.pickupAddress.isEmpty
                          ? 'No pickup address provided'
                          : donation.pickupAddress,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: IconButton(
                      tooltip: 'Copy pickup address',
                      onPressed: () =>
                          _copy('Pickup address', donation.pickupAddress),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'This donation is stored on your device and queued for sync.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  color: context.palette.textLight,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _actionButtons(
    Donation donation, {
    required bool isDonor,
    required bool isAssignedNgo,
    required bool isAdmin,
  }) {
    final widgets = <Widget>[];
    final busy = _busy;

    if (isDonor) {
      if (donation.status == DonationStatus.awaitingPickup) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _startTransit,
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Start drop-off'),
            ),
          ),
        );
      }
      if (donation.status == DonationStatus.inTransit) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _confirmHandover,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('I handed it over'),
            ),
          ),
        );
      }
      if (donation.status == DonationStatus.received) {
        widgets.add(
          Container(
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.palette.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.hourglass_bottom, color: context.palette.primary),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'The NGO confirmed receipt. They will complete the donation '
                    'once it is recorded in their inventory. Proof of delivery '
                    'appears on this page when the NGO adds it.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      if (donation.status.canCancel) {
        widgets.add(const SizedBox(height: 10));
        widgets.add(
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: busy ? null : _cancel,
              icon: const Icon(Icons.close),
              label: const Text('Cancel donation'),
            ),
          ),
        );
      }
    } else if (isAssignedNgo) {
      if (donation.status == DonationStatus.awaitingPickup ||
          donation.status == DonationStatus.inTransit) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _confirmReceipt,
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Confirm receipt'),
            ),
          ),
        );
      }
      if (donation.status == DonationStatus.received) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _completeDonation,
              icon: const Icon(Icons.task_alt),
              label: const Text('Complete donation'),
            ),
          ),
        );
        if (!donation.hasProof) {
          widgets.add(const SizedBox(height: 10));
          widgets.add(
            SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: busy ? null : _addProof,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Add proof of delivery'),
              ),
            ),
          );
        }
      }
    } else if (isAdmin && donation.status.isOpen) {
      if (donation.status == DonationStatus.awaitingPickup ||
          donation.status == DonationStatus.inTransit) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _confirmReceipt,
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Mark received (admin)'),
            ),
          ),
        );
      }
      if (donation.status == DonationStatus.received) {
        widgets.add(
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: busy ? null : _completeDonation,
              icon: const Icon(Icons.task_alt),
              label: const Text('Complete donation (admin)'),
            ),
          ),
        );
      }
    }
    if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 14));
    return widgets;
  }
}

class _LifecycleTimeline extends StatelessWidget {
  const _LifecycleTimeline({required this.status});

  final DonationStatus status;

  static const _steps = [
    DonationStatus.queued,
    DonationStatus.matched,
    DonationStatus.inTransit,
    DonationStatus.received,
    DonationStatus.completed,
  ];

  int get _currentIndex => switch (status) {
    DonationStatus.draft || DonationStatus.queued => 0,
    DonationStatus.matched || DonationStatus.awaitingPickup => 1,
    DonationStatus.inTransit => 2,
    DonationStatus.received => 3,
    DonationStatus.completed => 4,
    DonationStatus.cancelled || DonationStatus.expired => -1,
  };

  @override
  Widget build(BuildContext context) {
    if (status == DonationStatus.cancelled ||
        status == DonationStatus.expired) {
      return AppCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                status == DonationStatus.cancelled
                    ? Icons.cancel_outlined
                    : Icons.timer_off_outlined,
                color: Colors.red.shade700,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status == DonationStatus.cancelled
                      ? 'This donation was cancelled.'
                      : 'This donation expired before it was completed.',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final current = _currentIndex;
    return AppCard(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            for (var index = 0; index < _steps.length; index++) ...[
              if (index > 0)
                Expanded(
                  child: Container(
                    height: 2,
                    color: index <= current
                        ? context.palette.primary
                        : context.palette.border,
                  ),
                ),
              Column(
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: index <= current
                        ? context.palette.primary
                        : context.palette.surfaceAlt,
                    child: Icon(
                      index < current
                          ? Icons.check
                          : index == current
                          ? Icons.circle
                          : Icons.circle_outlined,
                      size: 11,
                      color: index <= current
                          ? context.scheme.onPrimary
                          : context.palette.textLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: 58,
                    child: Text(
                      _stepLabel(_steps[index]),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: index == current
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: index <= current
                            ? context.palette.textDark
                            : context.palette.textLight,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _stepLabel(DonationStatus step) => switch (step) {
    DonationStatus.queued => 'Posted',
    DonationStatus.matched => 'Matched',
    DonationStatus.inTransit => 'On the way',
    DonationStatus.received => 'Received',
    DonationStatus.completed => 'Completed',
    _ => step.label,
  };
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      backgroundColor: context.palette.primarySoft,
      child: Icon(icon, color: context.palette.primary, size: 20),
    ),
    title: Text(
      title,
      style: TextStyle(fontSize: 11, color: context.palette.textLight),
    ),
    subtitle: Text(
      value,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: context.palette.textDark,
      ),
    ),
  );
}
