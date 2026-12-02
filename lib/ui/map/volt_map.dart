import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:provider/provider.dart';

import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../services/location_service.dart';
import '../../state/app_state.dart';
import 'map_styles.dart';
import 'pin_factory.dart';

/// Camera commands for [VoltMap]. Zoom levels use MapLibre's 512 px scale.
class VoltMapController {
  _VoltMapState? _state;

  /// Map bearing in degrees (0 = north up) and tilt, updated as the map moves.
  final bearing = ValueNotifier<double>(0);
  final tilt = ValueNotifier<double>(0);

  bool get ready => _state?._map != null;

  ml.CameraPosition? get _cam => _state?._map?.cameraPosition;
  LatLng? get center {
    final t = _cam?.target;
    return t == null ? null : LatLng(t.latitude, t.longitude);
  }

  double get zoom => _cam?.zoom ?? 12;
  Size get size => _state?._size ?? Size.zero;

  void animateTo(
    LatLng target,
    double zoom, {
    double? bearing,
    double? tilt,
    Duration duration = const Duration(milliseconds: 700),
  }) {
    final m = _state?._map;
    if (m == null) return;
    final cur = m.cameraPosition;
    m.animateCamera(
      ml.CameraUpdate.newCameraPosition(ml.CameraPosition(
        target: ml.LatLng(target.latitude, target.longitude),
        zoom: zoom.clamp(2.0, 19.5),
        bearing: bearing ?? cur?.bearing ?? 0,
        tilt: tilt ?? cur?.tilt ?? 0,
      )),
      duration: duration,
    );
  }

  /// Frames [pts] inside the part of the map left visible by [padding]
  /// (sheets, top bar, buttons), north up and flat.
  void fitPoints(List<LatLng> pts, EdgeInsets padding, {double maxZoom = 15.5}) {
    final s = size;
    if (!ready || pts.isEmpty || s.isEmpty) return;
    final b = GeoBounds.fromPoints(pts);
    final w = math.max(60.0, s.width - padding.horizontal);
    final h = math.max(60.0, s.height - padding.vertical);
    final tiny = (b.north - b.south).abs() < 1e-5 && (b.east - b.west).abs() < 1e-5;
    final z = tiny ? math.min(16.0, maxZoom) : zoomToFit(b, w, h, maxZoom: maxZoom);
    final c = b.center;
    // Shift the camera so the bounds' centre lands in the middle of the
    // padded area rather than the middle of the screen.
    final mpp = metersPerPixel(c.latitude, z);
    var t = offsetPoint(c, mpp * (padding.right - padding.left) / 2, 90);
    t = offsetPoint(t, mpp * (padding.bottom - padding.top) / 2, 180);
    animateTo(t, z, bearing: 0, tilt: 0, duration: const Duration(milliseconds: 800));
  }

  void resetNorth() {
    final c = center;
    if (c != null) animateTo(c, zoom, bearing: 0, tilt: 0, duration: const Duration(milliseconds: 400));
  }

  Future<GeoBounds?> visibleBounds() async {
    final m = _state?._map;
    if (m == null) return null;
    try {
      final r = await m.getVisibleRegion();
      return GeoBounds(r.southwest.latitude, r.southwest.longitude, r.northeast.latitude, r.northeast.longitude);
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    bearing.dispose();
    tilt.dispose();
  }
}

/// Volt's native (GPU) map: MapLibre vector tiles with our own day, night and
/// satellite styles. Chargers, clusters, the route, range circle and trip
/// stops are style layers fed from [AppState], so panning and zooming never
/// rebuild Flutter widgets.
class VoltMap extends StatefulWidget {
  const VoltMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    required this.initialZoom,
    required this.onChargerTap,
    required this.onIdle,
    this.onLongPress,
    this.onUserGesture,
    this.onReady,
  });

  final VoltMapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final ValueChanged<Charger> onChargerTap;
  final VoidCallback onIdle;
  final ValueChanged<LatLng>? onLongPress;
  final VoidCallback? onUserGesture;
  final VoidCallback? onReady;

  @override
  State<VoltMap> createState() => _VoltMapState();
}

