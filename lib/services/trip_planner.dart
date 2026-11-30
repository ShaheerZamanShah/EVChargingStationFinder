import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../models/charger.dart';
import '../models/route_plan.dart';
import '../models/trip.dart';
import 'routing_service.dart';

/// Plans a drive from A to B on the user's range, adding charging stops on
/// (or very close to) the fastest route only when they're needed.
///
/// 1. Route A → B. If it fits in the usable range, no stop is needed.
/// 2. Otherwise find chargers within a corridor around the route and where
///    along it they sit.
/// 3. Choose stops greedily: if B can be reached after charging at a
///    reachable charger, pick the reachable one with the smallest detour
///    (preferring fast DC); otherwise drive as far as the range allows and
///    pick the furthest reachable charger, then repeat with the charged range.
/// 4. Route A → stops → B for real distances and recompute ranges per leg.
class TripPlanner {
  TripPlanner(this._routing);

  final RoutingService _routing;

  /// Charge to 80 % at DC fast chargers (fast and kind to batteries); AC
  /// stops are assumed to charge to 100 %.
  static const dcChargeTarget = 0.8;
  static const kwhPerKm = 0.17; // typical compact EV
  static const maxStops = 8;

  /// Extra range kept on top of the reserve when charging only "enough".
  static const finalBufferKm = 15.0;

  /// Average speed assumed for detours off the main route.
  static const detourKmh = 45.0;

  Future<TripPlan> plan(TripRequest req, Iterable<Charger> knownChargers) async {
    final reserveKm = req.reserve ? req.fullRangeKm * 0.10 : 0.0;
    final direct = await _routing.route(req.origin, req.destination);
    final totalKm = direct.distanceMeters / 1000;

    if (totalKm <= req.startRangeKm - reserveKm) {
      return TripPlan(
        request: req,
        route: direct,
        directMeters: direct.distanceMeters,
        stops: const [],
        finalLegMeters: direct.distanceMeters,
        finalLegSeconds: direct.durationSeconds,
        arrivalRangeKm: req.startRangeKm - totalKm,
      );
    }

    final candidates = _corridor(direct, knownChargers);
    final avgKmh = math.max(25.0, totalKm / math.max(direct.durationSeconds / 3600, 0.1));
    final (path, reachedEnd) = _optimise(req, candidates, totalKm, reserveKm, avgKmh);
    String? warning;
    if (!reachedEnd) {
      warning = path.isEmpty
          ? 'No charger is reachable on your current range along this route.'
          : 'There\'s a gap with no charger in reach after ${path.last.charger.name}.';
    }

    final chosen = path;
    final waypoints = [req.origin, ...chosen.map((c) => c.charger.position), req.destination];
    final full = chosen.isEmpty ? direct : await _routing.routeVia(waypoints);
    final legs = full.legs.length == waypoints.length - 1
        ? full.legs
        : [RouteLeg(full.distanceMeters, full.durationSeconds)];

    // Real ranges, leg by leg: charge only what the next leg needs (plus the
    // reserve and a small buffer), never above the charger's target.
    final stops = <TripStop>[];
    var range = req.startRangeKm;
    for (var i = 0; i < chosen.length; i++) {
      final leg = i < legs.length ? legs[i] : legs.last;
      final arrive = range - leg.distanceMeters / 1000;
      final c = chosen[i].charger;
      final cap = _cap(c, req);
      final next = (i + 1 < legs.length ? legs[i + 1] : legs.last).distanceMeters / 1000;
      final depart = math.max(arrive, math.min(cap, next + reserveKm + finalBufferKm));
      stops.add(TripStop(
        charger: c,
        arriveRangeKm: arrive,
        departRangeKm: depart,
        legMeters: leg.distanceMeters,
        legSeconds: leg.durationSeconds,
        chargeMinutes: _chargeMinutes(c, math.max(0, depart - math.max(arrive, 0))),
        detourKm: chosen[i].detourKm,
      ));
      if (arrive < 0 && warning == null) warning = 'You may not reach ${c.name} on the range you entered.';
      range = depart;
    }
    final last = legs.length > chosen.length ? legs[chosen.length] : legs.last;
    final arrival = range - last.distanceMeters / 1000;
    if (arrival < 0 && warning == null) warning = 'You may run out of range before your destination.';
    return TripPlan(
      request: req,
      route: full,
      directMeters: direct.distanceMeters,
      stops: stops,
      finalLegMeters: last.distanceMeters,
      finalLegSeconds: last.durationSeconds,
      arrivalRangeKm: arrival,
      warning: warning,
    );
  }

  /// Highest range we plan to charge to at [c].
  static double _cap(Charger c, TripRequest req) => c.hasDc ? req.fullRangeKm * dcChargeTarget : req.fullRangeKm;

  /// Minutes lost to each stop beyond charging (pulling in, plugging, paying).
  static const stopOverheadMin = 6.0;

