import '../../core/enums.dart';
import '../../core/formatting.dart';

class Donation {
  const Donation({
    required this.id,
    required this.donorId,
    required this.title,
    required this.category,
    required this.description,
    required this.quantity,
    required this.unit,
    required this.condition,
    required this.pickupAddress,
    required this.status,
    required this.source,
    this.lat,
    this.lng,
    this.preferredNgoId,
    this.assignedNgoId,
    this.requestId,
    this.scheduleId,
    this.scheduledFor,
    this.handoffExpiresAt,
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
  final String condition;
  final String pickupAddress;
  final DonationStatus status;
  final DonationSource source;
  final double? lat;
  final double? lng;
  final String? preferredNgoId;
  final String? assignedNgoId;
  final String? requestId;
  final String? scheduleId;
  final DateTime? scheduledFor;
  final DateTime? handoffExpiresAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isScheduled =>
      source == DonationSource.scheduled ||
      source == DonationSource.autoRule ||
      scheduledFor != null;

  factory Donation.fromMap(Map<String, Object?> map) => Donation(
    id: map['id']! as String,
    donorId: map['donor_id']! as String,
    title: map['title']! as String,
    category: ItemCategory.parse(map['category'] as String?),
    description: (map['description'] as String?) ?? '',
    quantity: map['quantity'] as int? ?? 1,
    unit: (map['unit'] as String?) ?? 'items',
    condition: (map['condition'] as String?) ?? 'Good',
    pickupAddress: (map['pickup_address'] as String?) ?? '',
    status: DonationStatus.parse(map['status'] as String?),
    source: DonationSource.parse(map['source'] as String?),
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
    preferredNgoId: map['preferred_ngo_id'] as String?,
    assignedNgoId: map['assigned_ngo_id'] as String?,
    requestId: map['request_id'] as String?,
    scheduleId: map['schedule_id'] as String?,
    scheduledFor: parseDate(map['scheduled_for']),
    handoffExpiresAt: parseDate(map['handoff_expires_at']),
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'donor_id': donorId,
    'title': title,
    'category': category.name,
    'description': description,
    'quantity': quantity,
    'unit': unit,
    'condition': condition,
    'pickup_address': pickupAddress,
    'status': status.name,
    'source': source.name,
    'lat': lat,
    'lng': lng,
    'preferred_ngo_id': preferredNgoId,
    'assigned_ngo_id': assignedNgoId,
    'request_id': requestId,
    'schedule_id': scheduleId,
    'scheduled_for': serializeDate(scheduledFor),
    'handoff_expires_at': serializeDate(handoffExpiresAt),
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };
}

/// A donation joined with donor/NGO/request labels for display.
class DonationView {
  const DonationView({
    required this.donation,
    required this.donorName,
    this.donorEmail,
    this.ngoName,
    this.requestTitle,
  });

  final Donation donation;
  final String donorName;
  final String? donorEmail;
  final String? ngoName;
  final String? requestTitle;

  static DonationView fromJoinedMap(Map<String, Object?> map) {
    final donation = Donation.fromMap(map);
    return DonationView(
      donation: donation,
      donorName: (map['donor_name'] as String?) ?? 'Donor',
      donorEmail: map['donor_email'] as String?,
      ngoName: map['ngo_name'] as String?,
      requestTitle: map['request_title'] as String?,
    );
  }
}
