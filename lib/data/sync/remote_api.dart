import 'dart:convert';

/// Boundary for a future Donify backend. The local database remains the source
/// of truth, so the default implementation simply reports "not configured".
abstract class RemoteApi {
  bool get isConfigured;

  Future<void> push(SyncOperation operation);

  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
  });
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

/// Used until a backend URL is provided. Mutations stay in the outbox so they
/// can be replayed later; nothing is dropped.
class NoopRemoteApi implements RemoteApi {
  const NoopRemoteApi();

  @override
  bool get isConfigured => false;

  @override
  Future<void> push(SyncOperation operation) async {}

  @override
  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
  }) async => const [];
}
