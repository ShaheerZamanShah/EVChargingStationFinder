import 'package:latlong2/latlong.dart';

import '../core/geo.dart';

class RouteStep {
  const RouteStep({
    required this.type,
    required this.modifier,
    required this.name,
    required this.distance,
    required this.duration,
    required this.location,
    required this.instruction,
    this.exit,
  });

  final String type; // OSRM maneuver type
  final String? modifier; // left, slight right, uturn ...
  final String name;
  final double distance; // metres of this step (after the maneuver)
  final double duration; // seconds
  final LatLng location; // where the maneuver happens
  final String instruction;
  final int? exit;
}

class RouteLeg {
  const RouteLeg(this.distanceMeters, this.durationSeconds);
  final double distanceMeters;
  final double durationSeconds;
}

class RoutePlan {
  RoutePlan({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.steps,
    this.legs = const [],
  })
      : cumulative = cumulativeDistances(points) {
    // Distance along the route where each maneuver happens.
    final at = <double>[];
    var hint = 0;
    for (final s in steps) {
      final snap = snapToPolyline(points, cumulative, s.location, hint: hint);
      hint = snap.segment;
      at.add(snap.alongMeters);
    }
    stepStarts = at;
  }

  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final List<RouteStep> steps;
  final List<RouteLeg> legs;
  final List<double> cumulative;
  late final List<double> stepStarts;

  double get geometryLength => cumulative.isEmpty ? 0 : cumulative.last;
}

/// Live progress of the user along a [RoutePlan].
class RouteProgress {
  const RouteProgress({
    required this.remainingMeters,
    required this.remainingSeconds,
    required this.nextStepIndex,
    required this.distanceToNextStep,
    required this.snapSegment,
    required this.snappedPoint,
    required this.offRouteMeters,
  });

  final double remainingMeters;
  final double remainingSeconds;
  final int nextStepIndex;
  final double distanceToNextStep;
  final int snapSegment;
  final LatLng snappedPoint;
  final double offRouteMeters;
}
