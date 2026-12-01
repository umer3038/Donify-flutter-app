import 'package:firebase_core/firebase_core.dart';

import '../../firebase_options.dart';
import 'firestore_remote_api.dart';
import 'remote_api.dart';

/// Result of attempting to start Firebase.
class FirebaseConnection {
  const FirebaseConnection({required this.configured, required this.remote});

  final bool configured;
  final RemoteApi remote;

  bool get isOffline => !configured;
}

/// Initialises Firebase exactly once and falls back to the offline no-op
/// backend when `firebase_options.dart` has not been generated yet.
class FirebaseBootstrap {
  static bool _initialised = false;
  static FirebaseConnection? _connection;

  static Future<FirebaseConnection> initialize() async {
    if (_connection != null) return _connection!;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _initialised = true;
    } catch (_) {
      _initialised = false;
    }
    _connection = FirebaseConnection(
      configured: _initialised,
      remote: _initialised ? FirestoreRemoteApi() : const NoopRemoteApi(),
    );
    return _connection!;
  }

  static bool get isInitialised => _initialised;
}
