import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../core/config.dart';
import '../core/geo.dart';
import '../models/charger.dart';
import 'http_util.dart';

/// Loads charging stations from OpenStreetMap through the Overpass API:
/// Volt's own server first (inside Pakistan), the public servers otherwise.
/// With an Open Charge Map key, OCM is asked at the same time and merged in.
class ChargerService {
  /// How long to wait for our own server before trying the public ones. It
  /// normally answers in well under a second.
  static const ownServerTimeout = Duration(seconds: 10);

  Future<List<Charger>> fetchInBounds(GeoBounds b) {
    final bbox = '${b.south},${b.west},${b.north},${b.east}';
    final osm = _overpass('''
[out:json][timeout:25];
(node["amenity"="charging_station"]($bbox);way["amenity"="charging_station"]($bbox););
out center tags 1500;''', near: b.center);
    if (!AppConfig.hasOcm) return osm;
    final radiusKm = math.max(haversineKm(b.center, b.northEast), 1.0);
    return _combine(osm, _ocmAround(b.center, radiusKm, boundingBox: b));
  }

  Future<List<Charger>> fetchAround(LatLng c, double radiusKm) {
    final r = (radiusKm * 1000).round();
    final osm = _overpass('''
[out:json][timeout:40];
(node["amenity"="charging_station"](around:$r,${c.latitude},${c.longitude});way["amenity"="charging_station"](around:$r,${c.latitude},${c.longitude}););
out center tags 2500;''', near: c, timeout: const Duration(seconds: 40));
    if (!AppConfig.hasOcm) return osm;
    return _combine(osm, _ocmAround(c, radiusKm));
  }

  /// Either source alone is enough; this fails only when both do.
  Future<List<Charger>> _combine(Future<List<Charger>> osmF, Future<List<Charger>> ocmF) async {
    Object? osmError;
    final results = await Future.wait([
      osmF.then<List<Charger>?>((v) => v, onError: (Object e) {
        osmError = e;
        return null;
      }),
      ocmF.then<List<Charger>?>((v) => v, onError: (Object _) => null),
    ]);
    final osm = results[0], ocm = results[1];
    if (osm == null) {
      if (ocm != null) return ocm;
      throw osmError ?? NetworkException('Charger sources unreachable');
    }
    if (ocm == null || ocm.isEmpty) return osm;
    return mergeOpenData(osm, ocm);
  }

  // ---------------------------------------------------------------- Overpass

  Future<List<Charger>> _overpass(String query,
      {required LatLng near, Duration timeout = const Duration(seconds: 25)}) async {
    final public = AppConfig.publicOverpassEndpoints.map(Uri.parse).toList();
    final own = AppConfig.customOverpass;
    if (own.isEmpty || !AppConfig.ownOverpassArea.contains(near)) {
      return _runOverpass(public, query, timeout);
    }
    final List<Charger> mine;
    try {
      mine = await _runOverpass([Uri.parse(own)], query, ownServerTimeout);
    } catch (_) {
      // Our server is down or restarting: the public servers take over.
      return _runOverpass(public, query, timeout);
    }
    if (mine.isNotEmpty) return mine;
    // Nothing found. Either there really are no chargers here, or the area is
    // outside the Pakistan extract our server holds (the box is approximate,
    // e.g. it also covers Delhi). Ask the public servers, but if they fail,
    // our empty answer stands.
    try {
      return await _runOverpass(public, query, timeout);
    } catch (_) {
      return mine;
    }
  }

  Future<List<Charger>> _runOverpass(List<Uri> uris, String query, Duration timeout) async {
    final json = await postFormWithFallback(uris, {'data': query}, timeout: timeout);
    final elements = (json['elements'] as List?) ?? const [];
    final out = <Charger>[];
    for (final e in elements) {
      final m = (e as Map).cast<String, dynamic>();
      final c = _parseOsm(m);
      if (c != null) out.add(c);
    }
    return out;
  }

