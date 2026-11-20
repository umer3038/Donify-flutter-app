import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/hash_runner.dart';
import '../../core/hashing.dart';
import '../../domain/models/user.dart';
import '../db/app_database.dart';

class AuthRepository {
  AuthRepository(this._db);

  final AppDatabase _db;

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
      throw const AppException('Invalid email or password.');
    }

    final row = rows.first;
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

    final iterations =
        (row['password_iterations'] as num?)?.toInt() ?? 12000;
    final valid = await verifyPasswordInBackground(
      password: password,
      salt: row['password_salt']! as String,
      expectedHash: row['password_hash']! as String,
      iterations: iterations,
    );
    if (!valid) {
      final attempts =
          ((row['failed_attempts'] as num?)?.toInt() ?? 0) + 1;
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
    }
    await _db.db.update(
      'users',
      upgrades,
      where: 'id = ?',
      whereArgs: [user.id],
    );

    await _createSession(user.id);
    await _db.recordAudit(
      actorId: user.id,
      action: 'auth.login',
      entityType: 'user',
      entityId: user.id,
    );
    _db.notifyChanged();
    return user;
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

    final userId = _db.newId();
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
            'verification_status': VerificationStatus.pending.name,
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
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await _db.enqueueSync(
        entityType: 'user',
        entityId: userId,
        operation: 'upsert',
        payload: {'id': userId, 'name': name.trim(), 'role': role.name},
        executor: txn,
      );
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
          'users',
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
    final iterations =
        (row['password_iterations'] as num?)?.toInt() ?? 12000;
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
    final iterations =
        (row['password_iterations'] as num?)?.toInt() ?? 12000;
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
    _db.notifyChanged();
  }

  /// Administrator-initiated reset. Returns the temporary password that the
  /// administrator should hand to the user out of band.
  Future<String> adminResetPassword({
    required String userId,
    required String actorId,
  }) async {
    final rows = await _db.db.query(
      'users',
      columns: ['id', 'name'],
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
    await _db.db.delete(
      'sessions',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    await _db.addNotification(
      userId: userId,
      title: 'Password reset by an administrator',
      body:
          'Sign in with the temporary password you were given, then change it '
          'from the account menu.',
      kind: NotificationKind.account,
    );
    await _db.recordAudit(
      actorId: actorId,
      action: 'auth.admin_password_reset',
      entityType: 'user',
      entityId: userId,
      details: 'Administrator issued a temporary password.',
    );
    _db.notifyChanged();
    return temporary;
  }

  Future<void> logout() async {
    final token = await _sessionToken();
    if (token != null) {
      await _db.db.delete('sessions', where: 'token = ?', whereArgs: [token]);
    }
    await _clearSession();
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
