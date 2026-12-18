import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Why the phone's position could not be read.
enum LocationFailure { servicesOff, denied, deniedForever, unavailable }

class LocationException implements Exception {
  const LocationException(this.failure);

  final LocationFailure failure;

  @override
  String toString() => 'LocationException(${failure.name})';
}

/// The phone's position for a Location extra field, behind an interface so a
/// test never reaches the platform.
abstract interface class LocationService {
  /// One reading, as LubeLogger's Location field holds it: `latitude,longitude`.
  /// Throws a [LocationException]; asks for the permission the first time.
  Future<String> current();
}

/// `latitude,longitude` with a dot and six decimals (about 0.1 m), whatever the
/// phone's language: a comma-decimal server would otherwise read it as another
/// number (issue #30). `toString` is avoided because it falls back to an
/// exponent for values very close to zero.
String formatCoordinates(double latitude, double longitude) =>
    '${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  /// A cold GPS fix outdoors can take longer than the web's four seconds, and
  /// the form shows a spinner meanwhile.
  static const _timeLimit = Duration(seconds: 15);

  @override
  Future<String> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(LocationFailure.servicesOff);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    switch (permission) {
      case LocationPermission.deniedForever:
        throw const LocationException(LocationFailure.deniedForever);
      case LocationPermission.denied || LocationPermission.unableToDetermine:
        throw const LocationException(LocationFailure.denied);
      case LocationPermission.whileInUse || LocationPermission.always:
        break;
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _timeLimit,
        ),
      );
      return formatCoordinates(position.latitude, position.longitude);
    } on Object {
      throw const LocationException(LocationFailure.unavailable);
    }
  }
}
