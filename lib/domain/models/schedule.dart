import '../../core/enums.dart';
import '../../core/formatting.dart';

class DonationSchedule {
  const DonationSchedule({
    required this.id,
    required this.donorId,
    required this.title,
    required this.category,
    required this.description,
    required this.quantity,
    required this.unit,
    required this.pickupAddress,
    required this.recurrence,
    required this.timeMinutes,
    required this.startsOn,
    required this.nextRunAt,
    required this.status,
    required this.autoMatch,
    required this.autoQueue,
    this.daysOfWeek = const <int>[],
    this.dayOfMonth,
    this.endsOn,
    this.lastRunAt,
    this.preferredNgoId,
    this.lat,
    this.lng,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String donorId;
  final String title;
  final ItemCategory category;
  final String description;
  final int quantity;
  final String unit;
  final String pickupAddress;
  final ScheduleRecurrence recurrence;

  /// Minutes since midnight, local time.
  final int timeMinutes;
  final DateTime startsOn;
  final DateTime? endsOn;
  final DateTime nextRunAt;
  final DateTime? lastRunAt;
  final ScheduleStatus status;
  final bool autoMatch;
  final bool autoQueue;

  /// ISO weekdays: 1 = Monday, 7 = Sunday. Used by weekly/biweekly.
  final List<int> daysOfWeek;
  final int? dayOfMonth;
  final String? preferredNgoId;
  final double? lat;
  final double? lng;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isActive => status == ScheduleStatus.active;

  factory DonationSchedule.fromMap(Map<String, Object?> map) {
    final rawDays = (map['days_of_week'] as String?) ?? '';
    return DonationSchedule(
      id: map['id']! as String,
      donorId: map['donor_id']! as String,
      title: map['title']! as String,
      category: ItemCategory.parse(map['category'] as String?),
      description: (map['description'] as String?) ?? '',
      quantity: map['quantity'] as int? ?? 1,
      unit: (map['unit'] as String?) ?? 'items',
      pickupAddress: (map['pickup_address'] as String?) ?? '',
      recurrence: ScheduleRecurrence.parse(map['recurrence'] as String?),
      timeMinutes: map['time_minutes'] as int? ?? 9 * 60,
      startsOn: parseDate(map['starts_on']) ?? DateTime.now(),
      endsOn: parseDate(map['ends_on']),
      nextRunAt: parseDate(map['next_run_at']) ?? DateTime.now(),
      lastRunAt: parseDate(map['last_run_at']),
      status: ScheduleStatus.parse(map['status'] as String?),
      autoMatch: (map['auto_match'] as int? ?? 1) == 1,
      autoQueue: (map['auto_queue'] as int? ?? 0) == 1,
      daysOfWeek: rawDays
          .split(',')
          .where((part) => part.trim().isNotEmpty)
          .map((part) => int.tryParse(part.trim()))
          .whereType<int>()
          .toList(),
      dayOfMonth: map['day_of_month'] as int?,
      preferredNgoId: map['preferred_ngo_id'] as String?,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      createdAt: parseDate(map['created_at']),
      updatedAt: parseDate(map['updated_at']),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'donor_id': donorId,
    'title': title,
    'category': category.name,
    'description': description,
    'quantity': quantity,
    'unit': unit,
    'pickup_address': pickupAddress,
    'recurrence': recurrence.name,
    'time_minutes': timeMinutes,
    'starts_on': serializeDate(startsOn),
    'ends_on': serializeDate(endsOn),
    'next_run_at': serializeDate(nextRunAt),
    'last_run_at': serializeDate(lastRunAt),
    'status': status.name,
    'auto_match': autoMatch ? 1 : 0,
    'auto_queue': autoQueue ? 1 : 0,
    'days_of_week': daysOfWeek.join(','),
    'day_of_month': dayOfMonth,
    'preferred_ngo_id': preferredNgoId,
    'lat': lat,
    'lng': lng,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };

  DonationSchedule copyWith({
    String? title,
    ItemCategory? category,
    String? description,
    int? quantity,
    String? unit,
    String? pickupAddress,
    ScheduleRecurrence? recurrence,
    int? timeMinutes,
    DateTime? startsOn,
    DateTime? endsOn,
    bool clearEndsOn = false,
    DateTime? nextRunAt,
    DateTime? lastRunAt,
    ScheduleStatus? status,
    bool? autoMatch,
    bool? autoQueue,
    List<int>? daysOfWeek,
    int? dayOfMonth,
    String? preferredNgoId,
    bool clearPreferredNgo = false,
    double? lat,
    double? lng,
  }) => DonationSchedule(
    id: id,
    donorId: donorId,
    title: title ?? this.title,
    category: category ?? this.category,
    description: description ?? this.description,
    quantity: quantity ?? this.quantity,
    unit: unit ?? this.unit,
    pickupAddress: pickupAddress ?? this.pickupAddress,
    recurrence: recurrence ?? this.recurrence,
    timeMinutes: timeMinutes ?? this.timeMinutes,
    startsOn: startsOn ?? this.startsOn,
    endsOn: clearEndsOn ? null : (endsOn ?? this.endsOn),
    nextRunAt: nextRunAt ?? this.nextRunAt,
    lastRunAt: lastRunAt ?? this.lastRunAt,
    status: status ?? this.status,
    autoMatch: autoMatch ?? this.autoMatch,
    autoQueue: autoQueue ?? this.autoQueue,
    daysOfWeek: daysOfWeek ?? this.daysOfWeek,
    dayOfMonth: dayOfMonth ?? this.dayOfMonth,
    preferredNgoId: clearPreferredNgo
        ? null
        : (preferredNgoId ?? this.preferredNgoId),
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );
}
