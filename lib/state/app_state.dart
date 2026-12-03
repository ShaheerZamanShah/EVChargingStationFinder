import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/geo.dart';
import '../models/charger.dart';
import '../models/route_plan.dart';
import '../models/trip.dart';
import '../services/charger_service.dart';
import '../services/community_repository.dart';
import '../services/local_store.dart';
import '../services/http_util.dart';
import '../services/location_service.dart';
import '../services/prefs_service.dart';
import '../services/routing_service.dart';
import '../services/trip_planner.dart';

/// Map look. [auto] follows the app's light/dark theme.
/// A saved style that no longer exists (e.g. the old "satellite") loads as auto.
enum MapStyle { auto, day, night }

/// App appearance setting.
enum AppTheme { system, light, dark }

enum AppMode { browse, range, detail, navigating, trip }

class AppState extends ChangeNotifier {
  AppState({
    ChargerService? chargers,
    RoutingService? routing,
    LocationService? location,
    PrefsService? prefs,
    CommunityRepository? community,
  })  : _chargerSvc = chargers ?? ChargerService(),
        _routing = routing ?? RoutingService(),
        _location = location ?? LocationService(),
        prefs = prefs ?? PrefsService(),
        community = community ?? CommunityRepository.create();

  final CommunityRepository community;
  final _cache = ChargerCache();
  final _dataset = CuratedDataset();

  final ChargerService _chargerSvc;
  final RoutingService _routing;
  final LocationService _location;
  final PrefsService prefs;

  // ------------------------------------------------------------------ state
  bool ready = false;
  AppMode mode = AppMode.browse;
  MapStyle mapStyle = MapStyle.auto;
  AppTheme appTheme = AppTheme.system;

  LocationAccess access = LocationAccess.unknown;
  LatLng? user;
  double heading = -1; // degrees, -1 unknown
  double speed = 0; // m/s
  double accuracy = 0;
  StreamSubscription<Position>? _posSub;

  final Map<String, Charger> _chargers = {};
  int chargersVersion = 0;
  bool loadingChargers = false;
  String? chargerError;
  final List<GeoBounds> _loaded = [];
  int _chargerReq = 0;
  ChargerFilter filter = const ChargerFilter();

  Charger? selected;
  RoutePlan? route;
  RouteProgress? progress;
  bool routing = false;
  String? routeError;
  DateTime _lastRouteAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastRouteAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  LatLng? _routeOrigin;
  int _offRouteHits = 0;
  bool arrived = false;
  bool rerouting = false;

  // range
  double rangeKm = 120;
  double fullRangeKm = 300;

  // trip planning
  TripPlan? trip;
  bool tripLoading = false;
  String? tripError;
  TripRequest? lastTripRequest;

  /// While navigating a trip: index of the next charging stop (== stops.length
  /// once all stops are done and the destination is next).
  int tripStopIndex = 0;
  bool tripNav = false;
  bool arrivedAtStop = false;
  late final TripPlanner _planner = TripPlanner(_routing);
  bool useMiles = false;
  bool reserve = true;
  bool rangeLoading = false;
  String? rangeError;
  List<RangeResult> rangeResults = const [];
  bool rangeEstimated = false;

  List<Charger> saved = [];

  // driving distance/time for the nearby list
  final Map<String, DriveLeg> driveInfo = {};
  LatLng? _driveOrigin;
  Timer? _driveTimer;
  bool driveLoading = false;

  double get usableRangeKm => rangeKm * (reserve ? 1 - AppConfig.reserveFraction : 1);
  bool get hasLocation => user != null;
  Iterable<Charger> get allChargers => _chargers.values;

  // Community / curated data
  List<Charger> curated = const [];
  List<Charger> communityApproved = const [];
  List<Submission> mySubmissions = const [];
  List<Submission> pendingReview = const [];
  bool communityBusy = false;
  bool get ownerMode => community.isOwner;
  int get curatedCount => curated.length;

  // Authoritative records (curated/owner/community) indexed on a ~110 m grid
  // so overlapping open-data duplicates can be dropped quickly.
  final Map<int, List<Charger>> _authIndex = {};

