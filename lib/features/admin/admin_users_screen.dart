import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

class AdminUsersScreen extends ConsumerStatefulWidget {
  const AdminUsersScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends ConsumerState<AdminUsersScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _changeRole(AppUser account, List<Ngo> ngos) async {
    final role = await showDialog<UserRole>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Role for ${account.name}'),
        children: [
          for (final option in UserRole.values)
            ListTile(
              leading: Icon(
                iconForRole(option),
                color: context.palette.primary,
              ),
              title: Text(option.label),
              trailing: account.role == option
                  ? Icon(Icons.check, color: context.palette.primary)
                  : null,
              onTap: () => Navigator.pop(context, option),
            ),
        ],
      ),
    );
    if (role == null || role == account.role) return;
    if (!mounted) return;

    String? ngoId;
    if (role == UserRole.ngoAdmin) {
      if (ngos.isEmpty) {
        showMessage(
          context,
          'Create or verify an NGO before assigning this role.',
        );
        return;
      }
      final picked = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Link an NGO partner'),
          children: [
            for (final ngo in ngos)
              ListTile(
                leading: Icon(
                  Icons.business_outlined,
                  color: context.palette.primary,
                ),
                title: Text(ngo.name),
                subtitle: Text(ngo.causeCategory.label),
                trailing: account.ngoId == ngo.id
                    ? Icon(Icons.check, color: context.palette.primary)
                    : null,
                onTap: () => Navigator.pop(context, ngo.id),
              ),
          ],
        ),
      );
      if (picked == null) return;
      ngoId = picked;
    }

    try {
      await ref
          .read(adminRepositoryProvider)
          .setRole(
            userId: account.id,
            role: role,
            ngoId: ngoId,
            actorId: widget.user.id,
          );
      if (mounted) showMessage(context, 'Role updated to ${role.label}.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _toggleStatus(AppUser account) async {
    final suspend = account.status == AccountStatus.active;
    if (suspend) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Suspend this account?'),
          content: Text(
            '${account.name} will be signed out immediately and cannot sign '
            'in until an administrator reactivates the account.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Suspend account'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    try {
      await ref
          .read(adminRepositoryProvider)
          .setStatus(
            userId: account.id,
            status: suspend ? AccountStatus.suspended : AccountStatus.active,
            actorId: widget.user.id,
          );
      if (mounted) {
        showMessage(
          context,
          suspend
              ? '${account.name} suspended.'
              : '${account.name} reactivated.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _resetPassword(AppUser account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset this password?'),
        content: Text(
          'A password reset email will be sent to ${account.email} so they can '
          'choose a new password on any device.\n\n'
          'On this device, a temporary password will also replace '
          '${account.name}\'s local sign-in and sign them out here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final outcome = await ref
          .read(authRepositoryProvider)
          .adminResetPasswordDetailed(
            userId: account.id,
            actorId: widget.user.id,
          );
      if (!mounted) return;
      final emailSent = outcome.resetEmailSent;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            emailSent
                ? 'Password reset started'
                : 'Temporary password for ${account.name}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                emailSent
                    ? 'A reset email was sent to ${outcome.email}. They can '
                          'choose a new password from the link on any device.'
                    : 'The reset email could not be sent right now (offline '
                          'or the account is not linked to Firebase).',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              Text(
                emailSent
                    ? 'Temporary password for this device only:'
                    : 'Temporary password for this device only. Share it '
                          'securely.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.palette.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  outcome.temporaryPassword,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: outcome.temporaryPassword),
                );
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                if (mounted) {
                  showMessage(context, 'Temporary password copied.');
                }
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final users =
        ref.watch(allUsersProvider).asData?.value ?? const <AppUser>[];
    final counts =
        ref.watch(userDonationCountsProvider).asData?.value ??
        const <String, int>{};
    final ngos = ref.watch(ngosProvider).asData?.value ?? const <Ngo>[];
    final ngosById = {for (final ngo in ngos) ngo.id: ngo};
    final query = _query.trim().toLowerCase();
    final visible = query.isEmpty
        ? users
        : users
              .where(
                (account) =>
                    account.name.toLowerCase().contains(query) ||
                    account.email.toLowerCase().contains(query) ||
                    account.role.label.toLowerCase().contains(query),
              )
              .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: 'Search users by name, email or role',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '${users.length} accounts · '
          '${users.where((account) => account.status == AccountStatus.suspended).length} suspended',
          style: TextStyle(color: context.palette.textLight, fontSize: 12),
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.people_outline,
              title: 'No matching users',
              message: 'Try a different name, email or role.',
            ),
          )
        else
          ...visible.map(
            (account) => _UserCard(
              account: account,
              donationCount: counts[account.id] ?? 0,
              ngo: ngosById[account.ngoId],
              isSelf: account.id == widget.user.id,
              onChangeRole: () => _changeRole(account, ngos),
              onToggleStatus: () => _toggleStatus(account),
              onResetPassword: () => _resetPassword(account),
            ),
          ),
      ],
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.account,
    required this.donationCount,
    required this.isSelf,
    this.ngo,
    required this.onChangeRole,
    required this.onToggleStatus,
    required this.onResetPassword,
  });

  final AppUser account;
  final int donationCount;
  final Ngo? ngo;
  final bool isSelf;
  final VoidCallback onChangeRole;
  final VoidCallback onToggleStatus;
  final VoidCallback onResetPassword;

  @override
  Widget build(BuildContext context) {
    final suspended = account.status == AccountStatus.suspended;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: suspended
                    ? context.palette.surfaceAlt
                    : context.palette.primarySoft,
                child: Icon(
                  iconForRole(account.role),
                  color: suspended
                      ? context.palette.textLight
                      : context.palette.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: 6),
                          Text(
                            '(you)',
                            style: TextStyle(
                              fontSize: 10,
                              color: context.palette.textLight,
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      account.email,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: context.palette.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${account.role.label}'
                      '${ngo == null ? '' : ' · ${ngo!.name}'}'
                      '${account.role == UserRole.donor ? ' · $donationCount donations' : ''}',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.palette.textLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Joined ${formatDate(account.createdAt)}',
                      style: TextStyle(
                        fontSize: 9,
                        color: context.palette.textLight,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: account.status.label,
                color: suspended
                    ? context.palette.danger
                    : context.palette.primary,
                background: suspended
                    ? context.palette.dangerSoft
                    : context.palette.primarySoft,
              ),
              PopupMenuButton<String>(
                tooltip: 'User actions',
                enabled: !isSelf,
                onSelected: (value) => switch (value) {
                  'role' => onChangeRole(),
                  'status' => onToggleStatus(),
                  'password' => onResetPassword(),
                  _ => null,
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'role',
                    child: Text('Change role'),
                  ),
                  PopupMenuItem(
                    value: 'status',
                    child: Text(
                      suspended ? 'Reactivate account' : 'Suspend account',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'password',
                    child: Text('Reset password'),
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
