import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme_controller.dart';
import '../../core/app_exception.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../auth/change_password_dialog.dart';
import '../notifications/notifications_screen.dart';
import 'donation_composer_screen.dart';
import 'edit_profile_screen.dart';
import 'history_screen.dart';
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

  Future<void> _openProfile() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EditProfileScreen(user: _user)));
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

  Future<void> _logout() async {
    try {
      await ref.read(authRepositoryProvider).logout();
    } on AppException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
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
          NotificationBell(user: widget.user),
          PopupMenuButton<String>(
            tooltip: 'Account',
            onSelected: (value) async {
              switch (value) {
                case 'profile':
                  await _openProfile();
                case 'password':
                  await showChangePasswordDialog(context, user: _user);
                case 'appearance':
                  await showAppearanceSheet(context, ref);
                case 'logout':
                  await _logout();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: palette.textDark,
                      ),
                    ),
                    Text(
                      user.email,
                      style: TextStyle(fontSize: 11, color: palette.textLight),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'profile',
                child: Row(
                  children: [
                    Icon(Icons.person_outline, size: 18),
                    SizedBox(width: 10),
                    Text('Edit profile'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'appearance',
                child: Row(
                  children: [
                    Icon(Icons.palette_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Appearance'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'password',
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, size: 18),
                    SizedBox(width: 10),
                    Text('Change password'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Log out'),
                  ],
                ),
              ),
            ],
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