// Source and layer ids.
const _sRange = 'v-range', _sRoute = 'v-route', _sDim = 'v-dim', _sChargers = 'v-chargers';
const _sRanked = 'v-ranked', _sTrip = 'v-trip', _sSelected = 'v-selected';
const _lRangeFill = 'v-range-fill', _lRangeLine = 'v-range-line', _lRouteCasing = 'v-route-casing', _lRoute = 'v-route-line';
const _lDim = 'v-dim', _lClusterHalo = 'v-cluster-halo', _lCluster = 'v-cluster', _lClusterCount = 'v-cluster-count';
const _lPins = 'v-pins', _lRankedDot = 'v-ranked-dot', _lRanked = 'v-ranked', _lTripOrigin = 'v-trip-origin';
const _lTripStop = 'v-trip-stop', _lTripDest = 'v-trip-dest', _lSelected = 'v-selected';

const _sources = [_sRange, _sRoute, _sDim, _sChargers, _sRanked, _sTrip, _sSelected];
const _layers = [
  _lRangeFill, _lRangeLine, _lRouteCasing, _lRoute, _lDim, _lClusterHalo, _lCluster, _lClusterCount, //
  _lPins, _lRankedDot, _lRanked, _lTripOrigin, _lTripStop, _lTripDest, _lSelected,
];

/// Tappable layers, most important first.
const _tapLayers = [_lSelected, _lTripStop, _lRanked, _lRankedDot, _lPins, _lCluster];

const Map<String, dynamic> _empty = {'type': 'FeatureCollection', 'features': []};

class _VoltMapState extends State<VoltMap> {
  ml.MapLibreMapController? _map;
  late final AppState _s = context.read<AppState>();
  PinFactory? _pins;
  Size _size = Size.zero;

