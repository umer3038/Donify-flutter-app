import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

class AdminNgosScreen extends StatelessWidget {
  const AdminNgosScreen({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const Material(
            color: Colors.transparent,
            child: TabBar(
              tabs: [
                Tab(text: 'Partners'),
                Tab(text: 'Requests'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _PartnersTab(user: user),
                _RequestsTab(user: user),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PartnersTab extends ConsumerStatefulWidget {
  const _PartnersTab({required this.user});

  final AppUser user;

  @override
  ConsumerState<_PartnersTab> createState() => _PartnersTabState();
}

class _PartnersTabState extends ConsumerState<_PartnersTab> {
  bool _pendingOnly = false;

  Future<void> _setVerification(Ngo ngo, VerificationStatus status) async {
    try {
      await ref
          .read(ngoRepositoryProvider)
          .setVerification(
            ngoId: ngo.id,
            status: status,
            actorId: widget.user.id,
          );
      if (mounted) {
        showMessage(
          context,
          '${ngo.name} is now ${status.label.toLowerCase()}.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _setActive(Ngo ngo, bool active) async {
    try {
      await ref
          .read(ngoRepositoryProvider)
          .setActive(ngoId: ngo.id, active: active, actorId: widget.user.id);
      if (mounted) {
        showMessage(
          context,
          active ? '${ngo.name} reactivated.' : '${ngo.name} suspended.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ngos = ref.watch(ngosProvider).asData?.value ?? const <Ngo>[];
    final visible = _pendingOnly
        ? ngos
              .where(
                (ngo) => ngo.verificationStatus == VerificationStatus.pending,
              )
              .toList()
        : ngos;
    final pending = ngos
        .where((ngo) => ngo.verificationStatus == VerificationStatus.pending)
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${ngos.length} partners · $pending pending review',
                style: TextStyle(
                  color: context.palette.textLight,
                  fontSize: 12,
                ),
              ),
            ),
            FilterChip(
              label: const Text('Pending only'),
              selected: _pendingOnly,
              onSelected: (value) => setState(() => _pendingOnly = value),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.verified_outlined,
              title: _pendingOnly ? 'Nothing awaiting review' : 'No NGOs yet',
              message: _pendingOnly
                  ? 'Every partner application has been reviewed.'
                  : 'NGO partner applications will appear here.',
            ),
          )
        else
          ...visible.map(
            (ngo) => _NgoAdminCard(
              ngo: ngo,
              onVerify: () =>
                  _setVerification(ngo, VerificationStatus.verified),
              onReject: () =>
                  _setVerification(ngo, VerificationStatus.rejected),
              onToggleActive: () => _setActive(ngo, !ngo.active),
            ),
          ),
      ],
    );
  }
}

class _NgoAdminCard extends StatelessWidget {
  const _NgoAdminCard({
    required this.ngo,
    required this.onVerify,
    required this.onReject,
    required this.onToggleActive,
  });

  final Ngo ngo;
  final VoidCallback onVerify;
  final VoidCallback onReject;
  final VoidCallback onToggleActive;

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
                      iconForCategory(ngo.causeCategory),
                      color: context.palette.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ngo.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${ngo.causeCategory.label} · ${ngo.address}',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      StatusPill(
                        label: ngo.verificationStatus.label,
                        color: colorForVerification(
                          context,
                          ngo.verificationStatus,
                        ),
                        background: backgroundForVerification(
                          context,
                          ngo.verificationStatus,
                        ),
                      ),
                      if (!ngo.active) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Suspended',
                          style: TextStyle(
                            fontSize: 9,
                            color: Color(0xFFC62828),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (ngo.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  ngo.description,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textLight,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '${ngo.contactEmail} · added ${formatDate(ngo.createdAt)}',
                style: TextStyle(
                  fontSize: 10,
                  color: context.palette.textLight,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (ngo.verificationStatus != VerificationStatus.verified)
                    FilledButton.icon(
                      onPressed: onVerify,
                      icon: const Icon(Icons.verified, size: 16),
                      label: const Text('Verify'),
                    ),
                  if (ngo.verificationStatus != VerificationStatus.rejected)
                    OutlinedButton.icon(
                      onPressed: onReject,
                      icon: const Icon(Icons.block, size: 16),
                      label: const Text('Reject'),
                    ),
                  TextButton.icon(
                    onPressed: onToggleActive,
                    icon: Icon(
                      ngo.active
                          ? Icons.pause_circle_outline
                          : Icons.play_circle_outline,
                      size: 16,
                    ),
                    label: Text(ngo.active ? 'Suspend' : 'Reactivate'),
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

class _RequestsTab extends ConsumerStatefulWidget {
  const _RequestsTab({required this.user});

  final AppUser user;

  @override
  ConsumerState<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends ConsumerState<_RequestsTab> {
  bool _openOnly = true;

  Future<void> _close(NgoRequestView view) async {
    try {
      await ref
          .read(ngoRepositoryProvider)
          .closeRequest(requestId: view.request.id, actorId: widget.user.id);
      if (mounted) showMessage(context, 'Request closed.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _markFulfilled(NgoRequestView view) async {
    final request = view.request;
    final updated = NgoRequest(
      id: request.id,
      ngoId: request.ngoId,
      title: request.title,
      category: request.category,
      quantityRequested: request.quantityRequested,
      quantityFulfilled: request.quantityRequested,
      unit: request.unit,
      urgency: request.urgency,
      status: RequestStatus.fulfilled,
      description: request.description,
      pickupAddress: request.pickupAddress,
      lat: request.lat,
      lng: request.lng,
      neededBy: request.neededBy,
      createdAt: request.createdAt,
      updatedAt: request.updatedAt,
    );
    try {
      await ref
          .read(ngoRepositoryProvider)
          .updateRequest(updated, actorId: widget.user.id);
      if (mounted) showMessage(context, 'Request marked fulfilled.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests =
        ref.watch(allRequestsProvider).asData?.value ??
        const <NgoRequestView>[];
    final visible = _openOnly
        ? requests.where((view) => view.request.isOpen).toList()
        : requests;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${requests.where((view) => view.request.isOpen).length} open of '
                '${requests.length} requests',
                style: TextStyle(
                  color: context.palette.textLight,
                  fontSize: 12,
                ),
              ),
            ),
            FilterChip(
              label: const Text('Open only'),
              selected: _openOnly,
              onSelected: (value) => setState(() => _openOnly = value),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.campaign_outlined,
              title: 'No requests',
              message: _openOnly
                  ? 'Every NGO request has been fulfilled or closed.'
                  : 'NGO requests will appear here once partners publish them.',
            ),
          )
        else
          ...visible.map(
            (view) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            backgroundColor: backgroundForUrgency(
                              context,
                              view.request.urgency,
                            ),
                            child: Icon(
                              iconForCategory(view.request.category),
                              color: colorForUrgency(
                                context,
                                view.request.urgency,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  view.request.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${view.ngo.name} · '
                                  '${view.request.category.label}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.palette.textLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (view.request.status.isOpen) ...[
                            const SizedBox(width: 8),
                            PopupMenuButton<String>(
                              tooltip: 'Request actions',
                              onSelected: (value) => switch (value) {
                                'fulfil' => _markFulfilled(view),
                                'close' => _close(view),
                                _ => null,
                              },
                              itemBuilder: (context) => [
                                if (view.request.quantityFulfilled <
                                    view.request.quantityRequested)
                                  const PopupMenuItem(
                                    value: 'fulfil',
                                    child: Text('Mark fulfilled'),
                                  ),
                                const PopupMenuItem(
                                  value: 'close',
                                  child: Text('Close request'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${view.request.quantityFulfilled} of '
                            '${view.request.quantityRequested} '
                            '${view.request.unit}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          StatusPill(
                            label: view.request.urgency.label,
                            color: colorForUrgency(
                              context,
                              view.request.urgency,
                            ),
                            background: backgroundForUrgency(
                              context,
                              view.request.urgency,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: view.request.progress,
                          minHeight: 7,
                          color: context.palette.primary,
                          backgroundColor: context.palette.primarySoft,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        view.request.neededBy == null
                            ? 'No deadline set'
                            : 'Needed by ${formatDate(view.request.neededBy)}',
                        style: TextStyle(
                          fontSize: 10,
                          color: context.palette.textLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
