import '../../core/enums.dart';
import '../../core/formatting.dart';

class AutoRule {
  const AutoRule({
    required this.id,
    required this.donorId,
    required this.name,
    required this.enabled,
    required this.category,
    required this.minQuantity,
    required this.minUrgency,
    required this.maxDistanceKm,
    required this.monthlyLimit,
    required this.monthKey,
    required this.monthCount,
    required this.autoQueue,
    this.notifyOnly = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String donorId;
  final String name;
  final bool enabled;
  final ItemCategory category;
  final int minQuantity;
  final Urgency minUrgency;
  final double maxDistanceKm;
  final int monthlyLimit;
  final String monthKey;
  final int monthCount;
  final bool autoQueue;

  /// When true the rule sends a note and creates nothing. The donor decides.
  final bool notifyOnly;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get hasBudget => monthCount < monthlyLimit;

  factory AutoRule.fromMap(Map<String, Object?> map) => AutoRule(
    id: map['id']! as String,
    donorId: map['donor_id']! as String,
    name: map['name']! as String,
    enabled: (map['enabled'] as int? ?? 1) == 1,
    category: ItemCategory.parse(map['category'] as String?),
    minQuantity: map['min_quantity'] as int? ?? 1,
    minUrgency: Urgency.parse(map['min_urgency'] as String?),
    maxDistanceKm: (map['max_distance_km'] as num?)?.toDouble() ?? 25,
    monthlyLimit: map['monthly_limit'] as int? ?? 4,
    monthKey: (map['month_key'] as String?) ?? '',
    monthCount: map['month_count'] as int? ?? 0,
    autoQueue: (map['auto_queue'] as int? ?? 1) == 1,
    notifyOnly: (map['notify_only'] as int? ?? 0) == 1,
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'donor_id': donorId,
    'name': name,
    'enabled': enabled ? 1 : 0,
    'category': category.name,
    'min_quantity': minQuantity,
    'min_urgency': minUrgency.name,
    'max_distance_km': maxDistanceKm,
    'monthly_limit': monthlyLimit,
    'month_key': monthKey,
    'month_count': monthCount,
    'auto_queue': autoQueue ? 1 : 0,
    'notify_only': notifyOnly ? 1 : 0,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };

  AutoRule copyWith({
    String? name,
    bool? enabled,
    ItemCategory? category,
    int? minQuantity,
    Urgency? minUrgency,
    double? maxDistanceKm,
    int? monthlyLimit,
    String? monthKey,
    int? monthCount,
    bool? autoQueue,
    bool? notifyOnly,
  }) => AutoRule(
    id: id,
    donorId: donorId,
    name: name ?? this.name,
    enabled: enabled ?? this.enabled,
    category: category ?? this.category,
    minQuantity: minQuantity ?? this.minQuantity,
    minUrgency: minUrgency ?? this.minUrgency,
    maxDistanceKm: maxDistanceKm ?? this.maxDistanceKm,
    monthlyLimit: monthlyLimit ?? this.monthlyLimit,
    monthKey: monthKey ?? this.monthKey,
    monthCount: monthCount ?? this.monthCount,
    autoQueue: autoQueue ?? this.autoQueue,
    notifyOnly: notifyOnly ?? this.notifyOnly,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );
}
