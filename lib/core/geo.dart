import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

const _earth = 6371008.8;

double haversine(LatLng a, LatLng b) {
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(_rad(a.latitude)) * math.cos(_rad(b.latitude)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * _earth * math.asin(math.min(1, math.sqrt(h)));
}

double bearing(LatLng a, LatLng b) {
  final lat1 = _rad(a.latitude), lat2 = _rad(b.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Point [meters] away from [from] along [bearingDeg].
LatLng offsetPoint(LatLng from, double meters, double bearingDeg) {
  final d = meters / _earth;
  final b = _rad(bearingDeg);
  final lat1 = _rad(from.latitude), lon1 = _rad(from.longitude);
  final lat2 = math.asin(math.sin(lat1) * math.cos(d) + math.cos(lat1) * math.sin(d) * math.cos(b));
  final lon2 = lon1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(lat1), math.cos(d) - math.sin(lat1) * math.sin(lat2));
  return LatLng(_deg(lat2), ((_deg(lon2) + 540) % 360) - 180);
}

/// Ground metres per logical pixel at [zoom] for MapLibre (512px tiles).
double metersPerPixel(double latitude, double zoom) =>
    78271.517 * math.cos(_rad(latitude)) / math.pow(2, zoom);

/// Zoom (MapLibre / 512px tiles) that fits [b] into a [width]x[height] view.
double zoomToFit(GeoBounds b, double width, double height, {double maxZoom = 17.5, double minZoom = 2}) {
  double mercY(double lat) {
    final s = math.sin(_rad(lat.clamp(-85.0, 85.0)));
    return math.log((1 + s) / (1 - s)) / 2;
  }

  final dx = (b.east - b.west).abs() / 360;
  final dy = (mercY(b.north) - mercY(b.south)).abs() / (2 * math.pi);
  final zx = dx <= 0 ? maxZoom : math.log(width / (512 * dx)) / math.ln2;
  final zy = dy <= 0 ? maxZoom : math.log(height / (512 * dy)) / math.ln2;
  return math.min(zx, zy).clamp(minZoom, maxZoom).toDouble();
}

/// Simple lat/lng bounding box.
class GeoBounds {
  const GeoBounds(this.south, this.west, this.north, this.east);

  factory GeoBounds.fromPoints(Iterable<LatLng> pts) {
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final p in pts) {
      s = math.min(s, p.latitude);
      n = math.max(n, p.latitude);
      w = math.min(w, p.longitude);
      e = math.max(e, p.longitude);
    }
    return GeoBounds(s, w, n, e);
  }

  final double south, west, north, east;

  LatLng get center => LatLng((south + north) / 2, (west + east) / 2);
  LatLng get northEast => LatLng(north, east);
  LatLng get southWest => LatLng(south, west);

  bool contains(LatLng p) => p.latitude >= south && p.latitude <= north && p.longitude >= west && p.longitude <= east;

  bool containsBounds(GeoBounds o) => o.south >= south && o.north <= north && o.west >= west && o.east <= east;

  GeoBounds pad(double f) {
    final dLat = (north - south) * f, dLng = (east - west) * f;
    return GeoBounds(south - dLat, west - dLng, north + dLat, east + dLng);
  }
}

List<double> cumulativeDistances(List<LatLng> pts) {
  final out = List<double>.filled(pts.length, 0);
  for (var i = 1; i < pts.length; i++) {
    out[i] = out[i - 1] + haversine(pts[i - 1], pts[i]);
  }
  return out;
}

class SnapResult {
  const SnapResult({required this.segment, required this.point, required this.alongMeters, required this.offsetMeters});
  final int segment; // index of the segment start point
  final LatLng point;
  final double alongMeters; // distance from route start to the snapped point
  final double offsetMeters; // distance between the user and the route
}

/// Projects [p] onto the polyline. Searches a window around [hint] first for
/// speed and stability, then falls back to the whole line.
SnapResult snapToPolyline(List<LatLng> pts, List<double> cum, LatLng p, {int hint = 0}) {
  if (pts.length < 2) {
    final d = pts.isEmpty ? 0.0 : haversine(pts.first, p);
    return SnapResult(segment: 0, point: pts.isEmpty ? p : pts.first, alongMeters: 0, offsetMeters: d);
  }
  SnapResult best = _scan(pts, cum, p, math.max(0, hint - 5), math.min(pts.length - 1, hint + 60));
  if (best.offsetMeters > 40) {
    final full = _scan(pts, cum, p, 0, pts.length - 1);
    if (full.offsetMeters < best.offsetMeters) best = full;
  }
  return best;
}

SnapResult _scan(List<LatLng> pts, List<double> cum, LatLng p, int from, int to) {
  final cosLat = math.cos(_rad(p.latitude));
  double bestD = double.infinity;
  int bestI = from;
  double bestT = 0;
  for (var i = from; i < to; i++) {
    final a = pts[i], b = pts[i + 1];
    // local equirectangular metres
    final ax = (a.longitude - p.longitude) * cosLat, ay = a.latitude - p.latitude;
    final bx = (b.longitude - p.longitude) * cosLat, by = b.latitude - p.latitude;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
    t = t.clamp(0.0, 1.0);
    final cx = ax + t * dx, cy = ay + t * dy;
    final d = cx * cx + cy * cy;
    if (d < bestD) {
      bestD = d;
      bestI = i;
      bestT = t;
    }
  }
  final a = pts[bestI], b = pts[bestI + 1];
  final snapped = LatLng(a.latitude + (b.latitude - a.latitude) * bestT, a.longitude + (b.longitude - a.longitude) * bestT);
  final segLen = cum[bestI + 1] - cum[bestI];
  return SnapResult(
    segment: bestI,
    point: snapped,
    alongMeters: cum[bestI] + segLen * bestT,
    offsetMeters: haversine(snapped, p),
  );
}

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;
