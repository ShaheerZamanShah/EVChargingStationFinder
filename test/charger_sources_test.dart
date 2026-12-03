import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:volt_ev/core/config.dart';
import 'package:volt_ev/models/charger.dart';
import 'package:volt_ev/services/charger_service.dart';

void main() {
  const osmStation = Charger(id: 'osm-node-1', name: 'PSO F-8', position: LatLng(33.7100, 73.0400), source: 'OpenStreetMap');
  // ~30 m from the OSM station: the same place, listed in both databases.
  const ocmSame = Charger(
    id: 'ocm-10',
    name: 'PSO Islamabad F8',
    position: LatLng(33.7102, 73.0402),
    status: ChargerStatus.operational,
    source: 'Open Charge Map',
  );
  // ~2 km away: a station only Open Charge Map knows.
  const ocmOnly = Charger(id: 'ocm-11', name: 'Mall charger', position: LatLng(33.7280, 73.0450), source: 'Open Charge Map');

  test('OCM fills in stations OSM lacks and lends live status to shared ones', () {
    final merged = mergeOpenData([osmStation], [ocmSame, ocmOnly]);
    expect(merged.map((c) => c.id), ['osm-node-1', 'ocm-11']);
    expect(merged.first.name, 'PSO F-8'); // OSM stays the main record
    expect(merged.first.status, ChargerStatus.operational);
  });

  test('a known OSM status is not overwritten', () {
    final offline = osmStation.copyWith(status: ChargerStatus.offline);
    final merged = mergeOpenData([offline], [ocmSame]);
    expect(merged.single.status, ChargerStatus.offline);
  });

  test('own Overpass area covers Pakistan but not Europe', () {
    const area = AppConfig.ownOverpassArea;
    for (final city in const [LatLng(33.68, 73.05), LatLng(24.86, 67.01), LatLng(31.55, 74.34), LatLng(35.92, 74.31)]) {
      expect(area.contains(city), isTrue, reason: '$city');
    }
    expect(area.contains(const LatLng(51.51, -0.13)), isFalse);
  });
}