  static int _cell(double lat, double lng) => ((lat * 1000).floor() * 400000) + (lng * 1000).floor();

  void _rebuildAuthIndex() {
    _authIndex.clear();
    for (final c in [...curated, ...communityApproved]) {
      (_authIndex[_cell(c.position.latitude, c.position.longitude)] ??= []).add(c);
    }
  }

  bool _duplicatesAuthoritative(Charger c) {
    if (c.origin != ChargerOrigin.network || _authIndex.isEmpty) return false;
    final la = (c.position.latitude * 1000).floor(), ln = (c.position.longitude * 1000).floor();
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final list = _authIndex[(la + dy) * 400000 + (ln + dx)];
        if (list == null) continue;
        for (final a in list) {
          if (haversine(a.position, c.position) < 80) return true;
        }
      }
    }
    return false;
  }

  List<Charger>? _visCache;
  Object? _visKey;

  /// Chargers passing the current filter (memoised per data version).
  List<Charger> get visibleChargers {
    final key = (chargersVersion, filter);
    if (_visCache != null && key == _visKey) return _visCache!;
    _visKey = key;
    return _visCache = _chargers.values.where(filter.matches).toList(growable: false);
  }
  bool isSaved(Charger c) => saved.any((s) => s.id == c.id);

  RangeResult? rangeResultFor(Charger c) {
    for (final r in rangeResults) {
      if (r.charger.id == c.id) return r;
    }
    return null;
  }

  // --------------------------------------------------------------- startup
  Future<void> init() async {
    await prefs.init();
    rangeKm = prefs.rangeKm ?? rangeKm;
    fullRangeKm = prefs.fullRangeKm ?? math.max(rangeKm, fullRangeKm);
    filter = filter.copyWith(showHome: prefs.showHome);
    useMiles = prefs.useMiles;
    reserve = prefs.reserve;
    saved = prefs.saved;
    mapStyle = MapStyle.values.firstWhere((s) => s.name == prefs.mapStyle, orElse: () => MapStyle.auto);
    appTheme = AppTheme.values.firstWhere((t) => t.name == prefs.appTheme, orElse: () => AppTheme.system);
    for (final c in saved) {
      _chargers[c.id] = c;
    }
    // Everything local loads before the first frame of the map, so it opens
    // populated instead of waiting on the network.
    final results = await Future.wait([_dataset.load(), _cache.load(), community.init().then((_) => null)]);
    curated = results[0] as List<Charger>;
    for (final c in curated) {
      _chargers[c.id] = c;
    }
    final cached = results[1] as List<Charger>;
    await _loadCommunityLocal();
    _rebuildAuthIndex();
    for (final c in cached) {
      if (!_duplicatesAuthoritative(c)) _chargers.putIfAbsent(c.id, () => c);
    }
    chargersVersion++;
    ready = true;
    notifyListeners();
    unawaited(refreshCommunity());
    await refreshLocationAccess();
  }

  Future<void> _loadCommunityLocal() async {
    if (community.isShared) return; // fetched from the server in refreshCommunity
    communityApproved = await community.fetchApproved();
    mySubmissions = await community.fetchMine();
    _applyCommunity();
  }

  void _applyCommunity() {
    _chargers.removeWhere((_, c) =>
        c.origin == ChargerOrigin.community || c.origin == ChargerOrigin.owner || c.origin == ChargerOrigin.pending);
    for (final c in communityApproved) {
      _chargers[c.id] = c;
    }
    for (final s in mySubmissions) {
      if (s.status == SubmissionStatus.pending) _chargers[s.charger.id] = s.charger;
    }
    _rebuildAuthIndex();
    _chargers.removeWhere((_, c) => _duplicatesAuthoritative(c));
    chargersVersion++;
  }

  /// Re-fetches published community chargers, this user's submissions and,
  /// for the owner, the review queue.
  Future<void> refreshCommunity() async {
    try {
      communityApproved = await community.fetchApproved();
      mySubmissions = await community.fetchMine();
      if (community.isOwner) pendingReview = await community.fetchPending();
      _applyCommunity();
      notifyListeners();
    } catch (e) {
      debugPrint('Community refresh failed: $e');
    }
  }

  /// Adds a charger: the owner publishes immediately, users submit for review.
  Future<String> addCharger(Charger c) async {
    communityBusy = true;
    notifyListeners();
    try {
      if (community.isOwner) {
        final out = await community.publish(c);
        communityApproved = [out, ...communityApproved.where((x) => x.id != out.id)];
        _applyCommunity();
        return 'Published — everyone can see it now.';
      }
      final sub = await community.submit(c);
      mySubmissions = [sub, ...mySubmissions];
      _applyCommunity();
      return community.isShared
          ? 'Thanks! It\'ll appear for everyone once it\'s approved.'
          : 'Saved. It\'s shown on your map as pending review.';
    } finally {
      communityBusy = false;
      notifyListeners();
    }
  }

  Future<void> approveSubmission(Submission s) async {
    await community.approve(s);
    await refreshCommunity();
    pendingReview = pendingReview.where((x) => x.id != s.id).toList();
    notifyListeners();
  }

  Future<void> rejectSubmission(Submission s) async {
    await community.reject(s);
    pendingReview = pendingReview.where((x) => x.id != s.id).toList();
    await refreshCommunity();
  }

  Future<void> removePublished(Charger c) async {
    await community.remove(c);
    communityApproved = communityApproved.where((x) => x.id != c.id).toList();
    if (selected?.id == c.id) closeDetail();
    _applyCommunity();
    notifyListeners();
  }

  Future<bool> ownerSignIn(String id, String secret) async {
    final ok = await community.ownerSignIn(id, secret);
    if (ok) await refreshCommunity();
    notifyListeners();
    return ok;
  }

  Future<void> ownerSignOut() async {
    await community.ownerSignOut();
    pendingReview = const [];
    notifyListeners();
  }

  Future<void> refreshLocationAccess({bool request = true}) async {
    access = await _location.ensureAccess(request: request);
    notifyListeners();
    if (access != LocationAccess.granted) return;
    final last = await _location.lastKnown();
    if (last != null && user == null) _applyPosition(last);
    _startStream();
    final cur = await _location.current();
    if (cur != null) _applyPosition(cur);
  }

  Future<void> openLocationSettings() => _location.openSettings(access);

  void _startStream({bool navigation = false}) {
    _posSub?.cancel();
    _posSub = _location.stream(navigation: navigation).listen(_applyPosition, onError: (_) {});
  }

  void _applyPosition(Position p) {
    final next = LatLng(p.latitude, p.longitude);
    final prev = user;
    user = next;
    accuracy = p.accuracy;
    speed = p.speed < 0 ? 0 : p.speed;
    if (p.heading >= 0 && speed > 1.2) {
      heading = p.heading;
    } else if (prev != null && haversine(prev, next) > 6) {
      heading = bearing(prev, next);
    }
    _onMoved();
    if (_driveOrigin == null || haversine(_driveOrigin!, next) > 300) _scheduleNearbyDrive();
    notifyListeners();
  }

  void _scheduleNearbyDrive() {
    _driveTimer?.cancel();
    _driveTimer = Timer(const Duration(milliseconds: 1200), _refreshNearbyDrive);
  }

  Future<void> _refreshNearbyDrive() async {
    final origin = user;
    if (origin == null || mode == AppMode.navigating || driveLoading) return;
    if (_driveOrigin == null || haversine(_driveOrigin!, origin) > 300) {
      driveInfo.clear();
      _driveOrigin = origin;
    }
    final targets = nearest(limit: 20).where((c) => !driveInfo.containsKey(c.id)).toList();
    if (targets.isEmpty) return;
    driveLoading = true;
    notifyListeners();
    try {
      final legs = await _routing.table(origin, targets.map((c) => c.position).toList());
      for (var i = 0; i < targets.length && i < legs.length; i++) {
        final l = legs[i];
        if (l != null) driveInfo[targets[i].id] = l;
      }
    } catch (_) {
      // The list falls back to straight-line distances.
    } finally {
      driveLoading = false;
      notifyListeners();
    }
  }

  // -------------------------------------------------------------- chargers
  Future<void> loadChargersFor(GeoBounds view, double zoom) async {
    if (zoom < 7.5) return; // MapLibre zoom (512px tiles)
    if (_loaded.any((b) => b.containsBounds(view))) return;
    // Fetch a padded area so small pans don't trigger new requests.
    var padded = _pad(view, 0.35);
    const maxSpan = 1.2;
    if (padded.north - padded.south > maxSpan || padded.east - padded.west > maxSpan) {
      final c = view.center;
      padded = GeoBounds(c.latitude - maxSpan / 2, c.longitude - maxSpan / 2, c.latitude + maxSpan / 2, c.longitude + maxSpan / 2);
    }
    final req = ++_chargerReq;
    loadingChargers = true;
    chargerError = null;
    notifyListeners();
    try {
      final list = await _chargerSvc.fetchInBounds(padded);
      if (req != _chargerReq) {
        _mergeChargers(list);
        return;
      }
      _mergeChargers(list);
      _loaded.add(padded);
      if (_loaded.length > 40) _loaded.removeAt(0);
      _scheduleNearbyDrive();
    } catch (_) {
      // Open data is a bonus on top of the bundled/community stations: only
      // surface an error when there's nothing at all to show in this area.
      final anyInView = _chargers.values.any((c) => view.contains(c.position));
      if (req == _chargerReq && !anyInView) chargerError = 'Couldn\'t load chargers here. Check your connection.';
    } finally {
      if (req == _chargerReq) loadingChargers = false;
      notifyListeners();
    }
  }

  // The area the map is showing (updated when the camera settles).
  GeoBounds? viewBounds;
  LatLng? viewCenter;
  double viewZoom = 12;

  /// True when the user has panned the map well away from themselves, so
  /// the list should show chargers in the visible area instead of "nearby".
  bool get browsingElsewhere {
    final c = viewCenter, u = user;
    if (c == null || viewZoom < 8) return false;
    if (u == null) return true;
    return haversine(c, u) > 4000 && !(viewBounds?.contains(u) ?? false);
  }

  List<Charger>? _areaCache;
  Object? _areaKey;

  /// Chargers inside the visible area, closest to its centre first.
  List<Charger> chargersInView({int limit = 40}) {
    final b = viewBounds, c = viewCenter;
    if (b == null || c == null) return const [];
    final key = (chargersVersion, filter, b.south, b.west, b.north, b.east);
    if (_areaCache != null && key == _areaKey) return _areaCache!;
    _areaKey = key;
    final list = visibleChargers.where((x) => b.contains(x.position)).toList()
      ..sort((a, z) => haversine(a.position, c).compareTo(haversine(z.position, c)));
    return _areaCache = list.take(limit).toList();
  }

  void setView(GeoBounds bounds, LatLng center, double zoom) {
    viewBounds = bounds;
    viewCenter = center;
    viewZoom = zoom;
    notifyListeners();
  }

  void retryChargers(GeoBounds view, double zoom) {
    _loaded.clear();
    loadChargersFor(view, zoom);
  }

  void _mergeChargers(List<Charger> list) {
    for (final c in list) {
      if (_duplicatesAuthoritative(c)) continue;
      _chargers[c.id] = c;
    }
    _cache.save(_chargers.values.where((c) => c.origin == ChargerOrigin.network));
    // Keep memory bounded on very long sessions.
    if (_chargers.length > 12000) {
      final keep = {...saved.map((s) => s.id), if (selected != null) selected!.id};
      final center = user ?? AppConfig.fallbackCenter;
      final sorted = _chargers.values.toList()
        ..sort((a, b) => haversine(a.position, center).compareTo(haversine(b.position, center)));
      _chargers
        ..clear()
        ..addEntries(sorted.take(8000).map((c) => MapEntry(c.id, c)));
      for (final s in saved) {
        if (keep.contains(s.id)) _chargers[s.id] = s;
      }
    }
    chargersVersion++;
  }

  GeoBounds _pad(GeoBounds b, double f) {
    return b.pad(f);
  }

  void setShowHome(bool v) {
    prefs.showHome = v;
    setFilter(filter.copyWith(showHome: v));
  }

  void setFilter(ChargerFilter f) {
    filter = f;
    chargersVersion++;
    _scheduleNearbyDrive();
    notifyListeners();
  }

  /// Chargers sorted by straight-line distance from the user (or [from]).
  List<Charger>? _nearCache;
  Object? _nearKey;

  List<Charger> nearest({LatLng? from, int limit = 30}) {
    final origin = from ?? user;
    // Memoised: rebuilt only when data, filter or position (~100 m) change.
    final key = (chargersVersion, filter, limit, origin == null ? null : ((origin.latitude * 1000).round(), (origin.longitude * 1000).round()));
    if (from == null && _nearCache != null && key == _nearKey) return _nearCache!;
    final out = _nearestUncached(origin, limit);
    if (from == null) {
      _nearKey = key;
      _nearCache = out;
    }
    return out;
  }

  List<Charger> _nearestUncached(LatLng? origin, int limit) {
    final list = visibleChargers;
    if (origin == null) return list.take(limit).toList();
    // Chargers loaded for a far-away view (e.g. before the first GPS fix)
    // aren't "nearby".
    final near = list.where((c) => haversine(c.position, origin) <= 300000).toList()
      ..sort((a, b) => haversine(a.position, origin).compareTo(haversine(b.position, origin)));
    return near.take(limit).toList();
  }

  // ----------------------------------------------------------------- range
  void setRange(double km) {
    rangeKm = km.clamp(AppConfig.minRangeKm, AppConfig.maxRangeKm).toDouble();
    prefs.rangeKm = rangeKm;
    notifyListeners();
  }

  void setUseMiles(bool v) {
    useMiles = v;
    prefs.useMiles = v;
    notifyListeners();
  }

  void setReserve(bool v) {
    reserve = v;
    prefs.reserve = v;
    notifyListeners();
  }

  Future<void> findInRange() async {
    final origin = user;
    if (origin == null) {
      rangeError = 'Turn on location so Volt knows where you are.';
      mode = AppMode.range;
      rangeResults = const [];
      notifyListeners();
      return;
    }
    mode = AppMode.range;
    rangeLoading = true;
    rangeError = null;
    rangeResults = const [];
    selected = null;
    route = null;
    progress = null;
    notifyListeners();

    final usable = usableRangeKm;
    try {
      // Grow the search radius until there are enough candidates.
      final radii = <double>{math.min(usable, 25), math.min(usable, 80), math.min(usable, 300)}.toList()..sort();
      var candidates = <Charger>[];
      // Chargers already known (Pakistan dataset, community, cache) within
      // reach. When there are plenty, skip the slow open-data lookup.
      final knownNearby = _chargers.values
          .where((c) => !c.isPending && filter.matches(c) && haversine(c.position, origin) <= usable * 1000)
          .length;
      var networkFailed = false;
      if (knownNearby < 25) {
        for (final r in radii) {
          List<Charger> found;
          try {
            found = await _chargerSvc.fetchAround(origin, r).timeout(const Duration(seconds: 18));
          } catch (_) {
            // Public servers busy: carry on with what we already have.
            networkFailed = true;
            break;
          }
          _mergeChargers(found);
          candidates = found.where(filter.matches).toList();
          if (candidates.length >= 40) break;
        }
      }
      // Include anything already loaded on the map within reach.
      final known = {for (final c in candidates) c.id};
      candidates.addAll(_chargers.values.where((c) =>
          !known.contains(c.id) && !c.isPending && filter.matches(c) && haversine(c.position, origin) <= usable * 1000));
      candidates.sort((a, b) => haversine(a.position, origin).compareTo(haversine(b.position, origin)));
      // Anything further than the range in a straight line can't be reached by road.
      candidates = candidates.where((c) => haversine(c.position, origin) <= usable * 1000).take(80).toList();
      if (candidates.isEmpty && networkFailed) {
        throw NetworkException('Charger database unreachable');
      }

      if (candidates.isEmpty) {
        rangeResults = const [];
        return;
      }

      List<DriveLeg?> legs;
      var estimated = false;
      try {
        legs = await _routing.table(origin, candidates.map((c) => c.position).toList());
      } catch (_) {
        estimated = true;
        legs = candidates.map((c) {
          final d = haversine(origin, c.position) * 1.3; // typical road detour factor
          return DriveLeg(d, d / 13.9); // ~50 km/h
        }).toList();
      }

      final results = <RangeResult>[];
      for (var i = 0; i < candidates.length; i++) {
        final leg = legs[i];
        if (leg == null) continue;
        final km = leg.meters / 1000;
        if (km > usable) continue;
        results.add(RangeResult(
          charger: candidates[i],
          driveMeters: leg.meters,
          driveSeconds: leg.seconds,
          arrivalRangeKm: rangeKm - km,
          estimated: estimated,
        ));
      }
      results.sort((a, b) => a.driveMeters.compareTo(b.driveMeters));
      rangeResults = results;
      if (!estimated) {
        if (_driveOrigin == null || haversine(_driveOrigin!, origin) > 300) driveInfo.clear();
        _driveOrigin = origin;
        for (final r in results) {
          driveInfo[r.charger.id] = DriveLeg(r.driveMeters, r.driveSeconds);
        }
      }
      rangeEstimated = estimated;
    } on NetworkException catch (_) {
      rangeError = 'Couldn\'t reach the charger database. Check your connection and try again.';
    } catch (_) {
      rangeError = 'Something went wrong while searching. Please try again.';
    } finally {
      rangeLoading = false;
      chargersVersion++;
      notifyListeners();
    }
  }

  void exitRange() {
    rangeResults = const [];
    rangeError = null;
    mode = AppMode.browse;
    chargersVersion++;
    notifyListeners();
  }

  // ------------------------------------------------------- selection/route
  AppMode _modeBeforeDetail = AppMode.browse;

  Future<void> selectCharger(Charger c) async {
    if (mode != AppMode.detail) _modeBeforeDetail = mode;
    selected = c;
    mode = AppMode.detail;
    route = null;
    progress = null;
    routeError = null;
    arrived = false;
    chargersVersion++;
    notifyListeners();
    await _computeRoute();
  }

  void closeDetail() {
    selected = null;
    route = null;
    progress = null;
    routeError = null;
    if (_modeBeforeDetail == AppMode.trip && trip != null) {
      // Back to the trip overview the user came from.
      mode = AppMode.trip;
      route = trip!.route;
    } else {
      mode = _modeBeforeDetail == AppMode.range && (rangeResults.isNotEmpty || rangeError != null)
          ? AppMode.range
          : AppMode.browse;
    }
    chargersVersion++;
    notifyListeners();
  }

  Future<void> retryRoute() => _computeRoute();

  Future<void> _computeRoute({bool silent = false}) async {
    final from = user, target = selected;
    if (from == null || target == null) {
      if (target != null && from == null) routeError = 'Turn on location to get directions.';
      notifyListeners();
      return;
    }
    if (routing) return;
    routing = true;
    _lastRouteAttempt = DateTime.now();
    if (!silent) routeError = null;
    notifyListeners();
    try {
      final h = mode == AppMode.navigating && speed > 2 ? heading : null;
      final t = trip;
      final plan = tripNav && t != null
          ? await _routing.routeVia([
              from,
              ...t.stops.skip(tripStopIndex).map((s) => s.charger.position),
              t.request.destination,
            ], heading: h)
          : await _routing.route(from, target.position, heading: h);
      if (selected?.id != target.id) return;
      route = plan;
      _routeOrigin = from;
      _lastRouteAt = DateTime.now();
      _offRouteHits = 0;
      routeError = null;
      _updateProgress();
    } on NetworkException catch (e) {
      if (!silent) routeError = e.message.startsWith('No driving') ? e.message : 'Couldn\'t get directions. Check your connection.';
    } catch (_) {
      if (!silent) routeError = 'Couldn\'t get directions right now.';
    } finally {
      routing = false;
      rerouting = false;
      notifyListeners();
    }
  }

  void _onMoved() {
    if (route == null) {
      // A charger is selected but routing failed or we had no fix yet — retry,
      // but not more than every 15 s so a dead network isn't hammered.
      final now = DateTime.now();
      if (selected != null && !routing && routeError != null && user != null &&
          now.difference(_lastRouteAttempt) > const Duration(seconds: 15)) {
        _computeRoute();
      }
      return;
    }
    _updateProgress();
    final p = progress;
    if (p == null) return;
    final since = DateTime.now().difference(_lastRouteAt);

    if (mode == AppMode.navigating) {
      final t = trip;
      if (tripNav && t != null && tripStopIndex < t.stops.length && !arrivedAtStop && user != null) {
        if (haversine(user!, t.stops[tripStopIndex].charger.position) < 70) {
          arrivedAtStop = true;
          return;
        }
      }
      if (p.remainingMeters < 30 && !arrived) {
        arrived = true;
        return;
      }
      if (p.offRouteMeters > math.max(45, accuracy * 1.5)) {
        _offRouteHits++;
        if (_offRouteHits >= 2 && since > const Duration(seconds: 6) && !routing) {
          rerouting = true;
          _computeRoute(silent: true);
        }
      } else {
        _offRouteHits = 0;
      }
    } else if (mode == AppMode.detail) {
      // Keep the preview fresh while the user is moving.
      final origin = _routeOrigin;
      if (origin != null && user != null && haversine(origin, user!) > 250 && since > const Duration(seconds: 20)) {
        _computeRoute(silent: true);
      }
    }
  }

  void _updateProgress() {
    final r = route, u = user;
    if (r == null || u == null || r.points.length < 2) {
      progress = null;
      return;
    }
    final snap = snapToPolyline(r.points, r.cumulative, u, hint: progress?.snapSegment ?? 0);
    final geomLen = math.max(r.geometryLength, 1.0);
    final remainingGeom = math.max(0.0, geomLen - snap.alongMeters);
    final remainingMeters = r.distanceMeters * (remainingGeom / geomLen);

    // Remaining time: proportional through the current step, then whole steps.
    var next = r.steps.length - 1;
    for (var i = 0; i < r.stepStarts.length; i++) {
      if (r.stepStarts[i] > snap.alongMeters + 5) {
        next = i;
        break;
      }
    }
    double remainingSeconds = 0;
    if (r.steps.isNotEmpty) {
      final cur = math.max(0, next - 1);
      final curStart = r.stepStarts[cur];
      final curEnd = cur + 1 < r.stepStarts.length ? r.stepStarts[cur + 1] : geomLen;
      final segLen = math.max(curEnd - curStart, 1.0);
      final frac = ((curEnd - snap.alongMeters) / segLen).clamp(0.0, 1.0);
      remainingSeconds = r.steps[cur].duration * frac;
      for (var i = cur + 1; i < r.steps.length; i++) {
        remainingSeconds += r.steps[i].duration;
      }
    } else {
      remainingSeconds = r.durationSeconds * (remainingGeom / geomLen);
    }

    progress = RouteProgress(
      remainingMeters: remainingMeters,
      remainingSeconds: remainingSeconds,
      nextStepIndex: next,
      distanceToNextStep: math.max(0, r.stepStarts.isEmpty ? remainingGeom : r.stepStarts[next] - snap.alongMeters),
      snapSegment: snap.segment,
      snappedPoint: snap.point,
      offRouteMeters: snap.offsetMeters,
    );
  }

  // ------------------------------------------------------------ navigation
  void startNavigation() {
    if (route == null || selected == null) return;
    mode = AppMode.navigating;
    arrived = false;
    _offRouteHits = 0;
    _startStream(navigation: true);
    WakelockPlus.enable().catchError((_) {});
    _updateProgress();
    notifyListeners();
  }

  void stopNavigation() {
    arrived = false;
    if (access == LocationAccess.granted) _startStream();
    WakelockPlus.disable().catchError((_) {});
    if (tripNav) {
      // Back to the trip overview.
      tripNav = false;
      arrivedAtStop = false;
      mode = AppMode.trip;
      selected = null;
      route = trip?.route;
      progress = null;
      chargersVersion++;
    } else {
      mode = AppMode.detail;
    }
    notifyListeners();
  }

  void finishNavigation() {
    final wasTrip = tripNav;
    stopNavigation();
    wasTrip ? exitTrip() : closeDetail();
  }

  // ------------------------------------------------------------------ trips
  void setFullRange(double km) {
    fullRangeKm = km.clamp(AppConfig.minRangeKm, AppConfig.maxRangeKm).toDouble();
    prefs.fullRangeKm = fullRangeKm;
    notifyListeners();
  }

  /// Plans a route from A to B with charging stops as needed.
  Future<void> planTrip(TripRequest req) async {
    lastTripRequest = req;
    setRange(req.startRangeKm);
    setFullRange(req.fullRangeKm);
    setReserve(req.reserve);
    mode = AppMode.trip;
    selected = null;
    rangeResults = const [];
    trip = null;
    route = null;
    progress = null;
    tripError = null;
    tripLoading = true;
    chargersVersion++;
    notifyListeners();
    try {
      trip = await _planner.plan(req, _chargers.values);
      route = trip!.route;
    } on NetworkException catch (_) {
      tripError = 'Couldn\'t plan the route. Check your connection and try again.';
    } catch (e) {
      debugPrint('Trip planning failed: $e');
      tripError = 'Couldn\'t plan this trip. Try a different destination.';
    } finally {
      tripLoading = false;
      notifyListeners();
    }
  }

  void exitTrip() {
    trip = null;
    tripError = null;
    tripNav = false;
    arrivedAtStop = false;
    route = null;
    progress = null;
    selected = null;
    mode = AppMode.browse;
    chargersVersion++;
    notifyListeners();
  }

  Charger _tripTarget(TripPlan t) => tripStopIndex < t.stops.length
      ? t.stops[tripStopIndex].charger
      : Charger(id: 'trip-destination', name: t.request.destinationName, position: t.request.destination, source: 'Trip');

  void startTripNavigation() {
    final t = trip;
    if (t == null) return;
    tripNav = true;
    tripStopIndex = 0;
    arrivedAtStop = false;
    selected = _tripTarget(t);
    route = t.route;
    mode = AppMode.navigating;
    arrived = false;
    _offRouteHits = 0;
    _startStream(navigation: true);
    WakelockPlus.enable().catchError((_) {});
    _updateProgress();
    // If the user isn't at the planned origin, route from where they are.
    final p = progress;
    if (p != null && p.offRouteMeters > 150) _computeRoute(silent: true);
    notifyListeners();
  }

  /// After charging at a stop, head for the next one (or the destination).
  void continueTrip() {
    final t = trip;
    if (t == null) return;
    tripStopIndex = math.min(tripStopIndex + 1, t.stops.length);
    arrivedAtStop = false;
    selected = _tripTarget(t);
    _computeRoute(silent: true);
    notifyListeners();
  }

  // ----------------------------------------------------------------- misc
  void setAppTheme(AppTheme t) {
    appTheme = t;
    prefs.appTheme = t.name;
    notifyListeners();
  }

  void setMapStyle(MapStyle s) {
    mapStyle = s;
    prefs.mapStyle = s.name;
    notifyListeners();
  }

  void toggleSaved(Charger c) {
    if (isSaved(c)) {
      saved = saved.where((s) => s.id != c.id).toList();
    } else {
      saved = [c, ...saved];
    }
    prefs.saved = saved;
    notifyListeners();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _driveTimer?.cancel();
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }
}
