import 'dart:async';
import 'dart:convert';

/// Boundary for the Donify backend. The local SQLite database remains the
/// source of truth, so the default implementation simply reports "not
/// configured".
abstract class RemoteApi {
  bool get isConfigured;

  /// Whether the backend is authenticated and ready to accept writes.
  ///
  /// Firestore rules require a signed-in user, so the outbox is not drained
  /// until Firebase Auth has a session. Defaults to [isConfigured].
  bool get isReady => isConfigured;

  /// The Firebase uid of the signed-in account, when available.
  String? get currentUserId => null;

  /// Emits `true` when the backend becomes ready (for example after sign-in)
  /// and `false` when the session is lost.
  Stream<bool> get readyChanges => const Stream<bool>.empty();

  Future<void> push(SyncOperation operation);

  /// Downloads rows for [entityType].
  ///
  /// User profiles are private: when [allUsers] is false (a non-administrator)
  /// an implementation must only return the signed-in account's own profile
  /// document, identified locally by [ownUserId] (which may differ from the
  /// Firebase uid for accounts that were linked after being created offline).
  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
    bool allUsers = true,
    String? ownUserId,
  });

  /// Real-time document changes. The default is an empty stream so the app
  /// works identically with or without Firebase configured.
  ///
  /// [allUsers] and [ownUserId] have the same meaning as in [pull].
  Stream<RemoteChange> watchChanges({bool allUsers = true, String? ownUserId});

  /// Reads a single document, used to bootstrap a profile on a new device.
  Future<Map<String, Object?>?> fetch({
    required String entityType,
    required String entityId,
  });

  Future<Map<String, Object?>?> fetchWhere({
    required String entityType,
    required String field,
    required Object? value,
  });

  /// Claims the one-time administrator bootstrap document.
  ///
  /// Firestore rules only let an administrator change privileged fields when
  /// this document names their Firebase uid. Returns `true` when this session
  /// owns the bootstrap (created now, or already owned) and `false` when the
  /// backend is unavailable or another account claimed it first.
  Future<bool> claimAdministratorBootstrap() async => false;

  /// Whether the shared workspace already has an administrator.
  ///
  /// This is a read-only probe used to hide the one-time "Set up
  /// administrator" entry point on additional devices. It is read before
  /// sign-in, so the backend must expose the bootstrap marker publicly. The
  /// default (offline) implementation reports `false`, which keeps the local
  /// first-run flow working exactly as before.
  Future<bool> administratorExists() async => false;

  Future<void> close();
}

class SyncOperation {
  const SyncOperation({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.createdAt,
  });

  final String id;
  final String entityType;
  final String entityId;
  final String operation;
  final Map<String, Object?> payload;
  final DateTime? createdAt;

  bool get isDelete => operation == 'delete';

  factory SyncOperation.fromRow(Map<String, Object?> row) {
    Map<String, Object?> payload = const {};
    final raw = row['payload'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          payload = decoded.map(
            (key, value) => MapEntry(key.toString(), value),
          );
        }
      } catch (_) {
        payload = const {};
      }
    }
    return SyncOperation(
      id: row['id']! as String,
      entityType: row['entity_type']! as String,
      entityId: row['entity_id']! as String,
      operation: row['operation']! as String,
      payload: payload,
      createdAt: DateTime.tryParse('${row['created_at'] ?? ''}'),
    );
  }
}

/// One remote document update delivered by a listener or pull.
class RemoteChange {
  const RemoteChange({
    required this.entityType,
    required this.entityId,
    required this.data,
    required this.updatedAt,
    this.deleted = false,
  });

  final String entityType;
  final String entityId;
  final Map<String, Object?> data;
  final DateTime? updatedAt;
  final bool deleted;
}

/// Used until Firebase is configured. Mutations stay in the outbox so they can
/// be replayed later; nothing is dropped.
class NoopRemoteApi implements RemoteApi {
  const NoopRemoteApi();

  @override
  bool get isConfigured => false;

  @override
  bool get isReady => false;

  @override
  String? get currentUserId => null;

  @override
  Stream<bool> get readyChanges => const Stream<bool>.empty();

  @override
  Future<void> push(SyncOperation operation) async {}

  @override
  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
    bool allUsers = true,
    String? ownUserId,
  }) async => const [];

  @override
  Stream<RemoteChange> watchChanges({
    bool allUsers = true,
    String? ownUserId,
  }) => const Stream.empty();

  @override
  Future<Map<String, Object?>?> fetch({
    required String entityType,
    required String entityId,
  }) async => null;

  @override
  Future<Map<String, Object?>?> fetchWhere({
    required String entityType,
    required String field,
    required Object? value,
  }) async => null;

  @override
  Future<bool> claimAdministratorBootstrap() async => false;

  @override
  Future<bool> administratorExists() async => false;

  @override
  Future<void> close() async {}
}
