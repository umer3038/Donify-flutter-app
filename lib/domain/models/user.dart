import '../../core/enums.dart';
import '../../core/formatting.dart';

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.status,
    this.firebaseUid,
    this.ngoId,
    this.phone,
    this.address,
    this.lat,
    this.lng,
    this.photoUrl,
    this.points = 0,
    this.level = 1,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String email;
  final UserRole role;
  final AccountStatus status;
  final String? firebaseUid;
  final String? ngoId;
  final String? phone;
  final String? address;
  final double? lat;
  final double? lng;
  final String? photoUrl;
  final int points;
  final int level;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isAdmin => role == UserRole.admin;
  bool get isNgo => role == UserRole.ngoAdmin;
  bool get isDonor => role == UserRole.donor;

  /// Level is always derived from points so a stale stored level can never
  /// disagree with the donor's balance.
  int get computedLevel => points ~/ 100 + 1;

  int get pointsIntoLevel => points % 100;

  double get levelProgress => (points % 100) / 100;

  int get pointsToNextLevel => 100 - (points % 100);

  factory AppUser.fromMap(Map<String, Object?> map) => AppUser(
    id: map['id']! as String,
    name: map['name']! as String,
    email: map['email']! as String,
    role: UserRole.parse(map['role'] as String?),
    status: AccountStatus.parse(map['status'] as String?),
    firebaseUid: map['firebase_uid'] as String?,
    ngoId: map['ngo_id'] as String?,
    phone: map['phone'] as String?,
    address: map['address'] as String?,
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
    photoUrl: map['photo_url'] as String?,
    points: (map['points'] as num?)?.toInt() ?? 0,
    level: (map['level'] as num?)?.toInt() ?? 1,
    createdAt: parseDate(map['created_at']),
    updatedAt: parseDate(map['updated_at']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role.name,
    'status': status.name,
    'firebase_uid': firebaseUid,
    'ngo_id': ngoId,
    'phone': phone,
    'address': address,
    'lat': lat,
    'lng': lng,
    'photo_url': photoUrl,
    'points': points,
    'level': level,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };

  /// Profile fields safe to replicate to Firestore.
  ///
  /// Password hashes, salts, recovery answers and lockout counters deliberately
  /// never leave the device. Firebase Auth is the shared credential store; the
  /// SQLite row is the offline mirror.
  Map<String, Object?> toSyncMap() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role.name,
    'status': status.name,
    'firebase_uid': firebaseUid,
    'ngo_id': ngoId,
    'phone': phone,
    'address': address,
    'lat': lat,
    'lng': lng,
    'photo_url': photoUrl,
    'points': points,
    'level': level,
    'created_at': serializeDate(createdAt),
    'updated_at': serializeDate(updatedAt),
  };
}
