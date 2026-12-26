import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/hash_runner.dart';
import '../../core/hashing.dart';
import '../../domain/models/user.dart';
import '../db/app_database.dart';
import '../sync/firebase_auth_service.dart';
import '../sync/remote_api.dart';

class AdminPasswordResetOutcome {
  const AdminPasswordResetOutcome({
    required this.temporaryPassword,
    required this.email,
    required this.resetEmailSent,
  });

  /// Temporary password that works with this device's local sign-in mirror.
  final String temporaryPassword;

  /// Address the shared Firebase reset email was sent to, if any.
  final String email;

  /// Whether Firebase accepted the password reset email. When true the user
  /// can choose a new password on any device from that link.
  final bool resetEmailSent;
}

class AuthRepository {
  // ignore: prefer_initializing_formals
  AuthRepository(this._db, {FirebaseAuthService? firebase, RemoteApi? remote})
    : _firebase = firebase, // ignore: prefer_initializing_formals
      _remote = remote; // ignore: prefer_initializing_formals

  final AppDatabase _db;
  final FirebaseAuthService? _firebase;
  final RemoteApi? _remote;

  static const Duration sessionLifetime = Duration(days: 30);
  static const int maxLoginAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 5);
  static const String _sessionKey = 'session_token';

  Stream<AppUser?> watchCurrentUser() => _db.watch(currentUser);

  Future<AppUser?> currentUser() async {
    final token = await _sessionToken();
    if (token == null) return null;

    final rows = await _db.db.rawQuery(
      '''
      SELECT u.* FROM users u
      JOIN sessions s ON s.user_id = u.id
      WHERE s.token = ? AND s.expires_at > ?
      LIMIT 1
      ''',
      [token, serializeDate(DateTime.now())],
    );
    if (rows.isEmpty) {
      await _clearSession();
      return null;
    }

    final user = AppUser.fromMap(rows.first);
    if (!user.status.canSignIn) {
      await _clearSession();
      return null;
    }
    return user;
  }

  Future<AppUser> login({
    required String email,
    required String password,
  }) async {
    final now = DateTime.now();
    final normalized = email.trim().toLowerCase();
    final rows = await _db.db.query(
      'users',
      where: 'email = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (rows.isEmpty) {
      final adopted = await _adoptRemoteAccount(
        email: normalized,
        password: password,
      );
      if (adopted == null) {
        throw const AppException('Invalid email or password.');
      }
      await _createSession(adopted.id);
      await _db.recordAudit(
        actorId: adopted.id,
        action: 'auth.login',
        entityType: 'user',
        entityId: adopted.id,
        details: 'Signed in from the synced Firebase profile.',
      );
      _db.notifyChanged();
      return adopted;
    }

    var row = rows.first;
    final lockedUntil = parseDate(row['locked_until']);
    if (lockedUntil != null && lockedUntil.isAfter(now)) {
      final minutes = lockedUntil.difference(now).inMinutes + 1;
      throw AppException(
        'Too many failed attempts. Try again in $minutes '
        'minute${minutes == 1 ? '' : 's'}.',
      );
    }
    if (lockedUntil != null) {
      // The lockout has elapsed; start a fresh window.
      await _db.db.update(
        'users',
        {'failed_attempts': 0, 'locked_until': null},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }

    final iterations = (row['password_iterations'] as num?)?.toInt() ?? 12000;
    var valid = await verifyPasswordInBackground(
      password: password,
      salt: row['password_salt']! as String,
      expectedHash: row['password_hash']! as String,
      iterations: iterations,
    );

    // A password changed on another device is not known to this offline hash.
    // Firebase Auth is the shared credential source, so try it before counting
    // a failure.
    String? firebaseUid = row['firebase_uid'] as String?;
    if (!valid && _firebase?.isAvailable == true) {
      final result = await _firebase!.signIn(
        email: normalized,
        password: password,
      );
      if (result.success) {
        valid = true;
        firebaseUid = result.uid;
        final salt = generateSalt();
        final hash = await hashPasswordInBackground(
          password,
          salt,
          currentPasswordIterations,
        );
        await _db.db.update(
          'users',
          {
            'password_hash': hash,
            'password_salt': salt,
            'password_iterations': currentPasswordIterations,
            'firebase_uid': firebaseUid,
            'failed_attempts': 0,
            'locked_until': null,
            'updated_at': serializeDate(now),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        row = {
          ...row,
          'password_hash': hash,
          'password_salt': salt,
          'password_iterations': currentPasswordIterations,
          'firebase_uid': firebaseUid,
          'failed_attempts': 0,
          'locked_until': null,
        };
      }
    }

    if (!valid) {
      final attempts = ((row['failed_attempts'] as num?)?.toInt() ?? 0) + 1;
      final lock = attempts >= maxLoginAttempts
          ? now.add(lockoutDuration)
          : null;
      await _db.db.update(
        'users',
        {
          'failed_attempts': attempts,
          'locked_until': serializeDate(lock),
          'updated_at': serializeDate(now),
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      throw AppException(
        lock == null
            ? 'Invalid email or password.'
            : 'Too many failed attempts. This account is locked for '
                  '${lockoutDuration.inMinutes} minutes.',
      );
    }

    final user = AppUser.fromMap(row);
    if (!user.status.canSignIn) {
      throw const AppException(
        'This account is suspended. Contact the Donify administrator.',
      );
    }

    // Transparently upgrade hashes created with an older (cheaper) work
    // factor. This is the only moment we have the plaintext password.
    final upgrades = <String, Object?>{
      'failed_attempts': 0,
      'locked_until': null,
    };
    if (iterations < currentPasswordIterations) {
      final salt = generateSalt();
      upgrades['password_hash'] = await hashPasswordInBackground(
        password,
        salt,
        currentPasswordIterations,
      );
      upgrades['password_salt'] = salt;
      upgrades['password_iterations'] = currentPasswordIterations;
      upgrades['updated_at'] = serializeDate(now);
    }

    // Link legacy local accounts to Firebase the first time they sign in
    // online. Failures are ignored so offline sign-in keeps working. The uid
    // is only written once the address is verified, because the server uses
    // that verified email to authorise taking over a pre-Firebase profile.
    var pendingVerification = false;
    if (_firebase?.isAvailable == true) {
      if (firebaseUid == null) {
        final linked = await _firebase!.linkAccount(
          email: normalized,
          password: password,
        );
        if (linked.success) {
          final verified = await _firebase.isEmailVerified();
          if (verified) {
            upgrades['firebase_uid'] = linked.uid;
            // The remote profile must accept this write: without a newer
            // timestamp the shared row would reject it as stale and other
            // devices would never learn the Firebase link.
            upgrades['updated_at'] = serializeDate(now);
          } else {
            pendingVerification = true;
            await _firebase.sendEmailVerification();
          }
        }
      } else {
        await _firebase!.signIn(email: normalized, password: password);
      }
    }
    await _db.db.update(
      'users',
      upgrades,
      where: 'id = ?',
      whereArgs: [user.id],
    );
    // An unverified legacy profile is not pushed yet: the server only accepts
    // the uid link after the address is verified, so queuing it now would just
    // create a permanent permission-denied entry.
    if (!pendingVerification) await _enqueueUserSync(user.id);

    await _createSession(user.id);
    await _db.recordAudit(
      actorId: user.id,
      action: 'auth.login',
      entityType: 'user',
      entityId: user.id,
    );
    _db.notifyChanged();

    final refreshed = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [user.id],
      limit: 1,
    );
    return refreshed.isEmpty ? user : AppUser.fromMap(refreshed.first);
  }

  /// Signs in with a Google account on the web build.
  ///
  /// Google is the shared credential. An existing synced profile keeps its role
  /// and status; a brand-new Google user becomes an active donor. Local password
  /// login stays available for accounts that have one.
  Future<AppUser> loginWithGoogle() async {
    final firebase = _firebase;
    if (firebase == null || !firebase.isAvailable) {
      throw const AppException('Google sign-in is unavailable offline.');
    }
    if (!firebase.supportsGoogleSignIn) {
      throw const AppException(
        'Google sign-in is currently available on the web app.',
      );
    }

    final result = await firebase.signInWithGoogle();
    if (!result.success) {
      if (result.errorCode == 'popup-closed-by-user' ||
          result.errorCode == 'cancelled') {
        throw const AppException('Google sign-in was cancelled.');
      }
      throw AppException(
        result.message?.isNotEmpty == true
            ? 'Google sign-in failed: ${result.message}'
            : 'Google sign-in failed. Please try again.',
      );
    }

    final uid = result.uid!;
    final email = (firebase.currentEmail ?? '').trim().toLowerCase();
    final displayName = (firebase.currentDisplayName ?? '').trim();
    if (email.isEmpty) {
      await firebase.signOut();
      throw const AppException(
        'Google did not share an email address for this account.',
      );
    }

    // Prefer the shared profile, then fall back to the local mirror.
    Map<String, Object?>? remote;
    final api = _remote;
    if (api != null && api.isConfigured) {
      try {
        remote = await api
            .fetch(entityType: 'user', entityId: uid)
            .timeout(const Duration(seconds: 8));
        remote ??= await api
            .fetchWhere(entityType: 'user', field: 'firebase_uid', value: uid)
            .timeout(const Duration(seconds: 8));
        remote ??= await api
            .fetchWhere(entityType: 'user', field: 'email', value: email)
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        // Offline or rules blocked the lookup; the local mirror still decides.
      }
    }

    final remoteUid = remote?['firebase_uid'] as String?;
    if (remoteUid != null && remoteUid.isNotEmpty && remoteUid != uid) {
      await firebase.signOut();
      throw const AppException(
        'This email is already linked to another sign-in method. '
        'Sign in with your password instead.',
      );
    }

    final localRows = await _db.db.query(
      'users',
      where: 'firebase_uid = ? OR email = ?',
      whereArgs: [uid, email],
      limit: 1,
    );
    final local = localRows.isEmpty ? null : localRows.first;
    final localUid = local?['firebase_uid'] as String?;
    if (localUid != null && localUid.isNotEmpty && localUid != uid) {
      await firebase.signOut();
      throw const AppException(
        'This email is already linked to another sign-in method. '
        'Sign in with your password instead.',
      );
    }

    final role = UserRole.parse(
      (remote?['role'] as String?) ?? (local?['role'] as String?),
    );
    final status = AccountStatus.parse(
      (remote?['status'] as String?) ?? (local?['status'] as String?),
    );
    if (!status.canSignIn) {
      await firebase.signOut();
      throw const AppException(
        'This account is suspended. Contact the Donify administrator.',
      );
    }

    final now = DateTime.now();
    final nowIso = serializeDate(now);
    final userId =
        (remote?['id'] as String?) ?? (local?['id'] as String?) ?? uid;
    final remoteName = (remote?['name'] as String?)?.trim();
    final name = remoteName != null && remoteName.isNotEmpty
        ? remoteName
        : (displayName.isNotEmpty ? displayName : email.split('@').first);

    if (local == null) {
      // Google-only accounts never use the password field. Store an unusable
      // random credential so the NOT NULL columns stay valid and password
      // login cannot succeed by guessing.
      final salt = generateSalt();
      final hash = await hashPasswordInBackground(
        'google-$uid-${_db.newId()}',
        salt,
        currentPasswordIterations,
      );
      await _db.db.insert('users', {
        'id': userId,
        'name': name,
        'email': email,
        'password_hash': hash,
        'password_salt': salt,
        'password_iterations': currentPasswordIterations,
        'failed_attempts': 0,
        'locked_until': null,
        'recovery_question': null,
        'recovery_answer_hash': null,
        'recovery_answer_salt': null,
        'role': role.name,
        'firebase_uid': uid,
        'ngo_id': remote?['ngo_id'],
        'phone': remote?['phone'],
        'address': remote?['address'],
        'lat': remote?['lat'],
        'lng': remote?['lng'],
        'status': status.name,
        'created_at': remote?['created_at'] ?? nowIso,
        'updated_at': nowIso,
      });
    } else {
      await _db.db.update(
        'users',
        {
          'name': name,
          'email': email,
          'firebase_uid': uid,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [userId],
      );
    }

    await _enqueueUserSync(userId);
    await _createSession(userId);
    await _db.recordAudit(
      actorId: userId,
      action: 'auth.login.google',
      entityType: 'user',
      entityId: userId,
    );
    _db.notifyChanged();

    final created = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (created.isEmpty) {
      throw const AppException('Could not finish Google sign-in.');
    }
    return AppUser.fromMap(created.first);
  }

  /// Creates a local mirror the first time an account signs in on a device
  /// that has not seen its Firestore profile yet.
  Future<AppUser?> _adoptRemoteAccount({
    required String email,
    required String password,
  }) async {
    final firebase = _firebase;
    final remote = _remote;
    if (firebase == null ||
        !firebase.isAvailable ||
        remote == null ||
        !remote.isConfigured) {
      return null;
    }
    final result = await firebase.signIn(email: email, password: password);
    if (!result.success) return null;
    final uid = result.uid!;
    Map<String, Object?>? data = await remote.fetch(
      entityType: 'user',
      entityId: uid,
    );
    data ??= await remote.fetchWhere(
      entityType: 'user',
      field: 'firebase_uid',
      value: uid,
    );
    if (data == null || (data['email'] as String?)?.toLowerCase() != email) {
      throw const AppException(
        'Your profile is still syncing from another device. '
        'Try again in a moment.',
      );
    }
    final status = AccountStatus.parse(data['status'] as String?);
    if (!status.canSignIn) {
      throw const AppException(
        'This account is suspended. Contact the Donify administrator.',
      );
    }

    final now = DateTime.now();
    final nowIso = serializeDate(now);
    final salt = generateSalt();
    final hash = await hashPasswordInBackground(
      password,
      salt,
      currentPasswordIterations,
    );
    final userId = (data['id'] as String?) ?? uid;
    final profile = <String, Object?>{
      'id': userId,
      'name': (data['name'] as String?)?.trim().isNotEmpty == true
          ? data['name']
          : email.split('@').first,
      'email': email,
      'password_hash': hash,
      'password_salt': salt,
      'password_iterations': currentPasswordIterations,
      'failed_attempts': 0,
      'locked_until': null,
      'recovery_question': null,
      'recovery_answer_hash': null,
      'recovery_answer_salt': null,
      'role': UserRole.parse(data['role'] as String?).name,
      'firebase_uid': uid,
      'ngo_id': data['ngo_id'],
      'phone': data['phone'],
      'address': data['address'],
      'lat': data['lat'],
      'lng': data['lng'],
      'status': status.name,
      'created_at': data['created_at'] ?? nowIso,
      'updated_at': data['updated_at'] ?? nowIso,
    };
    final existing = await _db.db.query(
      'users',
      where: 'id = ? OR email = ?',
      whereArgs: [userId, email],
      limit: 1,
    );
    if (existing.isEmpty) {
      await _db.db.insert('users', profile);
    } else {
      await _db.db.update(
        'users',
        profile,
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    }
    await _enqueueUserSync(userId);
    final created = await _db.db.query(
      'users',
      where: 'id = ? OR email = ?',
      whereArgs: [userId, email],
      limit: 1,
    );
    return created.isEmpty ? null : AppUser.fromMap(created.first);
  }

  // ----------------------------------------------------------- Provisioning
  /// Whether any administrator exists in this workspace's local mirror.
  Future<bool> hasAdministrator() async {
    final rows = await _db.db.query(
      'users',
      columns: ['id'],
      where: 'role = ?',
      whereArgs: [UserRole.admin.name],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Stream<bool> watchHasAdministrator() => _db.watch(hasAdministrator);

  /// Whether an administrator exists locally or, when the shared backend is
  /// reachable, on the server.
  ///
  /// A fresh device starts with an empty local mirror, so checking only
  /// [hasAdministrator] would offer first-run setup again even though the
  /// workspace is already claimed. This consults the server bootstrap marker
  /// to close that gap.
  Future<bool> administratorExistsEverywhere() async {
    if (await hasAdministrator()) return true;
    final remote = _remote;
    if (remote == null || !remote.isConfigured) return false;
    try {
      return await remote.administratorExists().timeout(
        const Duration(seconds: 8),
      );
    } catch (_) {
      // Permissive on failure: the server still refuses a second admin, and a
      // transient error must not block a genuine first-run on a new workspace.
      return false;
    }
  }

  /// Creates the first platform administrator.
  ///
  /// Donify ships without a seeded administrator, so no credentials live in
  /// source. This is a one-time first-run step: it refuses to run when an
  /// administrator already exists, and when the backend is reachable it also
  /// checks Firestore so another device cannot silently create a second admin.
  Future<AppUser> claimAdministrator({
    required String name,
    required String email,
    required String password,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (name.trim().isEmpty) {
      throw const AppException('Please enter your name.');
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normalized)) {
      throw const AppException('Enter a valid email address.');
    }
    if (password.length < 8) {
      throw const AppException(
        'Use an administrator password with at least 8 characters.',
      );
    }
    if (await hasAdministrator()) {
      throw const AppException(
        'An administrator already exists for this workspace. Sign in instead.',
      );
    }
    final duplicate = await _db.db.query(
      'users',
      columns: ['id'],
      where: 'email = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (duplicate.isNotEmpty) {
      throw const AppException(
        'This email already belongs to another account. Use a different one.',
      );
    }

    // Create the shared Firebase credential first so the local id can match
    // the Firebase uid whenever the device is online. A previous attempt may
    // already have created the credential and stopped for email verification,
    // so an existing account is resumed by signing in with the same password.
    String? firebaseUid;
    // Only an account created by this attempt may be rolled back. Resuming an
    // existing credential (for example the owner retrying setup) must never
    // delete the account that already owns the workspace.
    var createdFreshAccount = false;
    final firebase = _firebase;
    if (firebase?.isAvailable == true) {
      var created = await firebase!.createAccount(
        email: normalized,
        password: password,
      );
      createdFreshAccount = created.success;
      if (!created.success && created.errorCode == 'email-already-in-use') {
        created = await firebase.signIn(email: normalized, password: password);
        if (!created.success) {
          await firebase.signOut();
          throw const AppException(
            'An account with this email already exists. Sign in with it instead.',
          );
        }
      }
      if (created.success) {
        // The workspace owner must prove control of the email before the
        // server accepts the administrator claim. Verification is checked on
        // every retry, so the setup can be resumed after clicking the link.
        final verified = await firebase.isEmailVerified();
        if (!verified) {
          await firebase.sendEmailVerification();
          await firebase.signOut();
          throw AppException(
            'Check $normalized for a verification link, then tap '
            '"Create administrator" again.',
          );
        }
        firebaseUid = created.uid;
      }
    }

    // A second device must not be able to appoint itself administrator. The
    // lookup is retried because a brand-new Firebase session can be rejected
    // until its token propagates; if the backend is reachable but still answers
    // with permission errors, provisioning stops instead of risking a duplicate
    // administrator.
    final remote = _remote;
    if (firebaseUid != null && remote != null && remote.isConfigured) {
      Map<String, Object?>? existing;
      Object? lastError;
      for (var attempt = 0; attempt < 4; attempt++) {
        try {
          existing = await remote
              .fetchWhere(
                entityType: 'user',
                field: 'role',
                value: UserRole.admin.name,
              )
              .timeout(const Duration(seconds: 8));
          lastError = null;
          break;
        } on AppException {
          rethrow;
        } catch (error) {
          lastError = error;
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
      if (existing != null) {
        final existingUid =
            existing['firebase_uid'] as String? ?? existing['id'] as String?;
        final isSelf = existingUid != null && existingUid == firebaseUid;
        if (createdFreshAccount) {
          await firebase?.deleteCurrentAccount();
        }
        await firebase?.signOut();
        throw AppException(
          isSelf
              ? 'This email is already the workspace administrator. '
                    'Sign in instead.'
              : 'This workspace already has an administrator. Ask them to '
                    'grant you access instead of creating a new one.',
        );
      }
      if (lastError != null) {
        // The account exists but the backend could not confirm whether an
        // administrator is already there. Keep the credential usable for a
        // retry instead of silently creating a second administrator.
        if (createdFreshAccount) {
          await firebase?.deleteCurrentAccount();
        }
        await firebase?.signOut();
        throw const AppException(
          'Could not confirm the administrator list with the server. Check '
          'your connection and try again.',
        );
      }
    }

    // Claim the server-side bootstrap document before writing the local admin.
    // Firestore rules use it to decide who may grant roles and verify NGOs, so
    // a device that cannot claim it must not create a second administrator.
    if (firebaseUid != null && remote != null && remote.isConfigured) {
      var claimed = false;
      try {
        claimed = await remote.claimAdministratorBootstrap().timeout(
          const Duration(seconds: 10),
        );
      } catch (_) {
        claimed = false;
      }
      if (!claimed) {
        if (createdFreshAccount) {
          await firebase?.deleteCurrentAccount();
        }
        await firebase?.signOut();
        throw const AppException(
          'Could not claim administrator access on the server. Another device '
          'may have set up the workspace already, or the connection dropped. '
          'Sign in instead, or try again on a stable connection.',
        );
      }
    }

    final now = DateTime.now();
    final nowIso = serializeDate(now);
    final salt = generateSalt();
    final hash = await hashPasswordInBackground(
      password,
      salt,
      currentPasswordIterations,
    );
    final userId = firebaseUid ?? _db.newId();

    await _db.db.transaction((txn) async {
      await txn.insert('users', {
        'id': userId,
        'name': name.trim(),
        'email': normalized,
        'password_hash': hash,
        'password_salt': salt,
        'password_iterations': currentPasswordIterations,
        'failed_attempts': 0,
        'locked_until': null,
        'recovery_question': null,
        'recovery_answer_hash': null,
        'recovery_answer_salt': null,
        'role': UserRole.admin.name,
        'ngo_id': null,
        'phone': null,
        'address': null,
        'lat': null,
        'lng': null,
        'status': AccountStatus.active.name,
        'firebase_uid': firebaseUid,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await _enqueueUserSync(userId, executor: txn);
      await _db.recordAudit(
        actorId: userId,
        action: 'admin.provisioned',
        entityType: 'user',
        entityId: userId,
        details: 'First administrator account created on this device.',
        executor: txn,
      );
      final pending = await txn.query(
        'ngos',
        columns: ['id', 'name'],
        where: 'verification_status = ?',
        whereArgs: [VerificationStatus.pending.name],
      );
      for (final ngo in pending) {
        await _db.addNotification(
          userId: userId,
          title: 'NGO application awaiting review',
          body: '${ngo['name']} is waiting for verification.',
          kind: NotificationKind.account,
          entityType: 'ngo',
          entityId: ngo['id']! as String,
          executor: txn,
        );
      }
    });

    await _createSession(userId);
    _db.notifyChanged();

    final created = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return AppUser.fromMap(created.first);
  }

  /// Updates the editable parts of a profile.
  ///
  /// Donations and requests store their own copy of the pickup address and
  /// coordinates, so editing a profile never rewrites history.
  Future<AppUser> updateProfile({
    required String userId,
    required String name,
    String? phone,
    String? address,
    String? photoUrl,
    double? lat,
    double? lng,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const AppException('Please enter your name.');
    }
    final rows = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Profile not found.');
    }
    final now = DateTime.now();
    await _db.db.update(
      'users',
      {
        'name': trimmedName,
        'phone': phone?.trim(),
        'address': address?.trim(),
        'photo_url': photoUrl,
        'lat': lat,
        'lng': lng,
        'updated_at': serializeDate(now),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    await _enqueueUserSync(userId);
    await _db.recordAudit(
      actorId: userId,
      action: 'profile.updated',
      entityType: 'user',
      entityId: userId,
      details: 'Profile details were updated.',
    );
    _db.notifyChanged();
    final updated = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return AppUser.fromMap(updated.first);
  }

  Future<void> _enqueueUserSync(
    String userId, {
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? _db.db;
    final rows = await target.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final user = AppUser.fromMap(rows.first);
    await _db.enqueueSync(
      entityType: 'user',
      entityId: userId,
      operation: 'upsert',
      payload: user.toSyncMap(),
      executor: target,
    );
  }

  Future<AppUser> register({
    required String name,
    required String email,
    required String password,
    required bool isNgo,
    String? ngoName,
    ItemCategory causeCategory = ItemCategory.essentials,
    String? address,
    double? lat,
    double? lng,
    String? recoveryQuestion,
    String? recoveryAnswer,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (name.trim().isEmpty) {
      throw const AppException('Please enter your name.');
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normalized)) {
      throw const AppException('Enter a valid email address.');
    }
    if (password.length < 6) {
      throw const AppException('Use a password with at least 6 characters.');
    }
    final hasQuestion = recoveryQuestion?.trim().isNotEmpty ?? false;
    final hasAnswer = recoveryAnswer?.trim().isNotEmpty ?? false;
    if (hasQuestion != hasAnswer) {
      throw const AppException(
        'Add both a recovery question and its answer, or leave both blank.',
      );
    }

    final duplicate = await _db.db.query(
      'users',
      columns: ['id'],
      where: 'email = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (duplicate.isNotEmpty) {
      throw const AppException('An account with this email already exists.');
    }

    // Create the shared credential first so the local id can double as the
    // Firestore document id. When Firebase is unavailable (offline install) we
    // fall back to a local-only account that is linked on the next online
    // sign-in.
    String? firebaseUid;
    if (_firebase?.isAvailable == true) {
      final created = await _firebase!.createAccount(
        email: normalized,
        password: password,
      );
      if (created.success) {
        firebaseUid = created.uid;
      } else if (created.errorCode == 'email-already-in-use') {
        throw const AppException(
          'An account with this email already exists. Sign in instead.',
        );
      }
    }

    final now = DateTime.now();
    final nowIso = serializeDate(now);
    final salt = generateSalt();
    final iterations = currentPasswordIterations;
    final passwordHash = await hashPasswordInBackground(
      password,
      salt,
      iterations,
    );
    String? answerSalt;
    String? answerHash;
    if (hasQuestion) {
      answerSalt = generateSalt();
      answerHash = await hashPasswordInBackground(
        recoveryAnswer!.trim().toLowerCase(),
        answerSalt,
        iterations,
      );
    }

    final userId = firebaseUid ?? _db.newId();
    String? ngoId;

    await _db.db.transaction((txn) async {
      if (isNgo) {
        ngoId = _db.newId();
        final displayName = (ngoName == null || ngoName.trim().isEmpty)
            ? '${name.trim()} Foundation'
            : ngoName.trim();
        await txn.insert('ngos', {
          'id': ngoId,
          'name': displayName,
          'description': 'New partner application submitted through Donify.',
          'cause_category': causeCategory.name,
          'address': address ?? '',
          'lat': lat,
          'lng': lng,
          'verification_status': VerificationStatus.pending.name,
          'contact_email': normalized,
          'active': 1,
          'created_at': nowIso,
          'updated_at': nowIso,
        });
        await _db.enqueueSync(
          entityType: 'ngo',
          entityId: ngoId!,
          operation: 'upsert',
          payload: {
            'id': ngoId,
            'name': displayName,
            'description': 'New partner application submitted through Donify.',
            'cause_category': causeCategory.name,
            'address': address ?? '',
            'lat': lat,
            'lng': lng,
            'verification_status': VerificationStatus.pending.name,
            'contact_email': normalized,
            'active': 1,
            'created_at': nowIso,
            'updated_at': nowIso,
          },
          executor: txn,
        );
      }

      final role = isNgo ? UserRole.ngoAdmin : UserRole.donor;
      await txn.insert('users', {
        'id': userId,
        'name': name.trim(),
        'email': normalized,
        'password_hash': passwordHash,
        'password_salt': salt,
        'password_iterations': iterations,
        'failed_attempts': 0,
        'locked_until': null,
        'recovery_question': hasQuestion ? recoveryQuestion!.trim() : null,
        'recovery_answer_hash': answerHash,
        'recovery_answer_salt': answerSalt,
        'role': role.name,
        'ngo_id': ngoId,
        'phone': null,
        'address': address,
        'lat': lat,
        'lng': lng,
        'status': AccountStatus.active.name,
        'firebase_uid': firebaseUid,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await _enqueueUserSync(userId, executor: txn);
      await _db.recordAudit(
        actorId: userId,
        action: isNgo ? 'ngo.application_submitted' : 'user.registered',
        entityType: isNgo ? 'ngo' : 'user',
        entityId: ngoId ?? userId,
        details: isNgo
            ? 'NGO application is pending administrator review.'
            : 'New donor account created.',
        executor: txn,
      );
      if (isNgo) {
        final admins = await txn.query(
          'user_directory',
          columns: ['id'],
          where: 'role = ? AND status = ?',
          whereArgs: [UserRole.admin.name, AccountStatus.active.name],
        );
        for (final admin in admins) {
          await _db.addNotification(
            userId: admin['id']! as String,
            title: 'New NGO application',
            body:
                '${ngoName?.trim().isNotEmpty == true ? ngoName!.trim() : name.trim()} '
                'is waiting for verification.',
            kind: NotificationKind.account,
            entityType: 'ngo',
            entityId: ngoId,
            executor: txn,
          );
        }
      }
    });

    await _createSession(userId);
    _db.notifyChanged();

    final created = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return AppUser.fromMap(created.first);
  }

  /// Returns the recovery question for [email], or `null` when the account
  /// does not exist or never configured one.
  Future<String?> recoveryQuestionFor(String email) async {
    final rows = await _db.db.query(
      'users',
      columns: ['recovery_question'],
      where: 'email = ?',
      whereArgs: [email.trim().toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['recovery_question'] as String?;
  }

  /// Resets a password after verifying the account's recovery answer.
  Future<void> resetPassword({
    required String email,
    required String recoveryAnswer,
    required String newPassword,
  }) async {
    if (newPassword.length < 6) {
      throw const AppException('Use a password with at least 6 characters.');
    }
    final rows = await _db.db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email.trim().toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Those recovery details do not match.');
    }
    final row = rows.first;
    final question = row['recovery_question'] as String?;
    final answerHash = row['recovery_answer_hash'] as String?;
    final answerSalt = row['recovery_answer_salt'] as String?;
    if (question == null || answerHash == null || answerSalt == null) {
      throw const AppException(
        'Password recovery is not set up for this account. '
        'Ask an administrator to reset it.',
      );
    }
    final iterations = (row['password_iterations'] as num?)?.toInt() ?? 12000;
    final valid = await verifyPasswordInBackground(
      password: recoveryAnswer.trim().toLowerCase(),
      salt: answerSalt,
      expectedHash: answerHash,
      iterations: iterations,
    );
    if (!valid) {
      throw const AppException('Those recovery details do not match.');
    }

    final salt = generateSalt();
    final hash = await hashPasswordInBackground(
      newPassword,
      salt,
      currentPasswordIterations,
    );
    await _db.db.update(
      'users',
      {
        'password_hash': hash,
        'password_salt': salt,
        'password_iterations': currentPasswordIterations,
        'failed_attempts': 0,
        'locked_until': null,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    await _db.db.delete(
      'sessions',
      where: 'user_id = ?',
      whereArgs: [row['id']],
    );
    await _db.recordAudit(
      actorId: row['id'] as String,
      action: 'auth.password_reset',
      entityType: 'user',
      entityId: row['id'] as String,
      details: 'Password reset through the recovery question.',
    );
    _db.notifyChanged();
  }

  Future<void> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.length < 6) {
      throw const AppException('Use a password with at least 6 characters.');
    }
    if (newPassword == currentPassword) {
      throw const AppException('Choose a password you have not used before.');
    }
    final rows = await _db.db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Account not found.');
    }
    final row = rows.first;
    final iterations = (row['password_iterations'] as num?)?.toInt() ?? 12000;
    final valid = await verifyPasswordInBackground(
      password: currentPassword,
      salt: row['password_salt']! as String,
      expectedHash: row['password_hash']! as String,
      iterations: iterations,
    );
    if (!valid) {
      throw const AppException('Your current password is incorrect.');
    }

    final salt = generateSalt();
    final hash = await hashPasswordInBackground(
      newPassword,
      salt,
      currentPasswordIterations,
    );
    final token = await _sessionToken();
    await _db.db.update(
      'users',
      {
        'password_hash': hash,
        'password_salt': salt,
        'password_iterations': currentPasswordIterations,
        'failed_attempts': 0,
        'locked_until': null,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    // Invalidate every other device/session.
    if (token == null) {
      await _db.db.delete(
        'sessions',
        where: 'user_id = ?',
        whereArgs: [userId],
      );
    } else {
      await _db.db.delete(
        'sessions',
        where: 'user_id = ? AND token != ?',
        whereArgs: [userId, token],
      );
    }
    await _db.recordAudit(
      actorId: userId,
      action: 'auth.password_changed',
      entityType: 'user',
      entityId: userId,
    );
    await _firebase?.updatePassword(newPassword);
    _db.notifyChanged();
  }

  /// Administrator-initiated reset. Returns the temporary password that the
  /// administrator should hand to the user out of band.
  ///
  /// The local credential is only a mirror for this device: it cannot change
  /// the password stored in Firebase Auth on the user's other devices. The
  /// shared password is therefore reset through Firebase's password reset
  /// email, which works on every device. [adminResetPasswordDetailed] also
  /// reports whether that email could be sent so the UI does not promise a
  /// cross-device reset that did not happen.
  Future<String> adminResetPassword({
    required String userId,
    required String actorId,
  }) async {
    final outcome = await adminResetPasswordDetailed(
      userId: userId,
      actorId: actorId,
    );
    return outcome.temporaryPassword;
  }

  Future<AdminPasswordResetOutcome> adminResetPasswordDetailed({
    required String userId,
    required String actorId,
  }) async {
    final rows = await _db.db.query(
      'users',
      columns: ['id', 'name', 'email'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AppException('Account not found.');
    }
    final temporary = _generateTemporaryPassword();
    final salt = generateSalt();
    final hash = await hashPasswordInBackground(
      temporary,
      salt,
      currentPasswordIterations,
    );
    await _db.db.update(
      'users',
      {
        'password_hash': hash,
        'password_salt': salt,
        'password_iterations': currentPasswordIterations,
        'failed_attempts': 0,
        'locked_until': null,
        'updated_at': serializeDate(DateTime.now()),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    await _db.db.delete('sessions', where: 'user_id = ?', whereArgs: [userId]);
    await _db.addNotification(
      userId: userId,
      title: 'Password reset by an administrator',
      body:
          'An administrator issued a temporary password for this device. If a '
          'reset email arrived, use its link to choose a new password on your '
          'other devices.',
      kind: NotificationKind.account,
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'auth.admin_password_reset',
      entityType: 'user',
      entityId: userId,
      details: 'Administrator issued a temporary password.',
    );
    final email = (rows.first['email'] as String?) ?? '';
    var resetEmailSent = false;
    if (email.isNotEmpty) {
      resetEmailSent = await _firebase?.sendPasswordResetEmail(email) ?? false;
    }
    _db.notifyChanged();
    return AdminPasswordResetOutcome(
      temporaryPassword: temporary,
      email: email,
      resetEmailSent: resetEmailSent,
    );
  }

  Future<void> logout() async {
    final token = await _sessionToken();
    if (token != null) {
      await _db.db.delete('sessions', where: 'token = ?', whereArgs: [token]);
    }
    await _clearSession();
    await _firebase?.signOut();
    _db.notifyChanged();
  }

  Future<void> _createSession(String userId) async {
    final now = DateTime.now();
    final token = '${_db.newId()}${_db.newId()}'.replaceAll('-', '');
    await _db.db.delete(
      'sessions',
      where: 'expires_at <= ?',
      whereArgs: [serializeDate(now)],
    );
    await _db.db.insert('sessions', {
      'token': token,
      'user_id': userId,
      'created_at': serializeDate(now),
      'expires_at': serializeDate(now.add(sessionLifetime)),
    });
    await _db.db.insert('app_meta', {
      'key': _sessionKey,
      'value': token,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> _sessionToken() async {
    final rows = await _db.db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_sessionKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> _clearSession() async {
    await _db.db.delete('app_meta', where: 'key = ?', whereArgs: [_sessionKey]);
  }

  String _generateTemporaryPassword() {
    const alphabet = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final buffer = StringBuffer('Dn-');
    for (var i = 0; i < 8; i++) {
      buffer.write(alphabet[random.nextInt(alphabet.length)]);
    }
    return buffer.toString();
  }
}
