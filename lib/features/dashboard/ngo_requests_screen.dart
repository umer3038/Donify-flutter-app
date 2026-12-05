import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import 'request_donation_screen.dart';

/// Request management for NGO partners. Also reachable from the donor home
/// shortcuts, so it can render its own app bar when pushed as a route.
class NgoRequestsScreen extends ConsumerStatefulWidget {
  const NgoRequestsScreen({
    super.key,
    required this.user,
    this.showAppBar = false,
  });

  final AppUser user;
  final bool showAppBar;

  @override
  ConsumerState<NgoRequestsScreen> createState() => _NgoRequestsScreenState();
}

class _NgoRequestsScreenState extends ConsumerState<NgoRequestsScreen> {
  bool _openOnly = true;

  Future<void> _createRequest() async {
    final ngoId = widget.user.ngoId;
    if (ngoId == null) {
      showMessage(context, 'No NGO profile is linked to this account.');
      return;
    }
    final ngo = await ref.read(ngoRepositoryProvider).findNgo(ngoId);
    if (!mounted) return;
    if (ngo == null || !ngo.active) {
      showMessage(
        context,
        'This NGO account is suspended and cannot publish requests.',
      );
      return;
    }
    if (!ngo.verificationStatus.canReceiveDonations) {
      showMessage(
        context,
        'Your organisation must be verified before publishing requests.',
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RequestDonationScreen(user: widget.user),
      ),
    );
  }

  Future<void> _closeRequest(NgoRequestView view) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close this request?'),
        content: Text(
          'Donors will no longer see "${view.request.title}". '
          'To keep the platform fair, ${view.request.category.label.toLowerCase()} '
          'requests can be published again after a one-hour cooldown.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it open'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close request'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(ngoRepositoryProvider)
          .closeRequest(
            requestId: view.request.id,
            actorId: widget.user.id,
          );
      if (mounted) showMessage(context, 'Request closed.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ngoId = widget.user.ngoId;
    if (ngoId == null) {
      return _shell(
        AppCard(
          child: EmptyState(
            icon: Icons.business_outlined,
            title: 'No NGO profile linked',
            message:
                'Ask a Donify administrator to link this account to an NGO partner.',
          ),
        ),
      );
    }

    final async = ref.watch(ngoRequestsProvider(ngoId));
    final cooldowns =
        ref.watch(ngoCooldownsProvider(ngoId)).asData?.value ?? const [];
    final ngo = ref.watch(ngoProvider(ngoId)).asData?.value;
    final verified =
        ngo?.verificationStatus.canReceiveDonations ?? false;
    final active = ngo?.active ?? false;
    final canPublish = verified && active;
    final requests = async.asData?.value ?? const <NgoRequestView>[];
    final visible = _openOnly
        ? requests.where((view) => view.request.isOpen).toList()
        : requests;
    final itemCount = requests
        .where((view) => view.request.isOpen)
        .fold<int>(0, (sum, view) => sum + view.request.remaining);

    return _shell(
      ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Requests',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$itemCount items still needed across '
                      '${requests.where((view) => view.request.isOpen).length} open requests',
                      style: TextStyle(
                        color: context.palette.textLight,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: canPublish ? _createRequest : null,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New'),
              ),
            ],
          ),
          if (!canPublish) ...[
            const SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.palette.amber,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    active
                        ? Icons.pending_actions
                        : Icons.pause_circle_outline,
                    color: context.palette.amberText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ngo == null
                          ? 'Loading your organisation…'
                          : !active
                          ? 'Your organisation is suspended. Contact the Donify '
                                'administrator before publishing new requests.'
                          : 'Your organisation is '
                                '${ngo.verificationStatus.label.toLowerCase()}. '
                                'You can publish requests once an administrator '
                                'verifies it.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (cooldowns.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.palette.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.hourglass_bottom,
                        size: 18,
                        color: context.palette.primary,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Category cooldown',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: context.palette.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final cooldown in cooldowns)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${cooldown.category.label} requests open again at '
                        '${formatTime(cooldown.expiresAt)} '
                        '(${formatRelative(cooldown.expiresAt)}).',
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Open')),
              ButtonSegment(value: false, label: Text('All')),
            ],
            selected: {_openOnly},
            onSelectionChanged: (value) =>
                setState(() => _openOnly = value.first),
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            AppCard(
              child: EmptyState(
                icon: Icons.campaign_outlined,
                title: _openOnly ? 'No open requests' : 'No requests yet',
                message:
                    'Describe what your community needs and verified donors will be matched to it.',
                actionLabel: 'Create a request',
                onAction: canPublish ? _createRequest : null,
              ),
            )
          else
            ...visible.map(
              (view) => _RequestCard(
                view: view,
                onClose: view.request.isOpen
                    ? () => _closeRequest(view)
                    : null,
              ),
            ),
        ],
      ),
      canPublish: canPublish,
    );
  }

  Widget _shell(Widget child, {bool canPublish = false}) {
    if (!widget.showAppBar) return child;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Requests',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(child: child),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: canPublish ? _createRequest : null,
        backgroundColor: canPublish ? context.palette.primary : context.palette.textLight,
        foregroundColor: context.scheme.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text('Request support'),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.view, this.onClose});

  final NgoRequestView view;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final request = view.request;
    return Padding(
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
                    backgroundColor: backgroundForUrgency(context, request.urgency),
                    child: Icon(
                      iconForCategory(request.category),
                      color: colorForUrgency(context, request.urgency),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          request.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${request.category.label} · ${request.status.label}',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: request.urgency.label,
                    color: colorForUrgency(context, request.urgency),
                    background: backgroundForUrgency(context, request.urgency),
                  ),
                  if (onClose != null)
                    PopupMenuButton<String>(
                      tooltip: 'Request actions',
                      onSelected: (_) => onClose!(),
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'close',
                          child: Text('Close request'),
                        ),
                      ],
                    ),
                ],
              ),
              if (request.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  request.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.palette.textLight,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${request.quantityFulfilled} of '
                    '${request.quantityRequested} ${request.unit}',
                    style: const TextStyle(fontSize: 11),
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
              const SizedBox(height: 8),
              Text(
                request.neededBy == null
                    ? 'No deadline set'
                    : 'Needed by ${formatDate(request.neededBy)} '
                          '(${formatRelative(request.neededBy)})',
                style: TextStyle(
                  fontSize: 10,
                  color: context.palette.textLight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
