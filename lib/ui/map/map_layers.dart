import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import 'package:vector_map_tiles/vector_map_tiles.dart' as vmt;

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';

// ------------------------------------------------------------------- tiles

class StyledTileLayer {
  StyledTileLayer._();

  static const _esri = 'https://server.arcgisonline.com/ArcGIS/rest/services';
  static const _ofm = 'https://tiles.openfreemap.org/styles';

  static TileLayer esri(String service, int maxNative) => TileLayer(
        urlTemplate: '$_esri/$service/MapServer/tile/{z}/{y}/{x}',
        maxNativeZoom: maxNative,
        userAgentPackageName: AppConfig.packageName,
        tileDisplay: const TileDisplay.fadeIn(duration: Duration(milliseconds: 160)),
      );

  /// Base map layers for [style]. Night and Streets are OpenFreeMap vector
  /// styles (free, no key); Satellite is Esri imagery with a label overlay.
  static List<Widget> layers(MapStyle style) {
    switch (style) {
      case MapStyle.dark:
        return [
          VectorBasemap(
            key: const ValueKey('ofm-dark'),
            styleUri: '$_ofm/dark',
            fallback: () => [esri('Canvas/World_Dark_Gray_Base', 16), esri('Canvas/World_Dark_Gray_Reference', 16)],
          ),
        ];
      case MapStyle.streets:
        return [
          VectorBasemap(
            key: const ValueKey('ofm-liberty'),
            styleUri: '$_ofm/liberty',
            fallback: () => [esri('World_Street_Map', 16)],
          ),
        ];
      case MapStyle.satellite:
        return [esri('World_Imagery', 17), esri('Reference/World_Boundaries_and_Places', 17)];
    }
  }

  static String attribution(MapStyle s) => switch (s) {
        MapStyle.satellite => '© Esri, Maxar',
        _ => '© OpenFreeMap · OpenStreetMap',
      };
}

/// Loads a MapLibre style once (cached for the app's lifetime) and renders it
/// with vector_map_tiles. Falls back to raster tiles if the style can't load.
class VectorBasemap extends StatefulWidget {
  const VectorBasemap({super.key, required this.styleUri, required this.fallback});

  final String styleUri;
  final List<Widget> Function() fallback;

  static final Map<String, Future<vmt.Style>> _cache = {};

  @override
  State<VectorBasemap> createState() => _VectorBasemapState();
}

class _VectorBasemapState extends State<VectorBasemap> {
  vmt.Style? _style;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final future = VectorBasemap._cache.putIfAbsent(
      widget.styleUri,
      () => vmt.StyleReader(uri: widget.styleUri, httpHeaders: const {'User-Agent': AppConfig.userAgent}).read(),
    );
    try {
      final s = await future;
      if (mounted) setState(() => _style = s);
    } catch (e) {
      VectorBasemap._cache.remove(widget.styleUri); // retry next time
      debugPrint('Vector style failed, using raster fallback: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return Stack(children: widget.fallback());
    final s = _style;
    if (s == null) return const SizedBox.shrink();
    return vmt.VectorTileLayer(
      theme: s.theme,
      sprites: s.sprites,
      tileProviders: s.providers,
      maximumZoom: 20,
      fileCacheTtl: const Duration(days: 14),
      fileCacheMaximumSizeInBytes: 120 * 1024 * 1024,
    );
  }
}

// ---------------------------------------------------------------- chargers

class MarkerCluster {
  MarkerCluster(this.items);
  final List<Charger> items;
  LatLng get center {
    var lat = 0.0, lng = 0.0;
    for (final c in items) {
      lat += c.position.latitude;
      lng += c.position.longitude;
    }
    return LatLng(lat / items.length, lng / items.length);
  }

  LatLngBounds get bounds => LatLngBounds.fromPoints(items.map((c) => c.position).toList());
}

/// Caches clustering and the finished marker widgets per (data version,
/// integer zoom, selection). Panning reuses identical widget instances, so
/// Flutter skips rebuilding pins entirely; only zoom-level changes recompute.
class ClusterCache {
  Object? _key;
  List<Marker> _markers = const [];