  Charger? _parseOsm(Map<String, dynamic> e) {
    final tags = ((e['tags'] as Map?) ?? const {}).cast<String, dynamic>().map((k, v) => MapEntry(k, '$v'));
    final lat = (e['lat'] ?? (e['center'] as Map?)?['lat']) as num?;
    final lon = (e['lon'] ?? (e['center'] as Map?)?['lon']) as num?;
    if (lat == null || lon == null) return null;

    final connectors = <Connector>[];
    final stationPower = _parsePower(tags['charging_station:output'] ?? tags['maxpower'] ?? tags['output']);
    tags.forEach((key, value) {
      if (!key.startsWith('socket:')) return;
      final parts = key.split(':');
      if (parts.length != 2) return; // skip socket:x:output etc.
      final kind = parts[1];
      if (value == 'no' || value == '0') return;
      final qty = int.tryParse(value) ?? 1;
      final type = _osmPlug(kind);
      final power = _parsePower(tags['socket:$kind:output']) ?? stationPower;
      connectors.add(Connector(type: type, title: _osmPlugTitle(kind), powerKw: power, quantity: qty));
    });
    connectors.sort((a, b) => (b.powerKw ?? 0).compareTo(a.powerKw ?? 0));
    if (connectors.isEmpty && stationPower != null) {
      connectors.add(Connector(type: PlugType.other, title: 'Charging point', powerKw: stationPower));
    }

    final street = [tags['addr:street'], tags['addr:housenumber']].whereType<String>().join(' ');
    final city = tags['addr:city'] ?? tags['addr:town'] ?? tags['addr:suburb'];
    final address = [if (street.isNotEmpty) street, ?city].join(', ');

    var status = ChargerStatus.unknown;
    final op = tags['operational_status']?.toLowerCase();
    if (tags['disused'] == 'yes' || op == 'closed' || op == 'out_of_order' || op == 'broken') {
      status = ChargerStatus.offline;
    }

    String? cost = tags['charge'];
    if (cost == null) {
      if (tags['fee'] == 'no') cost = 'Free';
      if (tags['fee'] == 'yes') cost = 'Paid';
    }

    final name = tags['name'] ?? tags['brand'] ?? tags['operator'] ?? tags['network'] ?? 'EV charging station';

    return Charger(
      id: 'osm-${e['type']}-${e['id']}',
      name: name,
      position: LatLng(lat.toDouble(), lon.toDouble()),
      address: address.isEmpty ? null : address,
      operator: tags['operator'] ?? tags['network'] ?? tags['brand'],
      connectors: connectors,
      capacity: int.tryParse(tags['capacity'] ?? ''),
      status: status,
      openingHours: tags['opening_hours'],
      cost: cost,
      source: 'OpenStreetMap',
    );
  }

  PlugType _osmPlug(String k) {
    if (k.startsWith('gb')) return PlugType.gbt;
    if (k.contains('combo') || k == 'ccs' || k == 'ccs1' || k == 'ccs2') return PlugType.ccs;
    if (k.contains('chademo')) return PlugType.chademo;
    if (k.contains('tesla') || k == 'nacs') return PlugType.tesla;
    if (k.startsWith('type2')) return PlugType.type2;
    if (k.startsWith('type1')) return PlugType.type1;
    if (const {'schuko', 'bs1363', 'cee_blue', 'cee_red_16a', 'cee_red_32a', 'nema_5_15', 'nema_5_20', 'nema_14_50', 'domestic'}
        .contains(k)) {
      return PlugType.domestic;
    }
    return PlugType.other;
  }

  String _osmPlugTitle(String k) => switch (k) {
        'type2_combo' => 'CCS Combo 2',
        'gb_t' || 'gb_t_dc' || 'gbt_dc' => 'GB/T DC',
        'gb_t_ac' || 'gbt_ac' => 'GB/T AC',
        'type1_combo' => 'CCS Combo 1',
        'chademo' => 'CHAdeMO',
        'type2' => 'Type 2',
        'type2_cable' => 'Type 2 (tethered)',
        'type1' => 'Type 1 (J1772)',
        'tesla_supercharger' => 'Tesla Supercharger',
        'tesla_supercharger_ccs' => 'Tesla Supercharger (CCS)',
        'tesla_destination' => 'Tesla Destination',
        'nacs' => 'NACS',
        'schuko' => 'Schuko',
        'bs1363' => 'UK 3-pin',
        _ => k.replaceAll('_', ' ').toUpperCase(),
      };

  double? _parsePower(String? raw) {
    if (raw == null) return null;
    final s = raw.toLowerCase();
    double? best;
    for (final m in RegExp(r'(\d+(?:[.,]\d+)?)\s*(kw|kva|w|mw)?').allMatches(s)) {
      var v = double.tryParse(m.group(1)!.replaceAll(',', '.'));
      if (v == null) continue;
      final unit = m.group(2);
      if (unit == 'w' || (unit == null && v > 1000)) v = v / 1000;
      if (unit == 'mw') v = v * 1000;
      if (v <= 0 || v > 1500) continue;
      if (best == null || v > best) best = v;
    }
    return best;
  }

  // ---------------------------------------------------------- Open Charge Map

  Future<List<Charger>> _ocmAround(LatLng c, double radiusKm, {GeoBounds? boundingBox}) async {
    final params = <String, String>{
      'output': 'json',
      'compact': 'false',
      'verbose': 'false',
      'maxresults': '1500',
      'key': AppConfig.ocmApiKey,
    };
    if (boundingBox != null) {
      params['boundingbox'] =
          '(${boundingBox.north},${boundingBox.west}),(${boundingBox.south},${boundingBox.east})';
    } else {
      params.addAll({
        'latitude': '${c.latitude}',
        'longitude': '${c.longitude}',
        'distance': radiusKm.toStringAsFixed(1),
        'distanceunit': 'KM',
      });
    }
    final uri = Uri.https('api.openchargemap.io', '/v3/poi/', params);
    final json = await getJsonWithFallback([uri], timeout: const Duration(seconds: 25));
    final out = <Charger>[];
    for (final e in (json as List)) {
      final c = _parseOcm((e as Map).cast<String, dynamic>());
      if (c != null) out.add(c);
    }
    return out;
  }

