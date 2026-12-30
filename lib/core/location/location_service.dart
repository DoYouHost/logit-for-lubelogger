import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

/// Why the phone's position could not be read.
enum LocationFailure { servicesOff, denied, deniedForever, unavailable }

class LocationException implements Exception {
  const LocationException(this.failure, [this.cause]);

  final LocationFailure failure;

  /// What the platform threw, kept so the log can name its type.
  final Object? cause;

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
  const GeolocatorLocationService({
    this.permissionWait = const Duration(seconds: 60),
  });

  /// How long to wait for the permission dialog. On Android a request the system
  /// cancels (an empty result) never completes in geolocator_android 5.3.1, and
  /// the pin would spin for good. The plugin has no way to cancel a request, so
  /// a dialog still open after this is reported as a refusal; an Allow tapped
  /// afterwards is honoured on the next tap.
  final Duration permissionWait;

  /// A cold GPS fix outdoors can take longer than the web's four seconds, and
  /// the form shows a spinner meanwhile.
  static const _timeLimit = Duration(seconds: 15);

  @override
  Future<String> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationException(LocationFailure.servicesOff);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission().timeout(
          permissionWait,
          // Reported as a refusal, but with the timeout as its cause so the log
          // can tell it from a tap on Deny.
          onTimeout: () => throw LocationException(
            LocationFailure.denied,
            TimeoutException('permission dialog', permissionWait),
          ),
        );
      }
      switch (permission) {
        case LocationPermission.deniedForever:
          throw const LocationException(LocationFailure.deniedForever);
        case LocationPermission.denied || LocationPermission.unableToDetermine:
          throw const LocationException(LocationFailure.denied);
        case LocationPermission.whileInUse || LocationPermission.always:
          break;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _timeLimit,
        ),
      );
      return formatCoordinates(position.latitude, position.longitude);
    } on LocationException {
      rethrow;
    } on LocationServiceDisabledException catch (e) {
      // Turned off between the check and the reading.
      throw LocationException(LocationFailure.servicesOff, e);
    } on PermissionDeniedException catch (e) {
      // Withdrawn between the check and the reading.
      throw LocationException(LocationFailure.denied, e);
    } on PlatformException catch (e) {
      // The plugin turns most platform errors into exceptions of its own, but
      // not `isLocationServiceEnabled`'s, and it leaves unmapped codes (such as
      // ERROR_WHILE_ACQUIRING_POSITION) as they are.
      throw LocationException(
        e.code == 'LOCATION_SERVICES_DISABLED'
            ? LocationFailure.servicesOff
            : LocationFailure.unavailable,
        e,
      );
    } on Object catch (e) {
      throw LocationException(LocationFailure.unavailable, e);
    }
  }
}
