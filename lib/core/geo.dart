import 'dart:math' as math;

/// Great-circle distance in kilometres. Coordinates missing on either side
/// return null so callers can fall back to neutral matching scores.
double? distanceKm({
  double? fromLat,
  double? fromLng,
  double? toLat,
  double? toLng,
}) {
  if (fromLat == null || fromLng == null || toLat == null || toLng == null) {
    return null;
  }
  const earthRadiusKm = 6371.0;
  final dLat = _radians(toLat - fromLat);
  final dLng = _radians(toLng - fromLng);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_radians(fromLat)) *
          math.cos(_radians(toLat)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return earthRadiusKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

double _radians(double degrees) => degrees * math.pi / 180;

String formatDistance(double? km) {
  if (km == null) return 'Distance unavailable';
  if (km < 1) return '${(km * 1000).round()} m away';
  return '${km.toStringAsFixed(1)} km away';
}
