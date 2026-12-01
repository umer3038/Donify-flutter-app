import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_exception.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../auth/change_password_dialog.dart';
import '../notifications/notifications_screen.dart';
import 'donation_composer_screen.dart';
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

  bool get _isNgo => widget.user.isNgo;

  void _openDonation({String? categoryId, String? ngoId}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DonationComposerScreen(
          user: widget.user,
          initialNgoId: ngoId,
        ),
      ),
    );
  }

  Future<void> _openRequest() async {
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
      MaterialPageRoute(
        builder: (_) => RequestDonationScreen(user: widget.user),
      ),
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
    final pages = _isNgo
        ? <Widget>[
            HomeScreen(
              user: widget.user,
              onDonate: _openDonation,
              onManageRequests: () => setState(() => _selectedIndex = 1),
            ),
            NgoRequestsScreen(user: widget.user),
            HistoryTab(user: widget.user),
            ImpactTab(user: widget.user),
          ]
        : <Widget>[
            HomeScreen(
              user: widget.user,
              onDonate: _openDonation,
              onOpenSchedules: () => setState(() => _selectedIndex = 2),
              onOpenNgos: () => setState(() => _selectedIndex = 1),
              onOpenHistory: () => setState(() => _selectedIndex = 3),
            ),
            VerifiedNgosScreen(user: widget.user),
            SchedulesScreen(user: widget.user),
            HistoryTab(user: widget.user),
            ImpactTab(user: widget.user),
          ];

    final labels = _isNgo
        ? const ['Explore', 'Requests', 'History', 'Impact']
        : const ['Explore', 'NGOs', 'Scheduled', 'History', 'Impact'];

    final icons = _isNgo
        ? const [
            Icons.explore_outlined,
            Icons.handshake_outlined,
            Icons.history,
            Icons.insights_outlined,
          ]
        : const [
            Icons.explore_outlined,
            Icons.handshake_outlined,
            Icons.event_repeat_outlined,
            Icons.history,
            Icons.insights_outlined,
          ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Donify',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: Text(
                _isNgo ? 'NGO' : 'Donor',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          NotificationBell(user: widget.user),
          PopupMenuButton<String>(
            tooltip: 'Account',
            onSelected: (value) async {
              if (value == 'password') {
                await showChangePasswordDialog(context, user: widget.user);
              } else if (value == 'logout') {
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
                      widget.user.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      widget.user.email,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'password',
                child: Text('Change password'),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Text('Log out'),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(index: _selectedIndex, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: [
          for (var index = 0; index < labels.length; index++)
            NavigationDestination(
              icon: Icon(icons[index]),
              label: labels[index],
            ),
        ],
      ),
      floatingActionButton: _isNgo
          ? FloatingActionButton.extended(
              onPressed: _openRequest,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Request support'),
            )
          : FloatingActionButton.extended(
              onPressed: _openDonation,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Donate'),
            ),
    );
  }
}
