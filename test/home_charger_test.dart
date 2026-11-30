import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:volt_ev/models/charger.dart';

void main() {
  const host = Charger(
    id: 'h1',
    name: 'Allah Nawaz EV Charger',
    position: LatLng(28.64, 70.65),
    address: 'House 761, Defence VIP Block, Vehari',
    city: 'Vehari',
    home: true,
    connectors: [Connector(type: PlugType.type2, title: 'Type 2', powerKw: 7)],
  );
  const pub = Charger(id: 'p1', name: 'PSO Sambrial', position: LatLng(32.47, 74.35), address: '12 GT Road, Sambrial', city: 'Sambrial');

  test('home chargers hide the host name and house number', () {
    expect(host.displayName, 'Home charger · Vehari');
    expect(host.displayAddress, 'Residential area, Vehari');
    // Public chargers are untouched.
    expect(pub.displayName, 'PSO Sambrial');
    expect(pub.displayAddress, '12 GT Road, Sambrial');
  });

  test('home flag survives JSON round trip and copyWith', () {
    final back = Charger.fromJson(host.toJson());
    expect(back.home, isTrue);
    expect(back.copyWith(origin: ChargerOrigin.community).home, isTrue);
    expect(Charger.fromJson(pub.toJson()).home, isFalse);
    expect(pub.toJson().containsKey('home'), isFalse);
  });

  test('show-home preference filters home chargers only', () {
    const hide = ChargerFilter(showHome: false);
    expect(hide.matches(host), isFalse);
    expect(hide.matches(pub), isTrue);
    expect(const ChargerFilter().matches(host), isTrue);
    // Clearing quick filters keeps the preference.
    expect(const ChargerFilter(fastOnly: true, showHome: false).cleared().showHome, isFalse);
  });
}
