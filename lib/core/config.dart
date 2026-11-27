import 'package:latlong2/latlong.dart';

/// Network endpoints and keys. Everything works with no key at all; optional
/// keys can be passed at build time, e.g.
///   flutter run --dart-define=OCM_API_KEY=your_open_charge_map_key
abstract final class AppConfig {
  static const appName = 'Volt';
  static const packageName = 'com.volt.volt_ev';
  static const userAgent = 'VoltEV/1.0 (Flutter; $packageName)';

  /// Open Charge Map key (free at openchargemap.org). When set, charger data
  /// comes from Open Charge Map (adds live operational status); otherwise
  /// from OpenStreetMap via Overpass.
  static const ocmApiKey = String.fromEnvironment('OCM_API_KEY');
  static bool get hasOcm => ocmApiKey.isNotEmpty;

  /// Firebase project for shared community chargers (see README).
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static bool get hasFirebase => firebaseProjectId.isNotEmpty && firebaseApiKey.isNotEmpty;

  /// Self-hosted / commercial OSRM server, if you have one.
  static const customOsrm = String.fromEnvironment('OSRM_URL');

  /// Self-hosted / commercial Overpass server, if you have one.
  static const customOverpass = String.fromEnvironment('OVERPASS_URL');

  /// Public servers are tried in order; a busy one answers 429/502 quickly.
  static List<String> get overpassEndpoints => [
        if (customOverpass.isNotEmpty) customOverpass,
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
