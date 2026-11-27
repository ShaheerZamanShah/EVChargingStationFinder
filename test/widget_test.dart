import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:volt_ev/core/format.dart';
import 'package:volt_ev/core/geo.dart';
import 'package:volt_ev/models/charger.dart';
import 'package:volt_ev/models/route_plan.dart';

void main() {
  group('format', () {
    test('distance', () {
      expect(Fmt.distance(352), '350 m');
      expect(Fmt.distance(4120), '4.1 km');
      expect(Fmt.distance(128400), '128 km');
      expect(Fmt.distance(1609.344 * 2.5, miles: true), '2.5 mi');
    });
    test('duration', () {
      expect(Fmt.duration(20), '<1 min');
      expect(Fmt.duration(8 * 60), '8 min');
      expect(Fmt.duration(95 * 60), '1 h 35 min');
    });
  });

  group('geo', () {
    test('haversine London–Paris ≈ 344 km', () {
      final d = haversine(const LatLng(51.5072, -0.1276), const LatLng(48.8566, 2.3522));
      expect(d / 1000, closeTo(344, 3));
    });

    test('snap to polyline gives distance along and offset', () {
      final pts = [const LatLng(0, 0), const LatLng(0, 0.01), const LatLng(0, 0.02)];
      final cum = cumulativeDistances(pts);
      final s = snapToPolyline(pts, cum, const LatLng(0.0005, 0.015));
      expect(s.segment, 1);
      expect(s.alongMeters, closeTo(cum.last * 0.75, 5));
      expect(s.offsetMeters, closeTo(55.6, 2));
    });

    test('offsetPoint round trips with bearing/haversine', () {
      const a = LatLng(40, -74);
      final b = offsetPoint(a, 1000, 45);
      expect(haversine(a, b), closeTo(1000, 1));
      expect(bearing(a, b), closeTo(45, 0.5));
    });
  });

  group('models', () {
    const fastCcs = Charger(
      id: 'a',
      name: 'Hub',
      position: LatLng(0, 0),
      connectors: [Connector(type: PlugType.ccs, title: 'CCS', powerKw: 150, quantity: 4)],
    );
    const slow = Charger(
      id: 'b',
      name: 'Library',
      position: LatLng(0, 0),
      openingHours: '24/7',
      connectors: [Connector(type: PlugType.type2, title: 'Type 2', powerKw: 22, quantity: 2)],
    );

    test('filters', () {
      expect(const ChargerFilter(fastOnly: true).matches(fastCcs), isTrue);
      expect(const ChargerFilter(fastOnly: true).matches(slow), isFalse);
      expect(const ChargerFilter(plugs: {PlugType.type2}).matches(slow), isTrue);
      expect(const ChargerFilter(open247: true).matches(fastCcs), isFalse);
    });

    test('json round trip', () {
      final back = Charger.fromJson(fastCcs.toJson());
      expect(back.id, 'a');
      expect(back.maxPowerKw, 150);
      expect(back.plugTypes, {PlugType.ccs});
      expect(back.totalPoints, 4);
    });

    test('route plan step starts are monotonic', () {
      final pts = [const LatLng(0, 0), const LatLng(0, 0.01), const LatLng(0.01, 0.01)];
      final plan = RoutePlan(points: pts, distanceMeters: 2300, durationSeconds: 200, steps: [
        const RouteStep(type: 'depart', modifier: null, name: 'A', distance: 1100, duration: 100, location: LatLng(0, 0), instruction: 'Head east'),
        const RouteStep(type: 'turn', modifier: 'left', name: 'B', distance: 1100, duration: 100, location: LatLng(0, 0.01), instruction: 'Turn left onto B'),
        const RouteStep(type: 'arrive', modifier: null, name: '', distance: 0, duration: 0, location: LatLng(0.01, 0.01), instruction: 'Arrive'),
      ]);
      expect(plan.stepStarts[0], 0);
      expect(plan.stepStarts[1], greaterThan(plan.stepStarts[0]));
      expect(plan.stepStarts[2], closeTo(plan.geometryLength, 1));
    });
  });
}
