import 'package:latlong2/latlong.dart';

import '../core/config.dart';
import '../models/place.dart';
import 'http_util.dart';

/// Place search via Photon (OpenStreetMap data, no key required).
class GeocodingService {
  Future<List<Place>> search(String query, {LatLng? near}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final params = <String, String>{'q': q, 'limit': '8', 'lang': 'en'};
    if (near != null) {
      params['lat'] = near.latitude.toStringAsFixed(4);
      params['lon'] = near.longitude.toStringAsFixed(4);
    }
    final uri = Uri.parse(AppConfig.photonEndpoint).replace(queryParameters: params);
    final json = await getJsonWithFallback([uri], timeout: const Duration(seconds: 10));
    final out = <Place>[];
    for (final f in (json['features'] as List? ?? const [])) {
      final m = (f as Map).cast<String, dynamic>();
      final c = ((m['geometry'] as Map)['coordinates'] as List);
      final p = (m['properties'] as Map).cast<String, dynamic>();
      final street = [p['street'], p['housenumber']].whereType<String>().join(' ');
      final name = (p['name'] as String?) ?? (street.isNotEmpty ? street : null);
      if (name == null) continue;
      final sub = <String>[
        if (p['name'] != null && street.isNotEmpty) street,
        if (p['city'] != null && p['city'] != name) p['city'] as String,
        if (p['state'] != null && p['state'] != p['city']) p['state'] as String,
        if (p['country'] != null) p['country'] as String,
      ].join(', ');
      out.add(Place(
        name: name,
        subtitle: sub,
        position: LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        kind: p['osm_value'] as String?,
      ));
    }
    return out;
  }

  /// Best-effort street address and city for a point (used when adding a
  /// charger). Searches up to 5 km so rural pins still resolve.
  Future<({String? address, String? city})> reverse(LatLng p) async {
    final uri = Uri.parse('https://photon.komoot.io/reverse').replace(queryParameters: {
      'lat': p.latitude.toStringAsFixed(6),
      'lon': p.longitude.toStringAsFixed(6),
      'lang': 'en',
      'limit': '1',
      'radius': '5',
    });
    final json = await getJsonWithFallback([uri], timeout: const Duration(seconds: 8));
    final f = (json['features'] as List?)?.firstOrNull as Map?;
    if (f == null) return (address: null, city: null);
    final pr = (f['properties'] as Map).cast<String, dynamic>();
    final street = [pr['street'], pr['housenumber']].whereType<String>().join(' ');
    final city = (pr['city'] ?? pr['county'] ?? pr['state']) as String?;
    final parts = <String>[
      if (pr['name'] != null && pr['name'] != street && pr['name'] != city && !RegExp(r'^\d+$').hasMatch(pr['name'] as String)) pr['name'] as String,
      if (street.isNotEmpty) street,
      if (pr['district'] != null) pr['district'] as String,
      ?city,
    ];
    return (address: parts.isEmpty ? null : parts.join(', '), city: city);
  }
}