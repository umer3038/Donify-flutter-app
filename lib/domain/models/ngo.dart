import '../../core/enums.dart';
import '../../core/formatting.dart';

class Ngo {
  const Ngo({
    required this.id,
    required this.name,
    required this.causeCategory,
    required this.verificationStatus,
    required this.description,
    required this.address,
    required this.contactEmail,
    required this.active,
    this.phone,
    this.registrationNumber,
    this.photoUrl,
    this.lat,
    this.lng,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final ItemCategory causeCategory;
  final VerificationStatus verificationStatus;
  final String description;
  final String address;
  final String contactEmail;
  final bool active;
  final String? phone;
  final String? registrationNumber;
  final String? photoUrl;
  final double? lat;
  final double? lng;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get canReceiveDonations =>
      active && verificationStatus.canReceiveDonations;

  factory Ngo.fromMap(Map<String, Object?> map) => Ngo(
    id: map['id']! as String,
    name: map['name']! as String,
    causeCategory: ItemCategory.parse(map['cause_category'] as String?),
    verificationStatus: VerificationStatus.parse(
      map['verification_status'] as String?,
    ),
    description: (map['description'] as String?) ?? '',
    address: (map['address'] as String?) ?? '',
    contactEmail: (map['contact_email'] as String?) ?? '',
    active: (map['active'] as int? ?? 1) == 1,
    phone: map['phone'] as String?,
    registrationNumber: map['registration_number'] as String?,
    photoUrl: map['photo_url'] as String?,
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'cause_category': causeCategory.name,
    'verification_status': verificationStatus.name,
    'description': description,
    'address': address,
    'contact_email': contactEmail,
    'active': active ? 1 : 0,
    'phone': phone,
    'registration_number': registrationNumber,
    'photo_url': photoUrl,
    'lat': lat,
    'lng': lng,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };

  Ngo copyWith({
    String? name,
    ItemCategory? causeCategory,
    VerificationStatus? verificationStatus,
    String? description,
    String? address,
    String? contactEmail,
    bool? active,
    String? phone,
    String? registrationNumber,
    String? photoUrl,
    double? lat,
    double? lng,
  }) => Ngo(
    id: id,
    name: name ?? this.name,
    causeCategory: causeCategory ?? this.causeCategory,
    verificationStatus: verificationStatus ?? this.verificationStatus,
    description: description ?? this.description,
    address: address ?? this.address,
    contactEmail: contactEmail ?? this.contactEmail,
    active: active ?? this.active,
    phone: phone ?? this.phone,
    registrationNumber: registrationNumber ?? this.registrationNumber,
    photoUrl: photoUrl ?? this.photoUrl,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );
}
