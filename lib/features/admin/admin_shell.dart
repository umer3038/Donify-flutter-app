import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_exception.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../auth/change_password_dialog.dart';
import '../notifications/notifications_screen.dart';
import 'admin_data_screen.dart';
import 'admin_donations_screen.dart';
import 'admin_ngos_screen.dart';
import 'admin_overview_screen.dart';
import 'admin_schedules_screen.dart';
import 'admin_users_screen.dart';

/// Role-gated admin workspace. Only reachable through [AuthGate] for users
/// whose role is [UserRole.admin].
class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  int _index = 0;

  static const _labels = [
    'Overview',
    'Partners',
    'Donations',
    'Schedules',
    'Users',
    'Data',
  ];

  static const _icons = [
    Icons.dashboard_outlined,
    Icons.business_outlined,
    Icons.volunteer_activism_outlined,
    Icons.event_repeat_outlined,
    Icons.people_outline,
    Icons.storage_outlined,
  ];

  Future<void> _logout() async {
    try {
      await ref.read(authRepositoryProvider).logout();
    } on AppException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      AdminOverviewScreen(user: widget.user),
      AdminNgosScreen(user: widget.user),
      AdminDonationsScreen(user: widget.user),
      AdminSchedulesScreen(user: widget.user),
      AdminUsersScreen(user: widget.user),
      AdminDataScreen(user: widget.user),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Donify Admin',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              _labels[_index],
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textLight,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 14),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Center(
              child: Text(
                'ADMIN',
                style: TextStyle(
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
                child: Text(
                  widget.user.email,
                  style: const TextStyle(fontSize: 12),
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
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: [
          for (var i = 0; i < _labels.length; i++)
            NavigationDestination(
              icon: Icon(_icons[i]),
              label: _labels[i],
            ),
        ],
      ),
    );
  }
}
