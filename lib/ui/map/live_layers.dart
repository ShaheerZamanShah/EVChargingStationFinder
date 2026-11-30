import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../models/route_plan.dart';
import '../../state/app_state.dart';
import 'map_layers.dart';

// Each layer listens only to the slice of state it draws, so a GPS fix
// doesn't rebuild charger pins and a list change doesn't rebuild the route.

bool _rangeMode(AppState s) => s.mode == AppMode.range || (s.mode == AppMode.detail && s.rangeResults.isNotEmpty);

class RangeCircleLayer extends StatelessWidget {
  const RangeCircleLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (user, show, km) = context.select((AppState s) => (s.user, s.mode == AppMode.range && s.rangeError == null, s.usableRangeKm));
    if (user == null || !show) return const SizedBox.shrink();
    return CircleLayer(circles: [
      CircleMarker(
        point: user,
        radius: km * 1000,
        useRadiusInMeter: true,
        color: VoltColors.volt.withValues(alpha: 0.05),
        borderColor: VoltColors.volt.withValues(alpha: 0.65),
        borderStrokeWidth: 2,
      ),
    ]);
  }
}

/// Unreachable chargers as small grey dots while range results are shown.
class UnreachableDotsLayer extends StatelessWidget {
  const UnreachableDotsLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (show, version, results) = context.select((AppState s) => (_rangeMode(s), s.chargersVersion, s.rangeResults));
    if (!show) return const SizedBox.shrink();
    final ids = {for (final r in results) r.charger.id};
    final s = context.read<AppState>();
    final dots = <CircleMarker>[
      for (final c in s.visibleChargers.take(800))
        if (!ids.contains(c.id))
          CircleMarker(point: c.position, radius: 4, color: VoltColors.grey.withValues(alpha: 0.7), borderColor: VoltColors.bg, borderStrokeWidth: 1),
    ];
    return CircleLayer(key: ValueKey(version), circles: dots);
  }
}

class AccuracyLayer extends StatelessWidget {
  const AccuracyLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (user, acc, nav) = context.select((AppState s) => (s.user, (s.accuracy / 5).round() * 5.0, s.mode == AppMode.navigating));
    if (user == null || nav || acc <= 15 || acc >= 400) return const SizedBox.shrink();
    return CircleLayer(circles: [
      CircleMarker(
        point: user,
        radius: acc,
        useRadiusInMeter: true,
        color: VoltColors.blue.withValues(alpha: 0.08),
        borderColor: VoltColors.blue.withValues(alpha: 0.3),
        borderStrokeWidth: 1,
      ),
    ]);
  }
}

class RouteLayer extends StatelessWidget {
  const RouteLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (route, progress, mode) = context.select((AppState s) => (s.route, s.progress, s.mode));
    final nav = mode == AppMode.navigating;
    if (route == null || route.points.length < 2 || !(mode == AppMode.detail || nav || mode == AppMode.trip)) return const SizedBox.shrink();
    return PolylineLayer(polylines: [
      Polyline(
        points: _remaining(route, nav ? progress : null),
        strokeWidth: nav ? 9 : 7,
        color: VoltColors.volt,
        borderStrokeWidth: nav ? 5 : 4,
        borderColor: VoltColors.volt.withValues(alpha: 0.22),
        strokeCap: StrokeCap.round,
        strokeJoin: StrokeJoin.round,
      ),
    ]);
  }

  static List<LatLng> _remaining(RoutePlan r, RouteProgress? p) {
    if (p == null) return r.points;
    return [p.snappedPoint, ...r.points.sublist(math.min(p.snapSegment + 1, r.points.length))];
  }
}

class ChargersLayer extends StatelessWidget {
  const ChargersLayer({super.key, required this.cache, required this.onTap, required this.onCluster});

  final ClusterCache cache;
  final ValueChanged<Charger> onTap;
  final ValueChanged<LatLngBounds> onCluster;

  @override
  Widget build(BuildContext context) {
    final (range, version, selected, results) =
        context.select((AppState s) => (_rangeMode(s), s.chargersVersion, s.selected, s.rangeResults));
    if (range) return RangeMarkersLayer(results: results, selectedId: selected?.id, onTap: onTap);
    if (context.select((AppState s) => s.mode == AppMode.trip || (s.mode == AppMode.navigating && s.tripNav))) {
      // Keep the planned route and its stops readable: other chargers become
      // small dots.
      final s = context.read<AppState>();
      return CircleLayer(circles: [
        for (final c in s.visibleChargers.take(1500))
          CircleMarker(point: c.position, radius: 3.5, color: VoltColors.volt.withValues(alpha: 0.45), borderColor: VoltColors.bg, borderStrokeWidth: 1),
      ]);
    }
    final s = context.read<AppState>();
    final list = s.visibleChargers;
    final chargers = selected != null && !s.filter.matches(selected) ? [...list, selected] : list;
    return ChargerMarkersLayer(
      chargers: chargers,
      version: version,
      cache: cache,
      selectedId: selected?.id,
      onTap: onTap,
      onCluster: onCluster,
    );
  }
}

class UserLayer extends StatelessWidget {
  const UserLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (user, heading, nav) = context.select((AppState s) => (s.user, s.heading.roundToDouble(), s.mode == AppMode.navigating));
    if (user == null) return const SizedBox.shrink();
    return MarkerLayer(markers: [
      Marker(point: user, width: 80, height: 80, child: UserPuck(heading: heading, navigating: nav)),
    ]);
  }
}
