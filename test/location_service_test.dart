import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lubelogger_mobile/core/location/location_service.dart';
// Only for the mixin that lets a test replace the platform implementation.
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Answers every call from the fields below, so a test picks what the platform
/// does at each step.
class _FakePlatform extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  bool enabled = true;

  /// What `isLocationServiceEnabled` throws instead of answering, if set.
  Object? enabledThrows;
  LocationPermission check = LocationPermission.whileInUse;
  Future<LocationPermission> Function() request = () async =>
      LocationPermission.whileInUse;
  Future<Position> Function() position = () async => Position(
    latitude: 50.0647,
    longitude: 19.945,
    timestamp: DateTime(2026, 12, 18),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
  int requests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    final error = enabledThrows;
    if (error != null) throw error;
    return enabled;
  }

  @override
  Future<LocationPermission> checkPermission() async => check;

  @override
  Future<LocationPermission> requestPermission() {
    requests++;
    return request();
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) =>
      position();
}

/// What the pin makes of the platform's answers (issue #47): each failure keeps
/// its own reason, and a permission dialog that never answers cannot hang it.
void main() {
  late _FakePlatform platform;
  late GeolocatorPlatform original;
  const service = GeolocatorLocationService(
    permissionWait: Duration(milliseconds: 20),
  );

  setUp(() {
    original = GeolocatorPlatform.instance;
    platform = _FakePlatform();
    GeolocatorPlatform.instance = platform;
  });
  tearDown(() => GeolocatorPlatform.instance = original);

  Future<LocationException> failure() async {
    try {
      await service.current();
    } on LocationException catch (e) {
      return e;
    }
    fail('expected a LocationException');
  }

  test('a granted permission yields latitude,longitude', () async {
    expect(await service.current(), '50.064700,19.945000');
    expect(platform.requests, 0);
  });

  test('asks once when the permission is still undecided', () async {
    platform.check = LocationPermission.denied;
    expect(await service.current(), '50.064700,19.945000');
    expect(platform.requests, 1);
  });

  test('services off is reported before anything is asked', () async {
    platform.enabled = false;
    platform.check = LocationPermission.denied;
    expect((await failure()).failure, LocationFailure.servicesOff);
    expect(platform.requests, 0);
  });

  test(
    'a failed services check is servicesOff for the plugin\'s own code',
    () async {
      platform.enabledThrows = PlatformException(
        code: 'LOCATION_SERVICES_DISABLED',
      );
      final e = await failure();
      expect(e.failure, LocationFailure.servicesOff);
      expect(e.cause, isA<PlatformException>());
    },
  );

  test('any other platform error is unavailable', () async {
    platform.enabledThrows = PlatformException(code: 'SOMETHING_ELSE');
    final e = await failure();
    expect(e.failure, LocationFailure.unavailable);
    expect(e.cause, isA<PlatformException>());
  });

  test('a refused request is denied, a blocked one is deniedForever', () async {
    platform.check = LocationPermission.denied;
    platform.request = () async => LocationPermission.denied;
    expect((await failure()).failure, LocationFailure.denied);
    platform.request = () async => LocationPermission.deniedForever;
    expect((await failure()).failure, LocationFailure.deniedForever);
  });

  test('a permission dialog that never answers ends as denied', () async {
    platform.check = LocationPermission.denied;
    platform.request = () => Completer<LocationPermission>().future;
    final e = await failure();
    expect(e.failure, LocationFailure.denied);
    // Told apart from a tap on Deny in the log.
    expect(e.cause, isA<TimeoutException>());
  });

  test('location turned off during the reading is servicesOff', () async {
    platform.position = () async =>
        throw const LocationServiceDisabledException();
    expect((await failure()).failure, LocationFailure.servicesOff);
  });

  test('a permission withdrawn during the reading is denied', () async {
    platform.position = () async => throw const PermissionDeniedException('x');
    expect((await failure()).failure, LocationFailure.denied);
  });

  test(
    'a timeout or anything unexpected is unavailable, with its cause',
    () async {
      platform.position = () async => throw TimeoutException('slow');
      var e = await failure();
      expect(e.failure, LocationFailure.unavailable);
      expect(e.cause, isA<TimeoutException>());

      platform.position = () async => throw StateError('plugin');
      e = await failure();
      expect(e.failure, LocationFailure.unavailable);
      expect(e.cause, isA<StateError>());
    },
  );
}
