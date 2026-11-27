import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

enum LocationAccess { unknown, granted, denied, deniedForever, serviceOff }

class LocationService {
  Future<LocationAccess> ensureAccess({bool request = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied && request) p = await Geolocator.requestPermission();
    return switch (p) {
      LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      _ => LocationAccess.denied,
    };
  }

  Future<Position?> lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  Future<Position?> current() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
    } catch (_) {
      return null;
    }
  }

  Stream<Position> stream({bool navigation = false}) {
    final distance = navigation ? 3 : 8;
    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: navigation ? LocationAccuracy.bestForNavigation : LocationAccuracy.high,
        distanceFilter: distance,
        intervalDuration: Duration(milliseconds: navigation ? 1000 : 3000),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: navigation ? LocationAccuracy.bestForNavigation : LocationAccuracy.high,
        distanceFilter: distance,
        activityType: ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: !navigation,
      );
    } else {
      settings = LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: distance);
    }
    return Geolocator.getPositionStream(locationSettings: settings);
  }

  Future<void> openSettings(LocationAccess a) async {
    if (a == LocationAccess.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}
