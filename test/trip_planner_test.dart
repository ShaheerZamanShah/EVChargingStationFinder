import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:volt_ev/core/geo.dart';
import 'package:volt_ev/models/charger.dart';
import 'package:volt_ev/models/route_plan.dart';
import 'package:volt_ev/models/trip.dart';
import 'package:volt_ev/services/routing_service.dart';
import 'package:volt_ev/services/trip_planner.dart';

/// Straight-line "roads" at 80 km/h so the planner can be tested offline.
class FakeRouting extends RoutingService {
  @override
  Future<RoutePlan> routeVia(List<LatLng> points, {double? heading}) async {
    final pts = <LatLng>[];
    final legs = <RouteLeg>[];
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1];
      for (var k = 0; k <= 50; k++) {
        final t = k / 50;
        pts.add(LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t));
      }
      final d = haversine(a, b);
      legs.add(RouteLeg(d, d / 22.2));
    }
    final total = legs.fold<double>(0, (s, l) => s + l.distanceMeters);
    return RoutePlan(points: pts, distanceMeters: total, durationSeconds: total / 22.2, steps: const [], legs: legs);
  }
}

Charger dc(String id, LatLng p, {double kw = 60}) => Charger(
      id: id,
      name: id,
      position: p,
      connectors: [Connector(type: PlugType.ccs, title: 'CCS2', powerKw: kw, isDc: true)],
    );

void main() {
  // Islamabad -> Lahore is ~270 km in a straight line.
  const isb = LatLng(33.6844, 73.0479);
  const lhr = LatLng(31.5204, 74.3587);
  LatLng along(double f) => LatLng(isb.latitude + (lhr.latitude - isb.latitude) * f, isb.longitude + (lhr.longitude - isb.longitude) * f);

  final planner = TripPlanner(FakeRouting());
  TripRequest req(double start, double full, {bool reserve = true}) => TripRequest(
        origin: isb,
        originName: 'Islamabad',
        destination: lhr,
        destinationName: 'Lahore',
        startRangeKm: start,
        fullRangeKm: full,
        reserve: reserve,
      );

  test('no stop when the range covers the trip', () async {
    final plan = await planner.plan(req(400, 400), [dc('mid', along(0.5))]);
    expect(plan.stops, isEmpty);
    expect(plan.arrivalRangeKm, greaterThan(100));
    expect(plan.warning, isNull);
  });

  test('one stop, choosing the charger with the least detour that can finish the trip', () async {
    final chargers = [
      dc('early', along(0.2)),
      dc('mid-onroute', along(0.55)),
      dc('mid-offroute', offsetPoint(along(0.6), 12000, 90)), // 12 km off the road
    ];
    final plan = await planner.plan(req(200, 300), chargers);
    expect(plan.warning, isNull);
    expect(plan.stops.map((s) => s.charger.id), ['mid-onroute']);
    expect(plan.stops.first.arriveRangeKm, greaterThan(0));
    expect(plan.arrivalRangeKm, greaterThan(300 * 0.1 - 1));
    expect(plan.stops.first.chargeMinutes, greaterThan(0));
  });

  test('multiple stops on a short range, never running out', () async {
    final chargers = [for (var i = 1; i < 10; i++) dc('c$i', along(i / 10))];
    final plan = await planner.plan(req(90, 120), chargers);
    expect(plan.warning, isNull);
    expect(plan.stops.length, greaterThanOrEqualTo(2));
    for (final s in plan.stops) {
      expect(s.arriveRangeKm, greaterThanOrEqualTo(0));
    }
    expect(plan.arrivalRangeKm, greaterThanOrEqualTo(0));
    // Stops are in driving order.
    final ids = plan.stops.map((s) => int.parse(s.charger.id.substring(1))).toList();
    expect(ids, [...ids]..sort());
  });

  test('prefers a fast charger with a small detour over a slow one on the road', () async {
    final slow = Charger(
      id: 'slow-onroute',
      name: 'slow',
      position: along(0.5),
      connectors: const [Connector(type: PlugType.type2, title: 'Type 2', powerKw: 22, isDc: false)],
    );
    final plan = await planner.plan(req(200, 300), [slow, dc('fast-near', offsetPoint(along(0.55), 1500, 90), kw: 120)]);
    expect(plan.stops.map((s) => s.charger.id), ['fast-near']);
    // Only charges what's needed for the rest of the trip, not to 80%.
    expect(plan.stops.first.departRangeKm, lessThan(300 * 0.8));
    expect(plan.arrivalRangeKm, greaterThanOrEqualTo(300 * 0.1));
  });

  test('never picks a home charger as a trip stop', () async {
    final home = dc('home-onroute', along(0.5), kw: 120).copyWith(home: true);
    final plan = await planner.plan(req(200, 300), [home, dc('public', along(0.45))]);
    expect(plan.stops.map((s) => s.charger.id), ['public']);
  });

  test('warns when no charger is reachable', () async {
    final plan = await planner.plan(req(40, 300), [dc('far', along(0.8))]);
    expect(plan.warning, isNotNull);
  });
}
