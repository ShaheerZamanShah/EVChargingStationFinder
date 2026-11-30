import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../models/place.dart';
import '../../models/trip.dart';
import '../../services/location_service.dart';
import '../../state/app_state.dart';
import '../map/live_layers.dart';
import '../map/map_layers.dart';
import '../sheets/detail_panel.dart';
import '../sheets/list_sheets.dart';
import '../sheets/modal_sheets.dart';
import '../sheets/navigation_ui.dart';
import '../sheets/trip_ui.dart';
import '../widgets/common.dart';
import 'add_charger_screen.dart';
import 'owner_screen.dart';
import 'search_screen.dart';
import 'trip_planner_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final _map = MapController();
  final _clusters = ClusterCache();
  final _browseSheet = DraggableScrollableController();
  final _rangeSheet = DraggableScrollableController();
  final _tripSheet = DraggableScrollableController();
  late final AnimationController _cam = AnimationController(vsync: this);
  VoidCallback? _camListener;

  late final AppState _s = context.read<AppState>();
  late final LatLng _initialCenter;
  late final double _initialZoom;

  final _sheetExtent = ValueNotifier<double>(0.3);
  final _panelHeight = ValueNotifier<double>(0);
  Timer? _idle;
  bool _mapReady = false;
  bool _centeredOnUser = false;
  bool _follow = true;
  bool _rotated = false;
  String? _fittedRouteFor;
  bool _wasRangeLoading = false;
  bool _wasTripLoading = false;
  AppMode _lastMode = AppMode.browse;
  LatLng? _lastFollowed;

  static const _browseMin = 0.13, _browseInit = 0.3, _sheetMax = 0.9;

  @override
  void initState() {
    super.initState();
    final last = _s.prefs.lastCamera;
    _initialCenter = last != null ? LatLng(last.$1, last.$2) : (_s.user ?? AppConfig.fallbackCenter);
    _initialZoom = last?.$3 ?? (_s.user != null ? 14 : 11);
    _s.addListener(_onState);
  }

  @override
  void dispose() {
    _s.removeListener(_onState);
    _idle?.cancel();
    _cam.dispose();
    _sheetExtent.dispose();
    _panelHeight.dispose();
    _browseSheet.dispose();
    _rangeSheet.dispose();
    _tripSheet.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- camera
  double get _screenH => MediaQuery.sizeOf(context).height;
  EdgeInsets get _safe => MediaQuery.paddingOf(context);

  void _animateTo(
    LatLng center,
    double zoom, {
    double? rotation,
    Duration duration = const Duration(milliseconds: 750),
    Curve curve = Curves.easeInOutCubic,
  }) {
    if (!_mapReady) return;
    final cam = _map.camera;
    final c0 = cam.center, z0 = cam.zoom, r0 = cam.rotation;
    final r1 = rotation ?? r0;
    final dr = ((r1 - r0 + 540) % 360) - 180;
    final z1 = zoom.clamp(3.0, 19.0);
    final km = haversine(c0, center) / 1000;
    final dip = km > 40 ? math.min(3.0, math.log(km / 40) + 1) : 0.0;
    _cam.stop();
    if (_camListener != null) _cam.removeListener(_camListener!);
    _cam.duration = dip > 0 ? const Duration(milliseconds: 1300) : duration;
    _camListener = () {
      final t = curve.transform(_cam.value);
      final z = z0 + (z1 - z0) * t - dip * math.sin(math.pi * t);
      _map.moveAndRotate(
        LatLng(c0.latitude + (center.latitude - c0.latitude) * t, c0.longitude + (center.longitude - c0.longitude) * t),
        z,
        r0 + dr * t,
      );
    };
    _cam.addListener(_camListener!);
    _cam.forward(from: 0);
  }

  EdgeInsets _fitPadding() {
    final top = _safe.top + 96;
    final bottom = switch (_s.mode) {
      // + the row of floating buttons that sits above the sheet
      AppMode.browse => _screenH * _sheetExtent.value + 76,
      AppMode.range => _screenH * 0.42,
      AppMode.trip => _screenH * 0.46,
      _ => math.max(_panelHeight.value, _screenH * 0.35),
    };
    // Right side leaves room for the floating map buttons.
    return EdgeInsets.fromLTRB(48, top, 88, bottom + 28);
  }

  void _fitPoints(List<LatLng> pts, {double maxZoom = 16.5}) {
    if (!_mapReady || pts.isEmpty) return;
    if (pts.length == 1) {
      _animateTo(pts.first, 15, rotation: 0);
      return;
    }
    final b = LatLngBounds.fromPoints(pts);
    if ((b.north - b.south).abs() < 1e-5 && (b.east - b.west).abs() < 1e-5) {
      _animateTo(b.center, 17, rotation: 0);
      return;
    }
    final target = CameraFit.bounds(bounds: b, padding: _fitPadding(), maxZoom: maxZoom).fit(_map.camera.withRotation(0));
    _animateTo(target.center, target.zoom, rotation: 0);
  }

  void _followUser({bool first = false}) {
    final u = _s.user;
    if (u == null || !_mapReady) return;
    if (!first && _lastFollowed != null && haversine(_lastFollowed!, u) < 0.5) return;
    _lastFollowed = u;
    final h = _s.heading >= 0 ? _s.heading : -_map.camera.rotation;
    final z = 17.4 - (_s.speed.clamp(0, 30) / 30) * 1.8;
    // Put the puck in the lower part of the visible map, Google-Maps style.
    final shiftPx = _screenH * 0.17;
    final center = offsetPoint(u, metersPerPixel(u.latitude, z) * shiftPx, h);
    _animateTo(
      center,
      z,
      rotation: -h,
      duration: first ? const Duration(milliseconds: 900) : const Duration(milliseconds: 950),
      curve: first ? Curves.easeInOutCubic : Curves.linear,
    );
  }

  // ------------------------------------------------------------ events
  void _onState() {
    if (!mounted) return;
    final s = _s;

    if (!_centeredOnUser && s.user != null && _mapReady) {
      _centeredOnUser = true;
      final far = haversine(_map.camera.center, s.user!) > 3000;
      if (far || s.prefs.lastCamera == null) {
        // Open on the user plus their closest few chargers, so the map is
        // useful at a glance instead of an empty close-up.
        final near = s.nearest(limit: 3).where((c) => haversine(c.position, s.user!) < 80000).toList();
        if (near.isEmpty) {
          _animateTo(s.user!, 14.5);
        } else {
          _fitPoints([s.user!, ...near.map((c) => c.position)], maxZoom: 15);
        }
      }
    }

    if (s.mode == AppMode.navigating) {
      if (_lastMode != AppMode.navigating) {
        _follow = true;
        _followUser(first: true);
      } else if (_follow) {
        _followUser();
      }
    } else if (_lastMode == AppMode.navigating && s.mode == AppMode.detail) {
      _fittedRouteFor = null; // re-fit after ending navigation
    }

    // Trip planned (or back from trip navigation): frame the whole journey.
    final tripDone = s.mode == AppMode.trip && s.trip != null && !s.tripLoading && (_wasTripLoading || _lastMode == AppMode.navigating);
    if (tripDone) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final t = _s.trip;
        if (!mounted || t == null) return;
        _fitPoints([...t.route.points, ...t.waypoints], maxZoom: 15);
      });
    }
    _wasTripLoading = s.tripLoading;

    if (s.mode == AppMode.detail && s.route != null && s.selected != null && _fittedRouteFor != s.selected!.id) {
      _fittedRouteFor = s.selected!.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _s.route == null) return;
        _fitPoints([..._s.route!.points, if (_s.user != null) _s.user!]);
      });
    }

    if (s.mode == AppMode.range && _wasRangeLoading && !s.rangeLoading) {
      final pts = [if (s.user != null) s.user!, ...s.rangeResults.take(12).map((r) => r.charger.position)];
      if (pts.length > 1) {
        _fitPoints(pts, maxZoom: 15);
      } else if (s.user != null) {
        _fitRangeCircle();
      }
    }
    _wasRangeLoading = s.rangeLoading;

    if (s.mode != AppMode.detail && s.mode != AppMode.navigating) _fittedRouteFor = null;
    if (_lastMode != s.mode) {
      _lastMode = s.mode;
      // Sheets report their extent only when dragged, so seed it per mode.
      if (s.mode == AppMode.browse) _sheetExtent.value = _browseSheet.isAttached ? _browseSheet.size : _browseInit;
      if (s.mode == AppMode.range) _sheetExtent.value = _rangeSheet.isAttached ? _rangeSheet.size : 0.42;
      if (s.mode == AppMode.trip) _sheetExtent.value = _tripSheet.isAttached ? _tripSheet.size : 0.46;
      setState(() {});
    }
  }

  void _fitRangeCircle() {
    final u = _s.user;
    if (u == null) return;
    final r = _s.usableRangeKm * 1000;
    _fitPoints([offsetPoint(u, r, 0), offsetPoint(u, r, 90), offsetPoint(u, r, 180), offsetPoint(u, r, 270)], maxZoom: 14);
  }

  void _onMapEvent(MapEvent e) {
    final user = e.source != MapEventSource.mapController && e is! MapEventNonRotatedSizeChange;
    if (user) {
      if (_cam.isAnimating) _cam.stop();
      if (_s.mode == AppMode.navigating && _follow && (e is MapEventMoveStart || e is MapEventRotateStart || e is MapEventMove)) {
        setState(() => _follow = false);
      }
    }
    final rotated = _map.camera.rotation.abs() > 0.5;
    if (rotated != _rotated) setState(() => _rotated = rotated);
    if (e is MapEventMoveEnd ||
        e is MapEventFlingAnimationEnd ||
        e is MapEventDoubleTapZoomEnd ||
        e is MapEventRotateEnd ||
        e is MapEventScrollWheelZoom ||
        (e is MapEventMove && e.source == MapEventSource.mapController)) {
      _scheduleIdle();
    }
  }

  void _scheduleIdle() {
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || !_mapReady || _s.mode == AppMode.navigating) return;
      final cam = _map.camera;
      _s.loadChargersFor(cam.visibleBounds, cam.zoom);
      _s.prefs.setLastCamera(cam.center.latitude, cam.center.longitude, cam.zoom);
    });
  }

  // ----------------------------------------------------------- actions
  void _select(Charger c) {
    HapticFeedback.lightImpact();
    _fittedRouteFor = null;
    _s.selectCharger(c);
    if (_mapReady) {
      final z = math.max(_map.camera.zoom, 14.0);
      // Keep the pin above the detail panel while the route loads.
      final shift = metersPerPixel(c.position.latitude, z) * _screenH * 0.2;
      _animateTo(offsetPoint(c.position, shift, 180), z, rotation: 0);
    }
  }

  Future<void> _openRange() async {
    final go = await showVoltSheet<bool>(context, const RangeInputSheet());
    if (go == true) {
      if (_s.selected != null) _s.closeDetail();
      _wasRangeLoading = true;
      if (_rangeSheet.isAttached) _rangeSheet.jumpTo(0.42);
      unawaited(_s.findInRange());
      _fitRangeCircle();
    }
  }

  Future<void> _openSearch() async {
    final res = await Navigator.of(context).push(SearchScreen.route());
    if (!mounted || res == null) return;
    if (res is PlanTripIntent) {
      _openTripPlanner();
    } else if (res is Charger) {
      _select(res);
    } else if (res is Place) {
      if (_s.mode == AppMode.range) _s.exitRange();
      _animateTo(res.position, 14, rotation: 0);
    }
  }

  Future<void> _openTripPlanner() async {
    final req = await TripPlannerScreen.open(context);
    if (req == null || !mounted) return;
    if (_s.mode == AppMode.range) _s.exitRange();
    if (_tripSheet.isAttached) _tripSheet.jumpTo(0.46);
    _wasTripLoading = true;
    unawaited(_s.planTrip(req));
    // Frame start and destination while the route is computed.
    _fitPoints([req.origin, req.destination], maxZoom: 14);
  }

  /// One-tap trip to a charger that's out of range.
  void _planTripTo(Charger c) {
    final u = _s.user;
    if (u == null) return;
    HapticFeedback.selectionClick();
    final req = TripRequest(
      origin: u,
      originName: 'Your location',
      destination: c.position,
      destinationName: c.name,
      startRangeKm: _s.rangeKm,
      fullRangeKm: _s.fullRangeKm,
      reserve: _s.reserve,
    );
    if (_tripSheet.isAttached) _tripSheet.jumpTo(0.46);
    _wasTripLoading = true;
    unawaited(_s.planTrip(req));
  }

  void _startTripNav() {
    HapticFeedback.mediumImpact();
    _s.startTripNavigation();
  }

  void _locate() {
    if (_s.access != LocationAccess.granted) {
      _requestLocation();
      return;
    }
    final u = _s.user;
    if (u == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Finding your location…')));
      return;
    }
    if (_s.mode == AppMode.navigating) {
      setState(() => _follow = true);
      _followUser(first: true);
      return;
    }
    _animateTo(u, math.max(_map.camera.zoom, 15), rotation: 0);
  }

  void _requestLocation() {
    if (_s.access == LocationAccess.deniedForever || _s.access == LocationAccess.serviceOff) {
      _s.openLocationSettings();
    } else {
      _s.refreshLocationAccess();
    }
  }

  void _startNav() {
    HapticFeedback.mediumImpact();
    _s.startNavigation();
  }

  void _endNav() {
    HapticFeedback.mediumImpact();
    _s.stopNavigation();
  }

  void _overview() {
    setState(() => _follow = false);
    final r = _s.route;
    if (r == null) return;
    final from = _s.progress?.snapSegment ?? 0;
    _fitPoints([...r.points.sublist(from), if (_s.user != null) _s.user!]);
  }

  bool _handleBack() {
    switch (_s.mode) {
      case AppMode.navigating:
        _endNav();
        return true;
      case AppMode.detail:
        _s.closeDetail();
        return true;
      case AppMode.range:
        _s.exitRange();
        return true;
      case AppMode.trip:
        _s.exitTrip();
        return true;
      case AppMode.browse:
        return false;
    }
  }

  // ------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    final mode = context.select((AppState s) => s.mode);
    final style = context.select((AppState s) => s.mapStyle);
    // Also rebuild (cheaply) when these change; everything else listens locally.
    context.select((AppState s) => (s.access, s.selected?.id));
    final s = _s;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: VoltColors.surface),
      child: PopScope(
        canPop: mode == AppMode.browse,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBack();
        },
        child: Scaffold(
          backgroundColor: VoltColors.map,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Positioned.fill(child: RepaintBoundary(child: _buildMap(style))),
              // subtle top scrim so overlays read on bright tiles
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: _safe.top + 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [VoltColors.bg.withValues(alpha: 0.55), VoltColors.bg.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
              _buildBottom(s),
              _buildFloatingControls(s),
              Positioned(
                left: 12,
                right: 12,
                top: _safe.top + 8,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, -0.15), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(key: ValueKey(mode), child: _buildTop(s)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMap(MapStyle style) {
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _initialCenter,
        initialZoom: _initialZoom,
        minZoom: 3,
        maxZoom: 19,
        // Matches each basemap's own background so loading tiles don't flash.
        backgroundColor: switch (style) {
          MapStyle.dark => const Color(0xFF0B0B0B),
          MapStyle.streets => const Color(0xFFF8F4F0),
          MapStyle.satellite => const Color(0xFF0B0F0B),
        },
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all),
        onMapEvent: _onMapEvent,
        onLongPress: (_, point) {
          if (_s.mode == AppMode.browse) {
            HapticFeedback.heavyImpact();
            _addCharger(point);
          }
        },
        onMapReady: () {
          _mapReady = true;
          _scheduleIdle();
          _onState();
        },
      ),
      children: [
        ...StyledTileLayer.layers(style),
        const RangeCircleLayer(),
        const UnreachableDotsLayer(),
        const AccuracyLayer(),
        const RouteLayer(),
        const TripStopsLayer(),
        ChargersLayer(
          cache: _clusters,
          onTap: _select,
          onCluster: (b) => _fitPoints([b.southWest, b.northEast], maxZoom: math.min(19, _map.camera.zoom + 4)),
        ),
        const UserLayer(),
      ],
    );
  }

  Widget _buildTop(AppState s) {
    switch (s.mode) {
      case AppMode.browse:
        return _BrowseTopBar(
          onSearch: _openSearch,
          onSaved: _openSaved,
          onEnableLocation: _requestLocation,
          onRetry: () {
            if (_mapReady) _s.retryChargers(_map.camera.visibleBounds, _map.camera.zoom);
          },
        );
      case AppMode.range:
        return _RangeHeader(onBack: s.exitRange, onEdit: _openRange);
      case AppMode.detail:
        return Align(
          alignment: Alignment.centerLeft,
          child: MapIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: s.closeDetail),
        );
      case AppMode.navigating:
        return const ManeuverCard();
      case AppMode.trip:
        return TripHeader(onBack: s.exitTrip, onEdit: _openTripPlanner);
    }
  }

  void _openSaved() =>
      showVoltSheet<void>(context, SavedSheet(onSelect: _select, onAddCharger: () => _addCharger(), onOwnerTools: _openOwner));

  Future<void> _addCharger([LatLng? at]) async {
    HapticFeedback.selectionClick();
    final msg = await AddChargerScreen.open(context, at: at ?? (_mapReady ? _map.camera.center : null));
    if (msg != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _openOwner() {
    Navigator.of(context).popUntil((r) => r.isFirst);
    OwnerScreen.open(
      context,
      onShowOnMap: (c) {
        Navigator.of(context).popUntil((r) => r.isFirst);
        _select(c);
      },
    );
  }

  Widget _buildBottom(AppState s) {
    final maxPanel = _screenH * 0.66;
    Widget child;
    switch (s.mode) {
      case AppMode.browse:
        child = _sheet(
          key: const ValueKey('browse'),
          controller: _browseSheet,
          builder: (sc) => NearbySheetContent(scroll: sc, onSelect: _select, onFindRange: _openRange),
        );
      case AppMode.trip:
        child = _sheet(
          key: const ValueKey('trip'),
          controller: _tripSheet,
          initial: 0.46,
          builder: (sc) => TripSheetContent(
            scroll: sc,
            onFocus: (p) => _animateTo(p, math.max(_map.camera.zoom, 13), rotation: 0),
            onStart: _startTripNav,
            onEdit: _openTripPlanner,
          ),
        );
      case AppMode.range:
        child = _sheet(
          key: const ValueKey('range'),
          controller: _rangeSheet,
          initial: 0.42,
          builder: (sc) => RangeSheetContent(scroll: sc, onSelect: _select, onEdit: _openRange),
        );
      case AppMode.detail:
        child = Align(
          key: ValueKey('detail-${s.selected?.id}'),
          alignment: Alignment.bottomCenter,
          child: MeasureSize(
            onChange: (sz) => _panelHeight.value = sz.height,
            child: ChargerDetailPanel(onStart: _startNav, maxHeight: maxPanel, onPlanTrip: _planTripTo),
          ),
        );
      case AppMode.navigating:
        child = Align(
          key: const ValueKey('nav'),
          alignment: Alignment.bottomCenter,
          child: MeasureSize(
            onChange: (sz) => _panelHeight.value = sz.height,
            child: NavigationPanel(onEnd: _endNav, onOverview: _overview),
          ),
        );
    }
    return Positioned.fill(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (c, a) => SlideTransition(
          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: c),
        ),
        layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
        child: child,
      ),
    );
  }

  Widget _sheet({
    required Key key,
    required DraggableScrollableController controller,
    double initial = _browseInit,
    required Widget Function(ScrollController) builder,
  }) {
    return NotificationListener<DraggableScrollableNotification>(
      key: key,
      onNotification: (n) {
        _sheetExtent.value = n.extent;
        return false;
      },
      child: DraggableScrollableSheet(
        controller: controller,
        initialChildSize: initial,
        minChildSize: _browseMin,
        maxChildSize: _sheetMax,
        snap: true,
        snapSizes: [initial],
        builder: (context, sc) => builder(sc),
      ),
    );
  }

  Widget _buildFloatingControls(AppState s) {
    final mode = s.mode;
    final sheetMode = mode == AppMode.browse || mode == AppMode.range || mode == AppMode.trip;
    return AnimatedBuilder(
      animation: Listenable.merge([_sheetExtent, _panelHeight]),
      builder: (context, _) {
        final bottom = sheetMode ? _screenH * _sheetExtent.value : _panelHeight.value;
        final hidden = sheetMode && _sheetExtent.value > 0.6;
        return Positioned(
          left: 16,
          right: 16,
          bottom: bottom + 12,
          child: IgnorePointer(
            ignoring: hidden,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (mode == AppMode.browse)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _RangeCta(onTap: _openRange),
                            const SizedBox(width: 8),
                            _TripCta(onTap: _openTripPlanner),
                          ],
                        )
                      else if (mode == AppMode.navigating && !_follow)
                        _Pill(
                          icon: Icons.navigation_rounded,
                          label: 'Re-center',
                          onTap: () {
                            setState(() => _follow = true);
                            _followUser(first: true);
                          },
                        ),
                      const Spacer(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_rotated)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: MapIconButton(
                                icon: Icons.explore_rounded,
                                tooltip: 'Point north',
                                onTap: () {
                                  if (mode == AppMode.navigating) setState(() => _follow = false);
                                  _animateTo(
                                    _map.camera.center,
                                    _map.camera.zoom,
                                    rotation: 0,
                                    duration: const Duration(milliseconds: 400),
                                  );
                                },
                                child: Transform.rotate(
                                  angle: _mapReady ? _map.camera.rotation * math.pi / 180 : 0,
                                  child: const Icon(Icons.navigation_rounded, color: VoltColors.red, size: 22),
                                ),
                              ),
                            ),
                          if (mode == AppMode.browse)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: MapIconButton(
                                icon: Icons.add_location_alt_rounded,
                                tooltip: 'Add a charger',
                                onTap: () => _addCharger(),
                              ),
                            ),
                          if (mode != AppMode.navigating)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: MapIconButton(
                                icon: Icons.layers_rounded,
                                tooltip: 'Map style',
                                onTap: () => showVoltSheet<void>(context, const LayersSheet()),
                              ),
                            ),
                          MapIconButton(
                            icon: s.access == LocationAccess.granted ? Icons.my_location_rounded : Icons.location_disabled_rounded,
                            color: s.access == LocationAccess.granted ? VoltColors.blue : VoltColors.text2,
                            tooltip: 'Show my location',
                            onTap: _locate,
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (mode != AppMode.navigating)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        StyledTileLayer.attribution(s.mapStyle),
                        style: VoltText.body(
                          9.5,
                          color: Colors.white.withValues(alpha: 0.6),
                        ).copyWith(shadows: const [Shadow(color: Colors.black, blurRadius: 4)]),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ======================================================================= top

class _BrowseTopBar extends StatelessWidget {
  const _BrowseTopBar({required this.onSearch, required this.onSaved, required this.onEnableLocation, required this.onRetry});

  final VoidCallback onSearch;
  final VoidCallback onSaved;
  final VoidCallback onEnableLocation;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final f = s.filter;
    void togglePlug(PlugType t) {
      final next = {...f.plugs};
      next.contains(t) ? next.remove(t) : next.add(t);
      s.setFilter(f.copyWith(plugs: next));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Search chargers or places',
                excludeSemantics: true,
                child: Pressable(
                  onTap: onSearch,
                  scale: 0.985,
                  child: Container(
                    height: 54,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: VoltColors.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: VoltColors.line),
                      boxShadow: floatingShadow,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, color: VoltColors.text2, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Search chargers or places', style: VoltText.body(15, color: VoltColors.text2)),
                        ),
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(color: VoltColors.volt, borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.bolt_rounded, color: VoltColors.onVolt, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            MapIconButton(icon: Icons.favorite_border_rounded, tooltip: 'Saved and settings', size: 54, onTap: onSaved),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            children: [
              _FilterChip(label: 'All', selected: f.isEmpty, onTap: () => s.setFilter(const ChargerFilter())),
              _FilterChip(
                label: 'Fast DC',
                icon: Icons.bolt_rounded,
                selected: f.fastOnly,
                onTap: () => s.setFilter(f.copyWith(fastOnly: !f.fastOnly)),
              ),
              _FilterChip(label: 'CCS', selected: f.plugs.contains(PlugType.ccs), onTap: () => togglePlug(PlugType.ccs)),
              _FilterChip(label: 'Type 2', selected: f.plugs.contains(PlugType.type2), onTap: () => togglePlug(PlugType.type2)),
              _FilterChip(label: 'GB/T', selected: f.plugs.contains(PlugType.gbt), onTap: () => togglePlug(PlugType.gbt)),
              _FilterChip(label: 'CHAdeMO', selected: f.plugs.contains(PlugType.chademo), onTap: () => togglePlug(PlugType.chademo)),
              _FilterChip(label: 'Tesla', selected: f.plugs.contains(PlugType.tesla), onTap: () => togglePlug(PlugType.tesla)),
              _FilterChip(
                label: '24/7',
                selected: f.open247,
                onTap: () => s.setFilter(f.copyWith(open247: !f.open247)),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s.access != LocationAccess.granted && s.access != LocationAccess.unknown)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _Banner(
                    icon: Icons.location_off_rounded,
                    text: s.access == LocationAccess.serviceOff
                        ? 'Location services are off. Turn them on for distances and routes.'
                        : 'Allow location access to see distances, range and routes.',
                    action: 'Enable',
                    onAction: onEnableLocation,
                  ),
                ),
              if (s.chargerError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _Banner(
                    icon: Icons.wifi_off_rounded,
                    text: s.chargerError!,
                    action: 'Retry',
                    onAction: onRetry,
                    color: VoltColors.amber,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      button: true,
      selected: selected,
      label: '$label filter',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? VoltColors.text : VoltColors.surface.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? VoltColors.text : VoltColors.lineStrong),
            boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 10, offset: Offset(0, 4))],
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: selected ? VoltColors.bg : VoltColors.volt), const SizedBox(width: 4)],
              Text(
                label,
                style: VoltText.body(13, weight: FontWeight.w600, color: selected ? VoltColors.bg : VoltColors.text),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.action, required this.onAction, this.color = VoltColors.blue});

  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
    decoration: BoxDecoration(
      color: VoltColors.surface.withValues(alpha: 0.97),
      borderRadius: BorderRadius.circular(VoltRadii.md),
      border: Border.all(color: color.withValues(alpha: 0.4)),
      boxShadow: floatingShadow,
    ),
    child: Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: VoltText.body(13))),
        TextButton(
          onPressed: onAction,
          child: Text(
            action,
            style: VoltText.body(13.5, weight: FontWeight.w700, color: VoltColors.volt),
          ),
        ),
      ],
    ),
  );
}

