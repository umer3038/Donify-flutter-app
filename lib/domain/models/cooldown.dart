import '../../core/enums.dart';
import '../../core/formatting.dart';

/// Blocks an NGO from publishing another request in the same category for one
/// hour after a request is fulfilled or closed.
///
/// Rows are keyed by `(ngo_id, category)` so only the most recent cooldown is
/// kept locally. Firestore documents use the composite entity id
/// `<ngoId>::<category>`.
class CategoryCooldown {
  const CategoryCooldown({
    required this.ngoId,
    required this.category,
    required this.startedAt,
    required this.expiresAt,
    this.requestId,
    this.reason = '',
  });

  final String ngoId;
  final ItemCategory category;
  final String? requestId;
  final String reason;
  final DateTime startedAt;
  final DateTime expiresAt;

  String get id => '$ngoId::${category.name}';

  bool isActiveAt(DateTime at) => expiresAt.isAfter(at);

  Duration remainingAt(DateTime at) {
    final remaining = expiresAt.difference(at);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  factory CategoryCooldown.fromMap(Map<String, Object?> map) =>
      CategoryCooldown(
        ngoId: map['ngo_id']! as String,
        category: ItemCategory.parse(map['category'] as String?),
        requestId: map['request_id'] as String?,
        reason: (map['reason'] as String?) ?? '',
        startedAt: parseDate(map['started_at']) ?? DateTime.now(),
        expiresAt: parseDate(map['expires_at']) ?? DateTime.now(),
      );

  Map<String, Object?> toMap() => {
    'ngo_id': ngoId,
    'category': category.name,
    'request_id': requestId,
    'reason': reason,
    'started_at': serializeDate(startedAt),
    'expires_at': serializeDate(expiresAt),
  };
}
