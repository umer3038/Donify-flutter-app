import '../../core/enums.dart';
import '../../core/formatting.dart';

/// A single in-app notification row.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.kind,
    this.entityType,
    this.entityId,
    this.dedupeKey,
    this.readAt,
    this.createdAt,
  });

  final String id;
  final String userId;
  final String title;
  final String body;
  final NotificationKind kind;
  final String? entityType;
  final String? entityId;
  final String? dedupeKey;
  final DateTime? readAt;
  final DateTime? createdAt;

  bool get isRead => readAt != null;

  factory AppNotification.fromMap(Map<String, Object?> map) => AppNotification(
    id: map['id']! as String,
    userId: map['user_id']! as String,
    title: map['title']! as String,
    body: (map['body'] as String?) ?? '',
    kind: NotificationKind.parse(map['kind'] as String?),
    entityType: map['entity_type'] as String?,
    entityId: map['entity_id'] as String?,
    dedupeKey: map['dedupe_key'] as String?,
    readAt: parseDate(map['read_at']),
    createdAt: parseDate(map['created_at']),
  );
}