  String? _styleAsset; // style currently requested
  bool _styleReady = false;
  int _styleGen = 0;
  bool _overlayDark = true; // palette the overlay layers were built with
  final Set<String> _images = {};
  final Map<String, Object?> _sig = {};
  bool _syncing = false, _again = false;
  final Map<String, Charger> _byId = {};

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    _s.addListener(_sync);
  }

  @override
  void dispose() {
    _s.removeListener(_sync);
    if (widget.controller._state == this) widget.controller._state = null;
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    // The app theme switched. If the map style stays the same (e.g. Satellite
    // or a fixed Day/Night choice), rebuild our overlays in the new colours;
    // otherwise the style reload will do it.
    if (_styleReady && _overlayDark != VoltColors.isDark && MapStyles.asset(_s.mapStyle) == _styleAsset) {
      unawaited(_rebuildOverlays());
    }
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final style = context.select((AppState s) => s.mapStyle);
    final (located, nav) = context.select((AppState s) => (s.access == LocationAccess.granted, s.mode == AppMode.navigating));
    _pins ??= PinFactory(MediaQuery.devicePixelRatioOf(context));
    final asset = MapStyles.asset(style);
    if (asset != _styleAsset) {
      if (_styleAsset != null) _styleReady = false; // a new style is loading
      _styleAsset = asset;
    }
    return LayoutBuilder(builder: (context, box) {
      _size = box.biggest;
      return ml.MapLibreMap(
        styleString: asset,
        initialCameraPosition: ml.CameraPosition(
          target: ml.LatLng(widget.initialCenter.latitude, widget.initialCenter.longitude),
          zoom: widget.initialZoom,
        ),
        minMaxZoomPreference: const ml.MinMaxZoomPreference(2, 19.5),
        trackCameraPosition: true,
        compassEnabled: false,
        logoEnabled: false,
        attributionEnabled: false,
        rotateGesturesEnabled: true,
        tiltGesturesEnabled: true,
        featureTapsTriggersMapClick: true,
        myLocationEnabled: located,
        myLocationTrackingMode: ml.MyLocationTrackingMode.none,
        myLocationRenderMode: nav ? ml.MyLocationRenderMode.gps : ml.MyLocationRenderMode.compass,
        onMapCreated: (c) => _map = c,
        onStyleLoadedCallback: _onStyleLoaded,
        onMapClick: _onTap,
        onMapLongClick: (_, ll) => widget.onLongPress?.call(LatLng(ll.latitude, ll.longitude)),
        onCameraMoveStarted: (reason) {
          if (reason == ml.CameraMoveReason.gesture) widget.onUserGesture?.call();
        },
        onCameraMove: (p) {
          final c = widget.controller;
          if ((p.bearing - c.bearing.value).abs() > 0.5) c.bearing.value = p.bearing;
          if ((p.tilt - c.tilt.value).abs() > 0.5) c.tilt.value = p.tilt;
        },
        onCameraIdle: () {
          final p = _map?.cameraPosition;
          if (p != null) {
            widget.controller.bearing.value = p.bearing;
            widget.controller.tilt.value = p.tilt;
          }
          widget.onIdle();
        },
      );
    });
  }

  // ------------------------------------------------------------------ style
  Future<void> _onStyleLoaded() async {
    final gen = ++_styleGen;
    _styleReady = false;
    _images.clear();
    _sig.clear();
    final first = gen == 1;
    try {
      await _addOverlays(gen);
    } catch (e) {
      debugPrint('VoltMap: overlay setup failed: $e');
    }
    if (gen != _styleGen || !mounted) return;
    _styleReady = true;
    unawaited(_sync());
    if (first) widget.onReady?.call();
  }

  Future<void> _rebuildOverlays() async {
    final m = _map;
    if (m == null) return;
    final gen = ++_styleGen;
    _styleReady = false;
    for (final l in _layers.reversed) {
      try {
        await m.removeLayer(l);
      } catch (_) {}
    }
    for (final s in _sources) {
      try {
        await m.removeSource(s);
      } catch (_) {}
    }
    _sig.clear();
    try {
      await _addOverlays(gen);
    } catch (e) {
      debugPrint('VoltMap: overlay rebuild failed: $e');
    }
    if (gen != _styleGen || !mounted) return;
    _styleReady = true;
    unawaited(_sync());
  }

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Future<void> _addOverlays(int gen) async {
    final m = _map!;
    final style = _s.mapStyle;
    final below = MapStyles.labelsLayer(style);
    final darkMap = MapStyles.isDarkMap(style);
    _overlayDark = VoltColors.isDark;
    final volt = _hex(VoltColors.volt), blue = _hex(VoltColors.blue), surface = _hex(VoltColors.surface);
    final fastOrAc = ['case', ['>', ['get', 'fast'], 0], volt, blue];
    bool stale() => gen != _styleGen;

    for (final s in [_sRange, _sRoute, _sDim, _sRanked, _sTrip, _sSelected]) {
      await m.addGeoJsonSource(s, _empty);
    }
    await m.addSource(
      _sChargers,
      const ml.GeojsonSourceProperties(
        data: _empty,
        cluster: true,
        clusterRadius: 46,
        clusterMaxZoom: 13,
        clusterProperties: {
          'fast': ['max', ['get', 'fast']],
        },
      ),
    );
    if (stale()) return;

    // Range circle and route sit under the map's labels.
    await m.addFillLayer(_sRange, _lRangeFill, ml.FillLayerProperties(fillColor: volt, fillOpacity: darkMap ? 0.08 : 0.10),
        belowLayerId: below, enableInteraction: false);
    await m.addLineLayer(
      _sRange,
      _lRangeLine,
      ml.LineLayerProperties(lineColor: volt, lineWidth: 2.2, lineOpacity: 0.85, lineDasharray: const [2, 1.4]),
      belowLayerId: below,
      enableInteraction: false,
    );
    const routeW = ['interpolate', ['linear'], ['zoom'], 8, 3.5, 13, 6, 16, 9, 19, 16];
    const casingW = ['interpolate', ['linear'], ['zoom'], 8, 6, 13, 10, 16, 14, 19, 22];
    await m.addLineLayer(
      _sRoute,
      _lRouteCasing,
      ml.LineLayerProperties(
        lineColor: darkMap ? '#04281a' : '#ffffff',
        lineWidth: casingW,
        lineOpacity: darkMap ? 0.9 : 1.0,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      belowLayerId: below,
      enableInteraction: false,
    );
    await m.addLineLayer(
      _sRoute,
      _lRoute,
      ml.LineLayerProperties(lineColor: volt, lineWidth: routeW, lineCap: 'round', lineJoin: 'round'),
      belowLayerId: below,
      enableInteraction: false,
    );
    if (stale()) return;

    // Points go on top of everything, labels included.
    await m.addCircleLayer(
      _sDim,
      _lDim,
      ml.CircleLayerProperties(
        circleRadius: const ['interpolate', ['linear'], ['zoom'], 8, 2.5, 13, 4, 17, 6],
        circleColor: ['get', 'c'],
        circleOpacity: 0.8,
        circleStrokeColor: darkMap ? '#0b0f14' : '#ffffff',
        circleStrokeWidth: 1.2,
      ),
      enableInteraction: false,
    );
    const clusterR = ['step', ['get', 'point_count'], 17, 10, 20, 50, 24, 200, 28];
    await m.addCircleLayer(
      _sChargers,
      _lClusterHalo,
      ml.CircleLayerProperties(
        circleRadius: const ['+', clusterR, 7],
        circleColor: fastOrAc,
        circleOpacity: 0.22,
        circleBlur: 0.35,
      ),
      filter: const ['has', 'point_count'],
      enableInteraction: false,
    );
    await m.addCircleLayer(
      _sChargers,
      _lCluster,
      ml.CircleLayerProperties(
        circleRadius: clusterR,
        circleColor: surface,
        circleStrokeColor: fastOrAc,
        circleStrokeWidth: 2.2,
      ),
      filter: const ['has', 'point_count'],
      enableInteraction: false,
    );
    await m.addSymbolLayer(
      _sChargers,
      _lClusterCount,
      ml.SymbolLayerProperties(
        textField: const ['get', 'point_count_abbreviated'],
        textFont: const ['Noto Sans Bold'],
        textSize: const ['step', ['get', 'point_count'], 13, 50, 14, 200, 15],
        textColor: fastOrAc,
        textAllowOverlap: true,
        textIgnorePlacement: true,
      ),
      filter: const ['has', 'point_count'],
      enableInteraction: false,
    );
    if (stale()) return;

    ml.SymbolLayerProperties pin(double tip) => ml.SymbolLayerProperties(
          iconImage: const ['get', 'icon'],
          iconAnchor: 'bottom',
          iconOffset: [0, tip],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          symbolSortKey: const ['get', 'z'],
        );
    await m.addSymbolLayer(_sChargers, _lPins, pin(6), filter: const ['!', ['has', 'point_count']], enableInteraction: false);
    await m.addCircleLayer(
      _sRanked,
      _lRankedDot,
      ml.CircleLayerProperties(
        circleRadius: const ['interpolate', ['linear'], ['zoom'], 8, 4, 14, 6.5],
        circleColor: volt,
        circleStrokeColor: _hex(VoltColors.onVolt),
        circleStrokeWidth: 2,
      ),
      filter: const ['==', ['get', 'k'], 'dot'],
      enableInteraction: false,
    );
    await m.addSymbolLayer(_sRanked, _lRanked, pin(10), filter: const ['==', ['get', 'k'], 'pin'], enableInteraction: false);
    await m.addCircleLayer(
      _sTrip,
      _lTripOrigin,
      ml.CircleLayerProperties(circleRadius: 8, circleColor: _hex(VoltColors.bg), circleStrokeColor: blue, circleStrokeWidth: 4),
      filter: const ['==', ['get', 'k'], 'origin'],
      enableInteraction: false,
    );
    await m.addSymbolLayer(_sTrip, _lTripStop, pin(10), filter: const ['==', ['get', 'k'], 'stop'], enableInteraction: false);
    await m.addSymbolLayer(_sTrip, _lTripDest, pin(8.8), filter: const ['==', ['get', 'k'], 'dest'], enableInteraction: false);
    await m.addSymbolLayer(_sSelected, _lSelected, pin(10), enableInteraction: false);
  }

  // ------------------------------------------------------------------- data
  Future<void> _sync() async {
    if (!_styleReady || _map == null) return;
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _again = false;
        await _syncOnce(_styleGen);
      } while (_again && _styleReady && mounted);
    } catch (e) {
      debugPrint('VoltMap: sync failed: $e');
    } finally {
      _syncing = false;
    }
  }

  static String _colorKey(Charger c) {
    if (c.isPending) return 'pending';
    return switch (c.status) {
      ChargerStatus.offline => 'offline',
      ChargerStatus.partial => 'partial',
      _ => c.isFast ? 'fast' : 'ac',
    };
  }

  static String? _label(Charger c) {
    final p = c.maxPowerKw;
    return p == null ? null : '${p.round()}';
  }

  static Map<String, dynamic> _pt(LatLng p, Map<String, dynamic> props) => {
        'type': 'Feature',
        'properties': props,
        'geometry': {
          'type': 'Point',
          'coordinates': [p.longitude, p.latitude],
        },
      };

  static Map<String, dynamic> _fc(List<Map<String, dynamic>> f) => {'type': 'FeatureCollection', 'features': f};

  Future<void> _syncOnce(int gen) async {
    final s = _s;
    final theme = VoltColors.isDark;
    final rangeMode = s.mode == AppMode.range || (s.mode == AppMode.detail && s.rangeResults.isNotEmpty);
    final tripMode = s.mode == AppMode.trip || (s.mode == AppMode.navigating && s.tripNav);
    final kind = rangeMode ? 'range' : (tripMode ? 'trip' : 'normal');
    final sel = s.selected;
    final visible = s.visibleChargers;

    Future<void> push(String source, Object? sig, Future<Map<String, dynamic>> Function() build) async {
      if (gen != _styleGen || _sig.containsKey(source) && _sig[source] == sig) return;
      final data = await build();
      if (gen != _styleGen) return;
      await _map!.setGeoJsonSource(source, data);
      _sig[source] = sig;
    }

    // --- range circle
    final u = s.user;
    final showRange = u != null && s.mode == AppMode.range && s.rangeError == null;
    await push(
      _sRange,
      showRange ? ((u.latitude * 1e4).round(), (u.longitude * 1e4).round(), s.usableRangeKm) : null,
      () async {
        if (!showRange) return _empty;
        final r = s.usableRangeKm * 1000;
        final ring = [for (var i = 0; i <= 96; i++) offsetPoint(u, r, i * 360 / 96)];
        final coords = [for (final p in ring) [p.longitude, p.latitude]];
        return _fc([
          {
            'type': 'Feature',
            'properties': <String, dynamic>{},
            'geometry': {'type': 'Polygon', 'coordinates': [coords]},
          },
        ]);
      },
    );

    // --- route (only what's left of it while navigating)
    final route = s.route;
    final nav = s.mode == AppMode.navigating;
    final showRoute = route != null &&
        route.points.length >= 2 &&
        (s.mode == AppMode.detail || nav || s.mode == AppMode.trip);
    final prog = nav ? s.progress : null;
    await push(
      _sRoute,
      showRoute ? (identityHashCode(route), prog?.snapSegment, prog?.snappedPoint) : null,
      () async {
        if (!showRoute) return _empty;
        final pts = prog == null
            ? route.points
            : [prog.snappedPoint, ...route.points.sublist(math.min(prog.snapSegment + 1, route.points.length))];
        if (pts.length < 2) return _empty;
        return _fc([
          {
            'type': 'Feature',
            'properties': <String, dynamic>{},
            'geometry': {
              'type': 'LineString',
              'coordinates': [for (final p in pts) [p.longitude, p.latitude]],
            },
          },
        ]);
      },
    );

    // --- small dots: unreachable chargers (range) / other chargers (trip)
    await push(
      _sDim,
      (kind, identityHashCode(visible), identityHashCode(s.rangeResults), theme),
      () async {
        if (kind == 'range') {
          final ids = {for (final r in s.rangeResults) r.charger.id};
          final grey = _hex(VoltColors.grey);
          return _fc([
            for (final c in visible.take(1200))
              if (!ids.contains(c.id)) _pt(c.position, {'c': grey}),
          ]);
        }
        if (kind == 'trip') {
          final volt = _hex(VoltColors.volt);
          return _fc([for (final c in visible.take(2000)) _pt(c.position, {'c': volt})]);
        }
        return _empty;
      },
    );

    // --- charger pins + clusters (browse / detail)
    await push(
      _sChargers,
      (kind, identityHashCode(visible), sel?.id, theme),
      () async {
        if (kind != 'normal') return _empty;
        final feats = <Map<String, dynamic>>[];
        final keys = <String>{};
        for (final c in visible) {
          _byId[c.id] = c;
          if (c.id == sel?.id) continue; // drawn by the selected layer
          final key = PinFactory.charger(_colorKey(c), _label(c), home: c.home);
          keys.add(key);
          feats.add(_pt(c.position, {
            'cid': c.id,
            'icon': key,
            'fast': c.isFast ? 1 : 0,
            'z': c.isFast ? 2 : 1,
          }));
        }
        await _ensureImages(keys, gen);
        return _fc(feats);
      },
    );

    // --- ranked results (range)
    final results = s.rangeResults;
    await push(
      _sRanked,
      (kind, identityHashCode(results), sel?.id, theme),
      () async {
        if (kind != 'range') return _empty;
        const numbered = 10;
        final feats = <Map<String, dynamic>>[];
        final keys = <String>{};
        for (var i = 0; i < results.length; i++) {
          final c = results[i].charger;
          _byId[c.id] = c;
          final selected = c.id == sel?.id;
          if (i < numbered || selected) {
            final key = PinFactory.ranked(i + 1, selected: selected);
            keys.add(key);
            feats.add(_pt(c.position, {'cid': c.id, 'k': 'pin', 'icon': key, 'z': selected ? 1000 : 500 - i}));
          } else {
            feats.add(_pt(c.position, {'cid': c.id, 'k': 'dot'}));
          }
        }
        await _ensureImages(keys, gen);
        return _fc(feats);
      },
    );

    // --- trip stops
    final trip = s.trip;
    final showTrip = trip != null && tripMode;
    await push(
      _sTrip,
      showTrip ? (identityHashCode(trip), s.mode, theme) : null,
      () async {
        if (!showTrip) return _empty;
        final keys = <String>{PinFactory.dest()};
        final feats = <Map<String, dynamic>>[
          if (s.mode == AppMode.trip) _pt(trip.request.origin, {'k': 'origin'}),
          _pt(trip.request.destination, {'k': 'dest', 'icon': PinFactory.dest(), 'z': 0}),
        ];
        for (var i = 0; i < trip.stops.length; i++) {
          final c = trip.stops[i].charger;
          _byId[c.id] = c;
          final key = PinFactory.stop(i + 1);
          keys.add(key);
          feats.add(_pt(c.position, {'cid': c.id, 'k': 'stop', 'icon': key, 'z': 100 - i}));
        }
        await _ensureImages(keys, gen);
        return _fc(feats);
      },
    );

    // --- selected charger, always on top (unless range mode already shows it)
    final inRanked = kind == 'range' && sel != null && results.any((r) => r.charger.id == sel.id);
    final showSel = sel != null && !inRanked;
    await push(
      _sSelected,
      showSel ? (sel.id, sel.position, _colorKey(sel), _label(sel), theme) : null,
      () async {
        if (!showSel) return _empty;
        _byId[sel.id] = sel;
        final key = PinFactory.charger(_colorKey(sel), _label(sel), home: sel.home, selected: true);
        await _ensureImages({key}, gen);
        return _fc([_pt(sel.position, {'cid': sel.id, 'icon': key, 'z': 0})]);
      },
    );
  }

  Future<void> _ensureImages(Set<String> keys, int gen) async {
    final m = _map;
    final pins = _pins;
    if (m == null || pins == null) return;
    for (final k in keys) {
      if (_images.contains(k)) continue;
      final img = await pins.get(k);
      if (gen != _styleGen) return;
      await m.addImage(k, img.bytes, false, img.pixelRatio);
      _images.add(k);
    }
  }

  // ------------------------------------------------------------------- taps
  Future<void> _onTap(math.Point<double> point, ml.LatLng ll) async {
    final m = _map;
    if (m == null || !_styleReady) return;
    final rect = Rect.fromCenter(center: Offset(point.x, point.y), width: 22, height: 22);
    Map? best;
    // Ask layer by layer, most important first, so a selected pin always wins
    // over a cluster or pin underneath it.
    for (final layer in _tapLayers) {
      try {
        final hits = await m.queryRenderedFeaturesInRect(rect, [layer], null);
        final hit = hits.whereType<Map>().firstOrNull;
        if (hit != null) {
          best = hit;
          break;
        }
      } catch (_) {}
    }
    if (best == null || !mounted) return;
    final props = (best['properties'] as Map?) ?? const {};
    if (props.containsKey('point_count')) {
      // Zoom into the cluster around where it was tapped.
      final cam = m.cameraPosition;
      final z = math.min(16.0, (cam?.zoom ?? 10) + 2.2);
      widget.controller.animateTo(_coords(best) ?? LatLng(ll.latitude, ll.longitude), z, duration: const Duration(milliseconds: 550));
      return;
    }
    final c = _byId[props['cid']?.toString()];
    if (c != null) widget.onChargerTap(c);
  }

  static LatLng? _coords(Map f) {
    final g = f['geometry'];
    if (g is Map && g['coordinates'] is List) {
      final c = g['coordinates'] as List;
      if (c.length >= 2 && c[0] is num && c[1] is num) return LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
    }
    return null;
  }
}
