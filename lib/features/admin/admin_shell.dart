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
  ];

  static const _icons = [
    Icons.dashboard_outlined,
    Icons.business_outlined,
    Icons.volunteer_activism_outlined,
    Icons.event_repeat_outlined,
    Icons.people_outline,
  ];

  static const _selectedIcons = [
    Icons.dashboard_rounded,
    Icons.business_rounded,
    Icons.volunteer_activism_rounded,
    Icons.event_repeat_rounded,
    Icons.people_rounded,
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
    final palette = context.palette;
    final pages = <Widget>[
      AdminOverviewScreen(user: widget.user),
      AdminNgosScreen(user: widget.user),
      AdminDonationsScreen(user: widget.user),
      AdminSchedulesScreen(user: widget.user),
      AdminUsersScreen(user: widget.user),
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
                  'Donify Admin',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                Text(
                  _labels[_index],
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
          Container(
            margin: const EdgeInsets.symmetric(vertical: 14),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: palette.primarySoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: Text(
                'ADMIN',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 0.4,
                  fontWeight: FontWeight.w800,
                  color: palette.primary,
                ),
              ),
            ),
          ),
          NotificationBell(user: widget.user),
          PopupMenuButton<String>(
            tooltip: 'Account',
            onSelected: (value) async {
              switch (value) {
                case 'password':
                  await showChangePasswordDialog(context, user: widget.user);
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
                      widget.user.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.textDark,
                      ),
                    ),
                    Text(
                      widget.user.email,
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.textLight,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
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
          index: _index,
          child: IndexedStack(index: _index, children: pages),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: [
          for (var i = 0; i < _labels.length; i++)
            NavigationDestination(
              icon: Icon(_icons[i]),
              selectedIcon: Icon(_selectedIcons[i]),
              label: _labels[i],
            ),
        ],
      ),
    );
  }
}