  List<Marker> markers(MapCamera camera, List<Charger> chargers, int version, String? selectedId,
      List<Marker> Function(List<MarkerCluster>) build) {
    final z = camera.zoom.floor();
    final key = (version, z, selectedId);
    if (key == _key) return _markers;
    _key = key;
    List<MarkerCluster> clusters;
    if (z >= 15) {
      clusters = [for (final c in chargers) MarkerCluster([c])];
    } else {
      const cell = 60.0;
      final buckets = <int, List<Charger>>{};
      for (final c in chargers) {
        final p = camera.projectAtZoom(c.position, z.toDouble());
        final k = (p.dx ~/ cell) * 1000003 + (p.dy ~/ cell);
        (buckets[k] ??= []).add(c);
      }
      clusters = buckets.values.map(MarkerCluster.new).toList();
    }
    _markers = build(clusters);
    return _markers;
  }
}

class ChargerMarkersLayer extends StatelessWidget {
  const ChargerMarkersLayer({
    super.key,
    required this.chargers,
    required this.version,
    required this.cache,
    required this.onTap,
    required this.onCluster,
    this.selectedId,
  });

  final List<Charger> chargers;
  final int version;
  final ClusterCache cache;
  final String? selectedId;
  final ValueChanged<Charger> onTap;
  final ValueChanged<LatLngBounds> onCluster;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final markers = cache.markers(camera, chargers, version, selectedId, _build);
    return MarkerLayer(markers: markers, rotate: true);
  }

  List<Marker> _build(List<MarkerCluster> clusters) {
    final markers = <Marker>[];
    Marker? selectedMarker;
    for (final cl in clusters) {
      if (cl.items.length == 1) {
        final c = cl.items.first;
        final m = _pin(c, c.id == selectedId);
        if (c.id == selectedId) {
          selectedMarker = m;
        } else {
          markers.add(m);
        }
      } else {
        final n = cl.items.length;
        final size = (36 + math.log(n) * 6).clamp(38.0, 62.0);
        final color = cl.items.any((c) => c.isFast) ? VoltColors.volt : VoltColors.blue;
        final bounds = cl.bounds;
        markers.add(Marker(
          point: cl.center,
          width: size,
          height: size,
          rotate: true,
          child: _ClusterBubble(count: n, size: size, color: color, onTap: () => onCluster(bounds)),
        ));
      }
    }
    // A selected charger that's filtered out or not loaded yet still shows.
    if (selectedId != null && selectedMarker == null) {
      for (final c in chargers) {
        if (c.id == selectedId) selectedMarker = _pin(c, true);
      }
    }
    if (selectedMarker != null) markers.add(selectedMarker);
    return markers;
  }

  Marker _pin(Charger c, bool selected) => Marker(
        key: ValueKey(c.id),
        point: c.position,
        width: 96,
        height: 50,
        alignment: Alignment.topCenter,
        rotate: true,
        child: ChargerPin(charger: c, selected: selected, onTap: () => onTap(c)),
      );
}

class _ClusterBubble extends StatelessWidget {
  const _ClusterBubble({required this.count, required this.size, required this.color, required this.onTap});

  final int count;
  final double size;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '$count chargers here. Zoom in',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.alphaBlend(color.withValues(alpha: 0.22), VoltColors.surface),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.8), width: 1.5),
            ),
            child: Center(child: Text(count > 999 ? '999+' : '$count', style: VoltText.display(size * 0.32, color: color))),
          ),
        ),
      );
}

/// Lightweight pin: no per-pin animation controllers or blurred shadows
/// (those made dense maps stutter). Only the selected/ranked pin glows.
class ChargerPin extends StatelessWidget {
  const ChargerPin({super.key, required this.charger, required this.selected, required this.onTap, this.rankLabel, this.dim = false});

