import 'package:latlong2/latlong.dart';

import '../core/config.dart';
import '../models/route_plan.dart';
import 'http_util.dart';

class DriveLeg {
  const DriveLeg(this.meters, this.seconds);
  final double meters;
  final double seconds;
}

/// Driving routes and distance matrices from OSRM.
class RoutingService {
  String _c(LatLng p) => '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';

  Future<RoutePlan> route(LatLng from, LatLng to, {double? heading}) => routeVia([from, to], heading: heading);

  /// Driving route through every point in order (origin, stops…, destination).
  /// The result's [RoutePlan.legs] has one entry per pair of points.
  Future<RoutePlan> routeVia(List<LatLng> points, {double? heading}) async {
    assert(points.length >= 2);
    final bearings = heading != null && heading >= 0
        ? '&bearings=${heading.round()},60${';' * (points.length - 1)}'
        : '';
    final coords0 = points.map(_c).join(';');
    final uris = AppConfig.osrmEndpoints
        .map((b) => Uri.parse(
            '$b/route/v1/driving/$coords0?overview=full&geometries=geojson&steps=true&alternatives=false$bearings'))
        .toList();
    final json = await getJsonWithFallback(uris, timeout: const Duration(seconds: 25));
    if (json['code'] != 'Ok' || (json['routes'] as List).isEmpty) {
      throw NetworkException('No driving route found to this destination.');
    }
    final r = (json['routes'] as List).first as Map<String, dynamic>;
    final coords = ((r['geometry'] as Map)['coordinates'] as List)
        .map((c) => LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()))
        .toList();

    final steps = <RouteStep>[];
    for (final leg in (r['legs'] as List)) {
      for (final s in ((leg as Map)['steps'] as List)) {
        final m = (s as Map).cast<String, dynamic>();
        final man = (m['maneuver'] as Map).cast<String, dynamic>();
        final loc = man['location'] as List;
        final type = man['type'] as String? ?? 'continue';
        final modifier = man['modifier'] as String?;
        final name = _streetName(m);
        final exit = (man['exit'] as num?)?.toInt();
        steps.add(RouteStep(
          type: type,
          modifier: modifier,
          name: name,
          distance: (m['distance'] as num).toDouble(),
          duration: (m['duration'] as num).toDouble(),
          location: LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
          instruction: _instruction(type, modifier, name, exit, (man['bearing_after'] as num?)?.toDouble()),
          exit: exit,
        ));
      }
    }
    return RoutePlan(
      points: coords,
      distanceMeters: (r['distance'] as num).toDouble(),
      durationSeconds: (r['duration'] as num).toDouble(),
      steps: steps,
      legs: [
        for (final leg in (r['legs'] as List))
          RouteLeg((((leg as Map)['distance']) as num).toDouble(), ((leg['duration']) as num).toDouble()),
      ],
    );
  }

  /// Driving distance/time from [from] to each destination. Entries are null
  /// when a destination can't be reached by road.
  Future<List<DriveLeg?>> table(LatLng from, List<LatLng> to) async {
    final result = <DriveLeg?>[];
    const chunk = 90;
    for (var i = 0; i < to.length; i += chunk) {
      final part = to.sublist(i, i + chunk > to.length ? to.length : i + chunk);
      final coords = [_c(from), ...part.map(_c)].join(';');
      final uris = AppConfig.osrmEndpoints
          .map((b) => Uri.parse('$b/table/v1/driving/$coords?sources=0&annotations=distance,duration'))
          .toList();
      final json = await getJsonWithFallback(uris, timeout: const Duration(seconds: 20));
      if (json['code'] != 'Ok') throw NetworkException('Routing server error');
      final d = ((json['distances'] as List).first as List);
      final t = ((json['durations'] as List).first as List);
      for (var j = 1; j < d.length; j++) {
        final dm = d[j] as num?, ts = t[j] as num?;
        result.add(dm == null || ts == null ? null : DriveLeg(dm.toDouble(), ts.toDouble()));
      }
    }
    return result;
  }

  String _streetName(Map<String, dynamic> step) {
    final name = (step['name'] as String?)?.trim() ?? '';
    final ref = (step['ref'] as String?)?.trim() ?? '';
    if (name.isNotEmpty && ref.isNotEmpty) return '$name ($ref)';
    return name.isNotEmpty ? name : ref;
  }

  String _instruction(String type, String? mod, String name, int? exit, double? bearingAfter) {
    final onto = name.isEmpty ? '' : ' onto $name';
    final dir = switch (mod) {
      'uturn' => 'Make a U-turn',
      'sharp right' => 'Turn sharp right',
      'right' => 'Turn right',
      'slight right' => 'Bear right',
      'straight' => 'Continue straight',
      'slight left' => 'Bear left',
      'left' => 'Turn left',
      'sharp left' => 'Turn sharp left',
      _ => 'Continue',
    };
    switch (type) {
      case 'depart':
        final heading = bearingAfter == null ? '' : ' ${_compass(bearingAfter)}';
        return name.isEmpty ? 'Head$heading' : 'Head$heading on $name';
      case 'arrive':
        return 'Arrive at the charger';
      case 'turn':
      case 'end of road':
        return '$dir$onto';
      case 'new name':
      case 'continue':
        return mod == 'uturn' ? 'Make a U-turn$onto' : 'Continue$onto';
      case 'merge':
        return 'Merge${mod != null && mod.contains('left') ? ' left' : mod != null && mod.contains('right') ? ' right' : ''}$onto';
      case 'on ramp':
        return 'Take the ramp${mod != null && mod.contains('left') ? ' on the left' : mod != null && mod.contains('right') ? ' on the right' : ''}$onto';
      case 'off ramp':
        return 'Take the exit${mod != null && mod.contains('left') ? ' on the left' : mod != null && mod.contains('right') ? ' on the right' : ''}$onto';
      case 'fork':
        return 'Keep ${mod != null && mod.contains('left') ? 'left' : 'right'}$onto';
      case 'roundabout':
      case 'rotary':
      case 'roundabout turn':
        return exit != null ? 'At the roundabout, take exit $exit$onto' : 'Enter the roundabout$onto';
      case 'exit roundabout':
      case 'exit rotary':
        return 'Exit the roundabout$onto';
      default:
        return '$dir$onto';
    }
  }

  String _compass(double b) {
    const names = ['north', 'northeast', 'east', 'southeast', 'south', 'southwest', 'west', 'northwest'];
    return names[((b + 22.5) % 360 ~/ 45)];
  }
}
