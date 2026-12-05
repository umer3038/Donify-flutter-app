import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class FirebaseSignInResult {
  const FirebaseSignInResult({this.uid, this.errorCode, this.message});

  final String? uid;
  final String? errorCode;
  final String? message;

  bool get success => uid != null;

  factory FirebaseSignInResult.failure(Object error) {
    if (error is FirebaseAuthException) {
      return FirebaseSignInResult(
        errorCode: error.code,
        message: error.message,
      );
    }
    return FirebaseSignInResult(message: error.toString());
  }
}

/// Thin wrapper around Firebase Auth.
///
/// Sign-in never replaces the local PBKDF2 check: Donify keeps working
/// offline, and an online Firebase sign-in refreshes the local mirror. The
/// service is a no-op when Firebase has not been configured.
class FirebaseAuthService {
  FirebaseAuthService({FirebaseAuth? auth})
    : _auth = auth ?? (Firebase.apps.isEmpty ? null : FirebaseAuth.instance);

  final FirebaseAuth? _auth;

  bool get isAvailable => _auth != null;

  String? get currentUid => _auth?.currentUser?.uid;

  String? get currentEmail => _auth?.currentUser?.email;

  String? get currentDisplayName => _auth?.currentUser?.displayName;

  /// Whether the current platform can offer the one-tap Google flow.
  ///
  /// Web uses Firebase's popup provider, which needs no extra native SDK. The
  /// mobile flow will be added with the platform-specific Google SDK.
  bool get supportsGoogleSignIn => kIsWeb && isAvailable;

  Future<FirebaseSignInResult> signInWithGoogle() async {
    final auth = _auth;
    if (auth == null) return const FirebaseSignInResult();
    if (!kIsWeb) {
      return const FirebaseSignInResult(
        errorCode: 'unsupported-platform',
        message: 'Google sign-in is currently available on the web app.',
      );
    }
    try {
      final provider = GoogleAuthProvider();
      provider.setCustomParameters({'prompt': 'select_account'});
      final credential = await auth.signInWithPopup(provider);
      return FirebaseSignInResult(uid: credential.user?.uid);
    } catch (error) {
      return FirebaseSignInResult.failure(error);
    }
  }

  Future<FirebaseSignInResult> signIn({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return const FirebaseSignInResult();
    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      return FirebaseSignInResult(uid: credential.user?.uid);
    } catch (error) {
      return FirebaseSignInResult.failure(error);
    }
  }

  Future<FirebaseSignInResult> createAccount({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) return const FirebaseSignInResult();
    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      return FirebaseSignInResult(uid: credential.user?.uid);
    } catch (error) {
      return FirebaseSignInResult.failure(error);
    }
  }

  /// Links a local account the first time it signs in online.
  Future<FirebaseSignInResult> linkAccount({
    required String email,
    required String password,
  }) async {
    final result = await signIn(email: email, password: password);
    if (result.success) return result;
    if (result.errorCode == 'user-not-found' ||
        result.errorCode == 'invalid-credential' ||
        result.errorCode == 'invalid-login-credentials') {
      return createAccount(email: email, password: password);
    }
    return result;
  }

  Future<void> signOut() async {
    await _auth?.signOut();
  }

  /// Removes the account created moments ago when provisioning is rejected
  /// before the administrator is written locally, so no orphan credential is
  /// left behind in Firebase Auth.
  Future<void> deleteCurrentAccount() async {
    final user = _auth?.currentUser;
    if (user == null) return;
    try {
      await user.delete();
    } catch (_) {
      // A stale credential can be removed by an administrator later; failing
      // to delete must not mask the provisioning error.
    }
  }

  Future<bool> updatePassword(String newPassword) async {
    final user = _auth?.currentUser;
    if (user == null) return false;
    try {
      await user.updatePassword(newPassword);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sends (or resends) the Firebase verification email for the signed-in
  /// account. The first administrator must verify the address before the
  /// server will accept the bootstrap claim.
  Future<bool> sendEmailVerification() async {
    final user = _auth?.currentUser;
    if (user == null) return false;
    try {
      await user.sendEmailVerification();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Reloads the current credential and reports whether its email is verified.
  Future<bool> isEmailVerified() async {
    final auth = _auth;
    final user = auth?.currentUser;
    if (user == null) return false;
    try {
      await user.reload();
      return auth!.currentUser?.emailVerified ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sendPasswordResetEmail(String email) async {
    final auth = _auth;
    if (auth == null) return false;
    try {
      await auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
      return true;
    } catch (_) {
      return false;
    }
  }
}