class _RangeHeader extends StatelessWidget {
  const _RangeHeader({required this.onBack, required this.onEdit});

  final VoidCallback onBack;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final n = s.rangeResults.length;
    final title = s.rangeLoading
        ? 'Finding chargers in reach…'
        : s.rangeError != null
        ? 'Range search'
        : n == 0
        ? 'No chargers in reach'
        : '$n charger${n == 1 ? '' : 's'} in reach';
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: VoltColors.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(VoltRadii.lg),
        border: Border.all(color: VoltColors.line),
        boxShadow: floatingShadow,
      ),
      child: Row(
        children: [
          MapIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Back to map', size: 44, background: VoltColors.surface2, onTap: onBack),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VoltText.body(15.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${Fmt.rangeKm(s.rangeKm, miles: s.useMiles)} range${s.reserve ? ' · 10% reserve kept' : ''}',
                  style: VoltText.body(12.5, color: VoltColors.text2),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Edit range',
            excludeSemantics: true,
            child: Pressable(
              onTap: onEdit,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: VoltColors.volt.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(VoltRadii.sm),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Edit',
                  style: VoltText.body(13.5, weight: FontWeight.w700, color: VoltColors.volt),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RangeCta extends StatelessWidget {
  const _RangeCta({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Semantics(
      button: true,
      label: 'Find chargers within my remaining range',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.fromLTRB(8, 0, 18, 0),
          decoration: BoxDecoration(
            color: VoltColors.volt,
            borderRadius: BorderRadius.circular(999),
            boxShadow: [BoxShadow(color: VoltColors.volt.withValues(alpha: 0.35), blurRadius: 28, offset: const Offset(0, 10))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(color: VoltColors.onVolt, shape: BoxShape.circle),
                child: const Icon(Icons.battery_charging_full_rounded, color: VoltColors.volt, size: 20),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'In my range',
                    maxLines: 1,
                    style: VoltText.body(14, weight: FontWeight.w700, color: VoltColors.onVolt, height: 1.1),
                  ),
                  Text(
                    Fmt.rangeKm(s.rangeKm, miles: s.useMiles),
                    style: VoltText.body(11.5, weight: FontWeight.w600, color: VoltColors.onVolt.withValues(alpha: 0.7), height: 1.2),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: VoltColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: VoltColors.lineStrong),
          boxShadow: floatingShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: VoltColors.blue, size: 20),
            const SizedBox(width: 8),
            Text(label, style: VoltText.body(14, weight: FontWeight.w700)),
          ],
        ),
      ),
    ),
  );
}

class _TripCta extends StatelessWidget {
  const _TripCta({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Plan a trip with charging stops',
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: VoltColors.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: VoltColors.volt.withValues(alpha: 0.6)),
          boxShadow: floatingShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.alt_route_rounded, color: VoltColors.volt, size: 20),
            const SizedBox(width: 8),
            Text('Trip', style: VoltText.body(14, weight: FontWeight.w700)),
          ],
        ),
      ),
    ),
  );
}
