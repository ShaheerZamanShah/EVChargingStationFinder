import 'package:latlong2/latlong.dart';

import 'charger.dart';
import 'route_plan.dart';

/// What the user asked for on the "Plan a trip" screen.
class TripRequest {
  const TripRequest({
    required this.origin,
    required this.originName,
    required this.destination,
    required this.destinationName,
    required this.startRangeKm,
    required this.fullRangeKm,
    required this.reserve,
  });

  final LatLng origin;
  final String originName;
  final LatLng destination;
  final String destinationName;

  /// Range shown in the car right now.
  final double startRangeKm;

  /// Range on a full battery (used after each charging stop).
  final double fullRangeKm;

  /// Keep a safety reserve (10 % of full range) at every arrival.
  final bool reserve;
}

class TripStop {
  const TripStop({
    required this.charger,
    required this.arriveRangeKm,
    required this.departRangeKm,
    required this.legMeters,
    required this.legSeconds,
    required this.chargeMinutes,
    required this.detourKm,
  });

  final Charger charger;

  /// Estimated range when pulling in, and after charging.
  final double arriveRangeKm;
  final double departRangeKm;

  /// Driving leg that ends at this stop.
  final double legMeters;
  final double legSeconds;

  /// Estimated time on the charger.
  final double chargeMinutes;

  /// Extra distance compared with driving straight through.
  final double detourKm;
}

class TripPlan {
  const TripPlan({
    required this.request,
    required this.route,
    required this.directMeters,
    required this.stops,
    required this.finalLegMeters,
    required this.finalLegSeconds,
    required this.arrivalRangeKm,
    this.warning,
  });

  final TripRequest request;

  /// Full route origin → stops → destination.
  final RoutePlan route;

  /// Length of the direct route without charging detours.
  final double directMeters;
  final List<TripStop> stops;
  final double finalLegMeters;
  final double finalLegSeconds;

  /// Estimated range on arrival at the destination.
  final double arrivalRangeKm;

  /// Set when the plan is not fully safe (e.g. no charger in reach).
  final String? warning;

  bool get needsCharging => stops.isNotEmpty;
  bool get feasible => warning == null;
  double get driveSeconds => route.durationSeconds;
  double get chargeMinutes => stops.fold(0, (s, x) => s + x.chargeMinutes);
  double get totalSeconds => driveSeconds + chargeMinutes * 60;
  List<LatLng> get waypoints => [request.origin, ...stops.map((s) => s.charger.position), request.destination];
}
