import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme_controller.dart';
import '../../core/app_exception.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import '../auth/change_password_dialog.dart';
import '../dashboard/edit_profile_screen.dart';

/// The account area. Everything that belongs to the signed-in user lives here:
/// the profile details, the look of the app, the password and the way out.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, required this.user});

  final AppUser user;

  Future<void> _changePassword(BuildContext context, AppUser account) async {
    await showChangePasswordDialog(context, user: account);
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).logout();
      if (context.mounted) Navigator.of(context).popUntil((route) => false);
    } on AppException catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    // The signed-in row can change while this screen is open, for example after
    // a photo update, so read the live copy first.
    final live = ref.watch(currentUserProvider).asData?.value ?? user;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Profile',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            Row(
              children: [
                ProfileAvatar(
                  name: live.name,
                  photoUrl: live.photoUrl,
                  radius: 30,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        live.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        live.email,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textLight,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.primarySoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          live.role.label,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: palette.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (!live.isAdmin)
              _ProfileTile(
                icon: Icons.person_outline,
                title: 'Edit profile',
                subtitle: live.isNgo
                    ? 'Name, phone, photo, location and NGO details'
                    : 'Name, phone, photo and location',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => EditProfileScreen(user: live),
                  ),
                ),
              ),
            _ProfileTile(
              icon: Icons.palette_outlined,
              title: 'Appearance',
              subtitle: 'Light, dark or follow the system theme',
              onTap: () => showAppearanceSheet(context, ref),
            ),
            _ProfileTile(
              icon: Icons.lock_outline,
              title: 'Change password',
              subtitle: 'Use at least 6 characters',
              onTap: () => _changePassword(context, live),
            ),
            _ProfileTile(
              icon: Icons.logout_rounded,
              title: 'Log out',
              subtitle: 'Sign out on this device',
              danger: true,
              onTap: () => _logout(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = danger ? Theme.of(context).colorScheme.error : palette.textDark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: danger
                        ? Theme.of(context).colorScheme.error.withValues(alpha: 0.12)
                        : palette.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: danger ? color : palette.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.textLight,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: palette.textLight,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
