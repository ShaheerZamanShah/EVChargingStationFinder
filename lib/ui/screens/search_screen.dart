import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../models/place.dart';
import '../../services/geocoding_service.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';

/// Result popped from [SearchScreen]: either a [Place] or a [Charger].
/// Popped when the user taps "Plan a trip" from search.
class PlanTripIntent {
  const PlanTripIntent();
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.title, this.placesFirst = false});

  /// When set, the screen is picking a trip endpoint (hint text + no
  /// "Plan a trip" shortcut).
  final String? title;
  final bool placesFirst;

  static Route<Object?> route({String? title, bool placesFirst = false}) => PageRouteBuilder<Object?>(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => SearchScreen(title: title, placesFirst: placesFirst),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
      );

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  final _geo = GeocodingService();
  Timer? _debounce;
  List<Place> _places = const [];
  bool _loading = false;
  String? _error;
  int _req = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    setState(() {});
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() {
        _places = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
  }

  Future<void> _search(String q) async {
    final id = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _geo.search(q, near: context.read<AppState>().user);
      if (!mounted || id != _req) return;
      setState(() => _places = res);
    } catch (_) {
      if (!mounted || id != _req) return;
      setState(() => _error = 'Search is unavailable right now.');
    } finally {
      if (mounted && id == _req) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _ctrl.text.trim().toLowerCase();
    final chargerMatches = q.length < 2
        ? <Charger>[]
        : (s.allChargers
                .where((c) => s.filter.showHome || !c.home)
                // Home chargers match only on what's shown (area), never on
                // the host's name or street address.
                .where((c) => c.home
                    ? c.displayName.toLowerCase().contains(q)
                    : c.name.toLowerCase().contains(q) ||
                        (c.operator?.toLowerCase().contains(q) ?? false) ||
                        (c.address?.toLowerCase().contains(q) ?? false))
                .toList()
              ..sort((a, b) => s.user == null ? 0 : haversine(a.position, s.user!).compareTo(haversine(b.position, s.user!))))
            .take(5)
            .toList();
    final suggestions = q.length < 2 ? s.saved.take(5).toList() : <Charger>[];

    return Scaffold(
      backgroundColor: VoltColors.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(children: [
              MapIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Back', size: 52, onTap: () => Navigator.of(context).pop()),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: VoltColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: VoltColors.volt.withValues(alpha: 0.5)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.search_rounded, color: VoltColors.text2),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onChanged: _onChanged,
                        onSubmitted: _search,
                        style: VoltText.body(16),
                        decoration: InputDecoration(
                          hintText: widget.title ?? 'Search places or chargers',
                          hintStyle: VoltText.body(16, color: VoltColors.text3),
                          border: InputBorder.none,
                          isCollapsed: true,
                        ),
                      ),
                    ),
                    if (_loading)
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    else if (_ctrl.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded, color: VoltColors.text2, size: 20),
                        onPressed: () {
                          _ctrl.clear();
                          _onChanged('');
                        },
                      ),
                  ]),
                ),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (widget.title == null && q.length < 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Semantics(
                      button: true,
                      label: 'Plan a trip with charging stops',
                      excludeSemantics: true,
                      child: Pressable(
                        onTap: () => Navigator.of(context).pop(const PlanTripIntent()),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: VoltColors.volt.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: VoltColors.volt.withValues(alpha: 0.45)),
                          ),
                          child: Row(children: [
                            const Icon(Icons.alt_route_rounded, color: VoltColors.volt),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Plan a trip', style: VoltText.body(15, weight: FontWeight.w700)),
                                Text('Route with charging stops for your range', style: VoltText.body(12.5, color: VoltColors.text2)),
                              ]),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: VoltColors.text2),
                          ]),
                        ),
                      ),
                    ),
                  ),
                if (widget.placesFirst && _places.isNotEmpty) ...[
                  _Header('Places'),
                  for (final p in _places)
                    _PlaceRow(
                      place: p,
                      distance: s.user == null ? null : Fmt.distance(haversine(s.user!, p.position), miles: s.useMiles),
                      onTap: () => Navigator.of(context).pop(p),
                    ),
                ],
                if (suggestions.isNotEmpty) ...[
                  _Header('Saved'),
                  for (final c in suggestions) ...[
                    ChargerTile(charger: c, onTap: () => Navigator.of(context).pop(c)),
                    const SizedBox(height: 10),
                  ],
                ],
                if (chargerMatches.isNotEmpty) ...[
                  _Header('Chargers'),
                  for (final c in chargerMatches) ...[
                    ChargerTile(
                      charger: c,
                      distance: s.user == null ? null : Fmt.distance(haversine(s.user!, c.position), miles: s.useMiles),
                      onTap: () => Navigator.of(context).pop(c),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                if (!widget.placesFirst && _places.isNotEmpty) ...[
                  _Header('Places'),
                  for (final p in _places)
                    _PlaceRow(
                      place: p,
                      distance: s.user == null ? null : Fmt.distance(haversine(s.user!, p.position), miles: s.useMiles),
                      onTap: () => Navigator.of(context).pop(p),
                    ),
                ],
                if (_error != null)
                  EmptyState(icon: Icons.wifi_off_rounded, title: 'No connection', message: _error!),
                if (q.length >= 2 && !_loading && _error == null && _places.isEmpty && chargerMatches.isEmpty)
                  const EmptyState(icon: Icons.search_off_rounded, title: 'No results', message: 'Try a different spelling or a nearby town.'),
                if (q.length < 2 && suggestions.isEmpty)
                  const EmptyState(
                    icon: Icons.travel_explore_rounded,
                    title: 'Where are you heading?',
                    message: 'Search a city, address or charging network to see stations there.',
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
        child: Text(text.toUpperCase(), style: VoltText.body(12, weight: FontWeight.w700, color: VoltColors.text3)),
      );
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place, required this.onTap, this.distance});

  final Place place;
  final VoidCallback onTap;
  final String? distance;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '${place.name}, ${place.subtitle}',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          scale: 0.985,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.place_outlined, color: VoltColors.text2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(15, weight: FontWeight.w600)),
                  if (place.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(place.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(12.5, color: VoltColors.text2)),
                  ],
                ]),
              ),
              if (distance != null) ...[
                const SizedBox(width: 8),
                Text(distance!, style: VoltText.body(12.5, color: VoltColors.text2)),
              ],
            ]),
          ),
        ),
      );
}
