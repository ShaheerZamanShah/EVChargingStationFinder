import 'package:latlong2/latlong.dart';
import 'geo.dart';

/// Network endpoints and keys. Everything works with no key at all; optional
/// keys can be passed at build time, e.g.
///   flutter run --dart-define=OCM_API_KEY=your_open_charge_map_key
abstract final class AppConfig {
  static const appName = 'Volt';
  static const packageName = 'com.volt.volt_ev';
  static const userAgent = 'VoltEV/1.0 (Flutter; $packageName)';

  /// Open Charge Map key (free at openchargemap.org). When set, Open Charge
  /// Map is asked alongside OpenStreetMap: it fills in stations OSM lacks and
  /// adds live operational status, and it keeps the map populated if every
  /// Overpass server is down.
  static const ocmApiKey = String.fromEnvironment('OCM_API_KEY');
  static bool get hasOcm => ocmApiKey.isNotEmpty;

  /// Firebase project for shared community chargers (see README).
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static bool get hasFirebase => firebaseProjectId.isNotEmpty && firebaseApiKey.isNotEmpty;

  /// Self-hosted / commercial OSRM server, if you have one.
  static const customOsrm = String.fromEnvironment('OSRM_URL');

  /// Volt's own Overpass server (deploy/overpass, hosted on Railway), e.g.
  /// https://volt-overpass.up.railway.app/api/interpreter. It is the main
  /// charger source inside [ownOverpassArea]; the public servers below are
  /// only used when it is down, or outside the area it holds data for.
  static const customOverpass = String.fromEnvironment('OVERPASS_URL');

  /// The map data loaded on our own server: Geofabrik's Pakistan extract.
  /// The box is a little larger than Pakistan, so the app also asks the
  /// public servers whenever our server finds nothing (see ChargerService).
  static const ownOverpassArea = GeoBounds(23.5, 60.5, 37.2, 78.0);

  /// Public servers are tried in order; a busy one answers 429/502 quickly.
  static const publicOverpassEndpoints = [
        'https://overpass-api.de/api/interpreter',
        'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
        'https://overpass.private.coffee/api/interpreter',
        'https://overpass.kumi.systems/api/interpreter',
      ];

  static List<String> get osrmEndpoints => [
        if (customOsrm.isNotEmpty) customOsrm,
        'https://router.project-osrm.org',
        'https://routing.openstreetmap.de/routed-car',
      ];

  static const photonEndpoint = 'https://photon.komoot.io/api/';

  /// Used only until the device location is known.
  static const fallbackCenter = LatLng(51.5072, -0.1276);

  /// Range slider bounds (km).
  static const minRangeKm = 5.0;
  static const maxRangeKm = 600.0;
  static const reserveFraction = 0.10;
}
