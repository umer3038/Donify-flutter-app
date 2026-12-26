import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../notifications/notifications_screen.dart';
import 'donation_composer_screen.dart';
import 'history_screen.dart';
import '../profile/profile_screen.dart';
import 'home_screen.dart';
import 'impact_screen.dart';
import 'ngo_requests_screen.dart';
import 'request_donation_screen.dart';
import 'schedules/schedules_screen.dart';
import 'verified_ngos_screen.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

/// Shows whether everything saved on this device has reached the server.
///
/// The app saves offline first, so a donor must be able to see that a donation
/// is safe here and will upload when the connection returns.
class _SyncStatusChip extends ConsumerWidget {
  const _SyncStatusChip();

  Future<void> _syncNow(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final report = await ref.read(syncServiceProvider).syncNow();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            !report.online
                ? 'Offline. Changes are saved on this device.'
                : report.remaining == 0
                ? 'All changes are uploaded.'
                : '${report.remaining} change(s) still waiting to upload.',
          ),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Sync failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final service = ref.watch(syncServiceProvider);
    final pending = ref.watch(pendingSyncCountProvider).asData?.value ?? 0;

    final IconData icon;
    final String label;
    final Color color;
    if (!service.isConfigured || !service.isReady) {
      icon = Icons.cloud_off_outlined;
      label = pending > 0 ? 'Offline · $pending' : 'Offline';
      color = palette.textLight;
    } else if (pending > 0) {
      icon = Icons.cloud_upload_outlined;
      label = '$pending to upload';
      color = palette.amberText;
    } else {
      icon = Icons.cloud_done_outlined;
      label = 'Saved';
      color = palette.primary;
    }

    return Tooltip(
      message: 'Tap to sync now',
      child: TextButton.icon(
        onPressed: () => _syncNow(context, ref),
        icon: Icon(icon, size: 16, color: color),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    final user = widget.user;
    if (user.isDonor) {
      Future.microtask(() async {
        try {
          await ref
              .read(donationRepositoryProvider)
              .reconcileDonorPoints(user.id);
        } catch (_) {
          // Points catch up on the next launch if this pass fails.
        }
      });
    }
  }

  bool get _isNgo => widget.user.isNgo;

  AppUser get _user =>
      ref.read(currentUserProvider).asData?.value ?? widget.user;

  void _openDonation({String? categoryId, String? ngoId}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            DonationComposerScreen(user: _user, initialNgoId: ngoId),
      ),
    );
  }

  Future<void> _openRequest() async {
    final ngoId = _user.ngoId;
    if (ngoId == null) {
      showMessage(context, 'No NGO profile is linked to this account.');
      return;
    }
    final ngo = await ref.read(ngoRepositoryProvider).findNgo(ngoId);
    if (!mounted) return;
    if (ngo == null || !ngo.active) {
      showMessage(
        context,
        'This NGO account is suspended. Contact the Donify administrator.',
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
      MaterialPageRoute(builder: (_) => RequestDonationScreen(user: _user)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final user = ref.watch(currentUserProvider).asData?.value ?? widget.user;
    final pages = _isNgo
        ? <Widget>[
            HomeScreen(
              user: user,
              onDonate: _openDonation,
              onManageRequests: () => setState(() => _selectedIndex = 1),
            ),
            NgoRequestsScreen(user: user),
            HistoryTab(user: user),
            ImpactTab(user: user),
          ]
        : <Widget>[
            HomeScreen(
              user: user,
              onDonate: _openDonation,
              onOpenSchedules: () => setState(() => _selectedIndex = 2),
              onOpenNgos: () => setState(() => _selectedIndex = 1),
              onOpenHistory: () => setState(() => _selectedIndex = 3),
            ),
            VerifiedNgosScreen(user: user),
            SchedulesScreen(user: user),
            HistoryTab(user: user),
            ImpactTab(user: user),
          ];

    final labels = _isNgo
        ? const ['Explore', 'Requests', 'History', 'Impact']
        : const ['Explore', 'NGOs', 'Scheduled', 'History', 'Impact'];

    final icons = _isNgo
        ? const [
            Icons.explore_outlined,
            Icons.handshake_outlined,
            Icons.history_outlined,
            Icons.insights_outlined,
          ]
        : const [
            Icons.explore_outlined,
            Icons.handshake_outlined,
            Icons.event_repeat_outlined,
            Icons.history_outlined,
            Icons.insights_outlined,
          ];

    final selectedIcons = _isNgo
        ? const [
            Icons.explore_rounded,
            Icons.handshake_rounded,
            Icons.history_rounded,
            Icons.insights_rounded,
          ]
        : const [
            Icons.explore_rounded,
            Icons.handshake_rounded,
            Icons.event_repeat_rounded,
            Icons.history_rounded,
            Icons.insights_rounded,
          ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [palette.primary, palette.primaryDark],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.volunteer_activism_rounded,
                size: 18,
                color: palette.isDark ? const Color(0xFF06281A) : Colors.white,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Donify',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                Text(
                  _isNgo ? 'NGO partner' : 'Donor',
                  style: TextStyle(
                    fontSize: 11,
                    color: palette.textLight,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          const _SyncStatusChip(),
          NotificationBell(user: widget.user),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ProfileScreen(user: user)),
            ),
            icon: ProfileAvatar(
              name: user.name,
              photoUrl: user.photoUrl,
              radius: 16,
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: AnimatedTabBody(
          index: _selectedIndex,
          child: IndexedStack(index: _selectedIndex, children: pages),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: [
          for (var index = 0; index < labels.length; index++)
            NavigationDestination(
              icon: Icon(icons[index]),
              selectedIcon: Icon(selectedIcons[index]),
              label: labels[index],
            ),
        ],
      ),
      floatingActionButton: _isNgo
          ? FloatingActionButton.extended(
              onPressed: _openRequest,
              backgroundColor: palette.primary,
              foregroundColor: palette.isDark
                  ? const Color(0xFF06281A)
                  : Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Request support'),
            )
          : FloatingActionButton.extended(
              onPressed: _openDonation,
              backgroundColor: palette.primary,
              foregroundColor: palette.isDark
                  ? const Color(0xFF06281A)
                  : Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Donate'),
            ),
    );
  }
}