  final Charger charger;
  final bool selected;
  final VoidCallback onTap;
  final String? rankLabel;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final color = dim ? VoltColors.grey : (rankLabel != null ? VoltColors.volt : chargerColor(charger));
    final filled = selected || rankLabel != null;
    final fg = filled ? VoltColors.onVolt : color;
    final power = charger.maxPowerKw;
    final text = rankLabel ?? (power != null ? '${power.round()}' : null);
    Widget pin = Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        height: 30,
        padding: EdgeInsets.fromLTRB(6, 0, text == null ? 6 : 10, 0),
        decoration: BoxDecoration(
          color: filled ? color : VoltColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color, width: 1.6),
          // Solid halo instead of a blurred glow: blur re-renders every frame while panning.
          boxShadow: filled ? [BoxShadow(color: color.withValues(alpha: 0.28), spreadRadius: 4)] : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(charger.home ? Icons.home_rounded : Icons.bolt_rounded, size: charger.home ? 15 : 17, color: fg),
          if (text != null) Text(text, style: VoltText.display(13, color: fg)),
        ]),
      ),
      CustomPaint(size: const Size(10, 6), painter: _TailPainter(color)),
    ]);
    if (selected) pin = Transform.scale(scale: 1.18, alignment: Alignment.bottomCenter, child: pin);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Semantics(
        button: true,
        label: '${charger.displayName}${power != null ? ', ${Fmt.power(power)}' : ''}',
        excludeSemantics: true,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: pin),
      ),
    );
  }
}

class _TailPainter extends CustomPainter {
  _TailPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.color != color;
}

/// Ranked, reachable chargers shown in range mode.
class RangeMarkersLayer extends StatelessWidget {
  const RangeMarkersLayer({super.key, required this.results, required this.onTap, this.selectedId});

  final List<RangeResult> results;
  final ValueChanged<Charger> onTap;
  final String? selectedId;

  static const _numbered = 10;

  @override
  Widget build(BuildContext context) {
    // The closest few get numbered pins; the rest are small tappable dots so
    // dense cities stay readable.
    final markers = <Marker>[];
    for (var i = results.length - 1; i >= 0; i--) {
      final c = results[i].charger;
      final selected = c.id == selectedId;
      if (i < _numbered || selected) {
        markers.add(Marker(
          key: ValueKey('r-${c.id}'),
          point: c.position,
          width: 70,
          height: 50,
          alignment: Alignment.topCenter,
          rotate: true,
          child: ChargerPin(charger: c, selected: selected, rankLabel: '${i + 1}', onTap: () => onTap(c)),
        ));
      } else {
        markers.insert(
          0,
          Marker(
            key: ValueKey('r-${c.id}'),
            point: c.position,
            width: 28,
            height: 28,
            child: Semantics(
              button: true,
              label: '${c.displayName}, number ${i + 1} in reach',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(c),
                child: Center(
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: VoltColors.volt,
                      shape: BoxShape.circle,
                      border: Border.all(color: VoltColors.onVolt, width: 2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return MarkerLayer(markers: markers, rotate: true);
  }
}

// -------------------------------------------------------------- user puck

class UserPuck extends StatefulWidget {
  const UserPuck({super.key, required this.heading, required this.navigating});

  final double heading; // -1 unknown
  final bool navigating;

  @override
  State<UserPuck> createState() => _UserPuckState();
}

class _UserPuckState extends State<UserPuck> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showArrow = widget.navigating;
    // Own layer: the pulse repaints only the puck, never the map.
    return Semantics(
      label: 'Your location',
      child: RepaintBoundary(child: Stack(alignment: Alignment.center, children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) {
            final t = Curves.easeOut.transform(_pulse.value);
            return Container(
              width: 24 + 50 * t,
              height: 24 + 50 * t,
              decoration: BoxDecoration(shape: BoxShape.circle, color: VoltColors.blue.withValues(alpha: 0.28 * (1 - t))),
            );
          },
        ),
        if (!showArrow && widget.heading >= 0)
          Transform.rotate(
            angle: widget.heading * math.pi / 180,
            child: CustomPaint(size: const Size(64, 64), painter: _ConePainter()),
          ),
        if (showArrow)
          Transform.rotate(
            angle: math.max(0, widget.heading) * math.pi / 180,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: VoltColors.blue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [BoxShadow(color: VoltColors.blue.withValues(alpha: 0.3), spreadRadius: 5)],
              ),
              child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 20),
            ),
          )
        else
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: VoltColors.blue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [BoxShadow(color: VoltColors.blue.withValues(alpha: 0.3), spreadRadius: 4)],
            ),
          ),
      ])),
    );
  }
}

class _ConePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: c, radius: size.width / 2);
    final paint = Paint()
      ..shader = RadialGradient(colors: [VoltColors.blue.withValues(alpha: 0.55), VoltColors.blue.withValues(alpha: 0)])
          .createShader(rect);
    canvas.drawArc(rect, -math.pi / 2 - 0.5, 1.0, true, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