  /// Finds the sequence of chargers that gets to the destination soonest.
  ///
  /// Chargers lie along the route (a DAG: you only move forward), so this is
  /// a shortest-path DP over them. Cost = driving time (incl. detours) +
  /// charging time + per-stop overhead. Policy: at each stop charge just
  /// enough for the next leg plus the reserve, capped at the charger's target
  /// (80 % DC / 100 % AC). Arrival at a stop is then the reserve, except for
  /// the first stop, which depends on the starting range — hence two states
  /// per charger (reached straight from the start, or from another charger).
  (List<_Cand>, bool) _optimise(TripRequest req, List<_Cand> cands, double totalKm, double reserveKm, double avgKmh) {
    final n = cands.length;
    // Node 0 = start, 1..n = chargers, n+1 = destination.
    double along(int i) => i == 0 ? 0 : (i == n + 1 ? totalKm : cands[i - 1].alongKm);
    double half(int i) => (i == 0 || i == n + 1) ? 0 : cands[i - 1].detourKm / 2;
    double dist(int i, int j) => (along(j) - along(i)).abs() + half(i) + half(j);

    const inf = double.infinity;
    // cost[s][i]: s = 0 reached from start, s = 1 reached from a charger.
    final cost = [List.filled(n + 2, inf), List.filled(n + 2, inf)];
    final arr = [List.filled(n + 2, 0.0), List.filled(n + 2, 0.0)];
    final prev = [List<(int, int)?>.filled(n + 2, null), List<(int, int)?>.filled(n + 2, null)];

    // From the start (no charging there).
    for (var j = 1; j <= n + 1; j++) {
      final d = dist(0, j);
      if (d <= req.startRangeKm - reserveKm) {
        cost[0][j] = d / avgKmh * 60;
        arr[0][j] = req.startRangeKm - d;
        prev[0][j] = (0, -1);
      }
    }
    // Forward over chargers in order along the route.
    for (var i = 1; i <= n; i++) {
      final c = cands[i - 1].charger;
      final cap = _cap(c, req);
      for (var s = 0; s < 2; s++) {
        final ci = cost[s][i];
        if (ci == inf) continue;
        for (var j = i + 1; j <= n + 1; j++) {
          if (along(j) < along(i)) continue;
          final d = dist(i, j);
          final need = d + reserveKm;
          if (along(j) - along(i) > cap) break; // everything further is out of reach
          if (need > cap) continue;
          final add = math.max(0.0, need - arr[s][i]);
          final t = ci + d / avgKmh * 60 + _rawChargeMinutes(c, add) + stopOverheadMin;
          if (t < cost[1][j]) {
            cost[1][j] = t;
            arr[1][j] = reserveKm;
            prev[1][j] = (i, s);
          }
        }
      }
    }

    // Reconstruct; if the destination can't be reached, show how far we get.
    var end = n + 1;
    var endState = cost[0][end] <= cost[1][end] ? 0 : 1;
    var reached = cost[endState][end] < inf;
    if (!reached) {
      end = -1;
      for (var i = n; i >= 1; i--) {
        if (cost[0][i] < inf || cost[1][i] < inf) {
          end = i;
          endState = cost[0][i] <= cost[1][i] ? 0 : 1;
          break;
        }
      }
      if (end == -1) return (const <_Cand>[], false);
    }
    final out = <_Cand>[];
    var node = end, state = endState;
    if (node != n + 1) out.add(cands[node - 1]);
    while (true) {
      final p = prev[state][node];
      if (p == null || p.$1 == 0) break;
      out.add(cands[p.$1 - 1]);
      node = p.$1;
      state = p.$2;
    }
    return (out.reversed.take(maxStops).toList(), reached);
  }

  /// Minutes to add [km] of range at this charger (rounded up to 5 min).
  static double _chargeMinutes(Charger c, double km) => (_rawChargeMinutes(c, km) / 5).ceil() * 5.0;

  static double _rawChargeMinutes(Charger c, double km) {
    final kw = (c.maxPowerKw ?? (c.hasDc ? 50 : 11)).clamp(3.0, 150.0);
    final effective = kw * (c.hasDc ? 0.75 : 0.9); // charging tapers
    return km * kwhPerKm / effective * 60;
  }

  /// Chargers near the route, with their position along it.
  List<_Cand> _corridor(RoutePlan r, Iterable<Charger> all) {
    // Thin the polyline to ~every 250 m: plenty for corridor checks.
    final pts = <LatLng>[r.points.first];
    for (var i = 1; i < r.points.length; i++) {
      if (haversine(pts.last, r.points[i]) >= 250 || i == r.points.length - 1) pts.add(r.points[i]);
    }
    final cum = cumulativeDistances(pts);
    var south = 90.0, north = -90.0, west = 180.0, east = -180.0;
    for (final p in pts) {
      south = math.min(south, p.latitude);
      north = math.max(north, p.latitude);
      west = math.min(west, p.longitude);
      east = math.max(east, p.longitude);
    }
    const pad = 0.25; // ~25 km
    List<_Cand> within(double maxKm) {
      final out = <_Cand>[];
      for (final c in all) {
        // Home chargers need the host's say-so, so they're never auto-picked.
        if (c.isPending || c.home || c.status == ChargerStatus.offline) continue;
        final p = c.position;
        if (p.latitude < south - pad || p.latitude > north + pad || p.longitude < west - pad || p.longitude > east + pad) continue;
        final snap = snapToPolyline(pts, cum, p);
        final offKm = snap.offsetMeters / 1000;
        if (offKm > maxKm) continue;
        out.add(_Cand(c, snap.alongMeters / 1000 * (r.distanceMeters / math.max(cum.last, 1)), offKm * 2 * 1.3));
      }
      return out;
    }

    var list = within(6);
    if (list.length < 3) list = within(20);
    list.sort((a, b) => a.alongKm.compareTo(b.alongKm));
    return list;
  }
}

class _Cand {
  _Cand(this.charger, this.alongKm, this.detourKm);

  final Charger charger;
  final double alongKm;

  /// Estimated extra km to leave the route, charge, and rejoin it.
  final double detourKm;

  double get _slowPenalty => charger.isFast ? 0 : (charger.hasDc ? 4 : 12);

  double get finishScore => detourKm + _slowPenalty;

  /// Prefer progress, penalise detours (each detour km costs ~3 km of progress).
  double get progressScore => alongKm - detourKm * 3 - _slowPenalty;
}
