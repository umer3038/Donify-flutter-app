import '../../core/enums.dart';
import '../../core/formatting.dart';
import 'ngo.dart';

class NgoRequest {
  const NgoRequest({
    required this.id,
    required this.ngoId,
    required this.title,
    required this.category,
    required this.quantityRequested,
    required this.quantityFulfilled,
    required this.unit,
    required this.urgency,
    required this.status,
    required this.description,
    this.pickupAddress = '',
    this.lat,
    this.lng,
    this.neededBy,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String ngoId;
  final String title;
  final ItemCategory category;
  final int quantityRequested;
  final int quantityFulfilled;
  final String unit;
  final Urgency urgency;
  final RequestStatus status;
  final String description;
  final String pickupAddress;
  final double? lat;
  final double? lng;
  final DateTime? neededBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get remaining =>
      (quantityRequested - quantityFulfilled).clamp(0, quantityRequested);

  double get progress => quantityRequested == 0
      ? 1
      : (quantityFulfilled / quantityRequested).clamp(0, 1);

  bool get isOpen => status.isOpen && remaining > 0;

  factory NgoRequest.fromMap(Map<String, Object?> map) => NgoRequest(
    id: map['id']! as String,
    ngoId: map['ngo_id']! as String,
    title: map['title']! as String,
    category: ItemCategory.parse(map['category'] as String?),
    quantityRequested: map['quantity_requested'] as int? ?? 0,
    quantityFulfilled: map['quantity_fulfilled'] as int? ?? 0,
    unit: (map['unit'] as String?) ?? 'items',
    urgency: Urgency.parse(map['urgency'] as String?),
    status: RequestStatus.parse(map['status'] as String?),
    description: (map['description'] as String?) ?? '',
    pickupAddress: (map['pickup_address'] as String?) ?? '',
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
    neededBy: parseDate(map['needed_by']),
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'ngo_id': ngoId,
    'title': title,
    'category': category.name,
    'quantity_requested': quantityRequested,
    'quantity_fulfilled': quantityFulfilled,
    'unit': unit,
    'urgency': urgency.name,
    'status': status.name,
    'description': description,
    'pickup_address': pickupAddress,
    'lat': lat,
    'lng': lng,
    'needed_by': serializeDate(neededBy),
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };
}

/// A request joined with the NGO that posted it, used by matching and lists.
class NgoRequestView {
  const NgoRequestView({required this.request, required this.ngo});

  final NgoRequest request;
  final Ngo ngo;
}