  Charger? _parseOcm(Map<String, dynamic> e) {
    final a = (e['AddressInfo'] as Map?)?.cast<String, dynamic>();
    if (a == null) return null;
    final lat = a['Latitude'] as num?, lon = a['Longitude'] as num?;
    if (lat == null || lon == null) return null;

    final connectors = <Connector>[];
    for (final raw in (e['Connections'] as List?) ?? const []) {
      final m = (raw as Map).cast<String, dynamic>();
      final ct = (m['ConnectionType'] as Map?)?.cast<String, dynamic>();
      final title = (ct?['Title'] as String?) ?? 'Connector';
      final currentId = (m['CurrentTypeID'] as num?)?.toInt();
      connectors.add(Connector(
        type: _ocmPlug(title, (m['ConnectionTypeID'] as num?)?.toInt()),
        title: _cleanOcmTitle(title),
        powerKw: (m['PowerKW'] as num?)?.toDouble(),
        quantity: (m['Quantity'] as num?)?.toInt() ?? 1,
        isDc: currentId == null ? null : currentId == 30,
      ));
    }
    connectors.sort((x, y) => (y.powerKw ?? 0).compareTo(x.powerKw ?? 0));

    final st = (e['StatusType'] as Map?)?.cast<String, dynamic>();
    final statusId = (e['StatusTypeID'] as num?)?.toInt();
    var status = ChargerStatus.unknown;
    if (statusId == 75) {
      status = ChargerStatus.partial;
    } else if (st?['IsOperational'] == true || statusId == 50) {
      status = ChargerStatus.operational;
    } else if (st?['IsOperational'] == false) {
      status = ChargerStatus.offline;
    }

    final addr = [a['AddressLine1'], a['Town']].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    final op = ((e['OperatorInfo'] as Map?)?['Title'] as String?);

    return Charger(
      id: 'ocm-${e['ID']}',
      name: (a['Title'] as String?)?.trim().isNotEmpty == true ? (a['Title'] as String).trim() : 'EV charging station',
      position: LatLng(lat.toDouble(), lon.toDouble()),
      address: addr.isEmpty ? null : addr,
      operator: (op == null || op.toLowerCase().contains('unknown')) ? null : op,
      connectors: connectors,
      capacity: (e['NumberOfPoints'] as num?)?.toInt(),
      status: status,
      cost: (e['UsageCost'] as String?)?.trim(),
      source: 'Open Charge Map',
    );
  }

  PlugType _ocmPlug(String title, int? id) {
    final t = title.toLowerCase();
    if (t.contains('gb-t') || t.contains('gb/t') || t.contains('gbt')) return PlugType.gbt;
    if (t.contains('ccs') || id == 32 || id == 33) return PlugType.ccs;
    if (t.contains('chademo') || id == 2) return PlugType.chademo;
    if (t.contains('tesla') || t.contains('nacs') || t.contains('j3400')) return PlugType.tesla;
    if (t.contains('type 2') || t.contains('mennekes') || id == 25 || id == 1036) return PlugType.type2;
    if (t.contains('j1772') || t.contains('type 1') || id == 1) return PlugType.type1;
    if (t.contains('schuko') || t.contains('bs1363') || t.contains('nema') || t.contains('3-pin') || t.contains('domestic')) {
      return PlugType.domestic;
    }
    return PlugType.other;
  }

  String _cleanOcmTitle(String t) => t.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
}

double haversineKm(LatLng a, LatLng b) => const Distance().as(LengthUnit.Kilometer, a, b);

/// Merges Open Charge Map results into OpenStreetMap results. OSM stays the
/// main list; an OCM station within [sameStationM] metres of an OSM one is
/// treated as the same station and only lends its live status (when OSM has
/// none). OCM stations OSM doesn't know are added.
List<Charger> mergeOpenData(List<Charger> osm, List<Charger> ocm, {double sameStationM = 60}) {
  final out = [...osm];
  int cell(double deg) => (deg * 1000).floor(); // ~110 m
  int key(int la, int ln) => la * 400000 + ln;
  final grid = <int, List<int>>{};
  for (var i = 0; i < out.length; i++) {
    final p = out[i].position;
    grid.putIfAbsent(key(cell(p.latitude), cell(p.longitude)), () => []).add(i);
  }
  for (final o in ocm) {
    final la = cell(o.position.latitude), ln = cell(o.position.longitude);
    int? match;
    var best = sameStationM;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        for (final i in grid[key(la + dy, ln + dx)] ?? const <int>[]) {
          final d = haversine(out[i].position, o.position);
          if (d <= best) {
            best = d;
            match = i;
          }
        }
      }
    }
    if (match == null) {
      out.add(o);
    } else if (out[match].status == ChargerStatus.unknown && o.status != ChargerStatus.unknown) {
      out[match] = out[match].copyWith(status: o.status);
    }
  }
  return out;
}
