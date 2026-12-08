import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import 'app_exception.dart';

/// A human-readable place plus its coordinates.
class GeoPlace {
  const GeoPlace({required this.label, required this.lat, required this.lng});

  final String label;
  final double lat;
  final double lng;
}

/// Resolves pickup locations from the device GPS or a manual search.
///
/// Every method fails with a clear [AppException] so forms can show the donor
/// what went wrong and let them type an address instead.
class LocationService {
  const LocationService();

  static const String _userAgent = 'Donify/1.0 (donation logistics app)';

  /// Browsers forbid setting `User-Agent`; Nominatim still accepts the request
  /// through the browser's own headers.
  Map<String, String> get _headers =>
      kIsWeb ? const {} : const {'User-Agent': _userAgent};

  /// Returns the current GPS position, asking for permission when needed.
  Future<GeoPlace> currentPlace() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw const AppException(
          'Location services are turned off. Enable GPS, or type your address '
          'and drop the pin on the map.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw const AppException(
          'Location permission was denied. You can still type the pickup '
          'address or drop a pin manually.',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        throw const AppException(
          'Location permission is blocked for Donify. Allow it in your browser '
          'or system settings, or type the pickup address instead.',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      final label = await _reverseGeocode(
        position.latitude,
        position.longitude,
      );
      return GeoPlace(
        label: label,
        lat: position.latitude,
        lng: position.longitude,
      );
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException(
        'We could not read your GPS location. Check that location services are '
        'allowed, or type the pickup address instead. ($error)',
      );
    }
  }

  /// Uses OpenStreetMap Nominatim to turn coordinates into an address.
  Future<String> _reverseGeocode(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': lat.toString(),
        'lon': lng.toString(),
        'zoom': '18',
      });
      final response = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['display_name'] is String) {
          return data['display_name'] as String;
        }
      }
    } catch (_) {
      // Reverse geocoding is a nicety: keep the coordinates usable even when
      // the lookup fails or the device is offline.
    }
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  /// Free-text address search used by the "search" option on the forms.
  Future<List<GeoPlace>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'jsonv2',
        'q': trimmed,
        'limit': '6',
        'addressdetails': '1',
      });
      final response = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw const AppException(
          'Address search is unavailable right now. Type the full address and '
          'drop the pin manually.',
        );
      }
      final data = jsonDecode(response.body);
      if (data is! List) return const [];
      final places = <GeoPlace>[];
      for (final item in data) {
        if (item is! Map) continue;
        final lat = double.tryParse('${item['lat']}');
        final lng = double.tryParse('${item['lon']}');
        final label = item['display_name'];
        if (lat == null || lng == null || label is! String) continue;
        places.add(GeoPlace(label: label, lat: lat, lng: lng));
      }
      return places;
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException(
        'We could not search addresses. Check your connection, or type the '
        'address and drop the pin manually. ($error)',
      );
    }
  }
}
