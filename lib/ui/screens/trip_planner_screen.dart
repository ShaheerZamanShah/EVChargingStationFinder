import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../models/place.dart';
import '../../models/trip.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import 'search_screen.dart';

class _Endpoint {
  const _Endpoint(this.name, this.position, {this.isMyLocation = false});
  final String name;
  final LatLng? position;
  final bool isMyLocation;
}

/// "Plan a trip": where from, where to, and how much range — returns a
/// [TripRequest] for the planner.
class TripPlannerScreen extends StatefulWidget {
  const TripPlannerScreen({super.key, this.initialDestination});

  final Place? initialDestination;

  static Future<TripRequest?> open(BuildContext context, {Place? to}) => Navigator.of(context).push<TripRequest>(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, _, _) => TripPlannerScreen(initialDestination: to),
          transitionsBuilder: (_, a, _, child) => SlideTransition(
            position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: FadeTransition(opacity: a, child: child),
          ),
        ),
      );

  @override
  State<TripPlannerScreen> createState() => _TripPlannerScreenState();
}

class _TripPlannerScreenState extends State<TripPlannerScreen> {
  late final AppState s = context.read<AppState>();
  late _Endpoint _from = _Endpoint('Your location', s.user, isMyLocation: true);
  late _Endpoint? _to = widget.initialDestination == null
      ? (s.lastTripRequest == null ? null : _Endpoint(s.lastTripRequest!.destinationName, s.lastTripRequest!.destination))
      : _Endpoint(widget.initialDestination!.name, widget.initialDestination!.position);
  late double _range = s.rangeKm;
  late double _full = s.fullRangeKm;
  late bool _reserve = s.reserve;

  bool get _miles => s.useMiles;

  Future<_Endpoint?> _pick(String title) async {
    final res = await Navigator.of(context).push(SearchScreen.route(title: title, placesFirst: true));
    if (res is Place) return _Endpoint(res.name, res.position);
    if (res is Charger) return _Endpoint(res.name, res.position);
    return null;
  }

  void _swap() {
    HapticFeedback.selectionClick();
    final to = _to;
    if (to == null) return;
    setState(() {
      _to = _from.isMyLocation ? _Endpoint('Your location', s.user, isMyLocation: true) : _from;
      _from = to;
    });
  }

  String? get _problem {
    if (_from.position == null) return 'Turn on location or choose a starting point.';
    if (_to?.position == null) return null;
    return null;
  }

  void _submit() {
    final from = _from.position, to = _to?.position;
    if (from == null || to == null) return;
    Navigator.of(context).pop(TripRequest(
      origin: from,
      originName: _from.name,
      destination: to,
      destinationName: _to!.name,
      startRangeKm: _range,
      fullRangeKm: _full,
      reserve: _reserve,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final unit = Fmt.unit(_miles);
    final ready = _from.position != null && _to?.position != null;
    return Scaffold(
      backgroundColor: VoltColors.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(children: [
              MapIconButton(icon: Icons.close_rounded, tooltip: 'Close', size: 48, onTap: () => Navigator.of(context).pop()),
              const SizedBox(width: 14),
              Text('Plan a trip', style: VoltText.display(24, weight: FontWeight.w600)),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                // From / To card
                Container(
                  decoration: BoxDecoration(
                    color: VoltColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: VoltColors.line),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Column(children: [
                        _EndpointRow(
                          icon: Icons.my_location_rounded,
                          color: VoltColors.blue,
                          label: 'From',
                          value: _from.name,
                          placeholder: 'Choose a start',
                          onTap: () async {
                            final e = await _pick('Start from');
                            if (e != null) setState(() => _from = e);
                          },
                          trailing: _from.isMyLocation
                              ? null
                              : IconButton(
                                  tooltip: 'Use my location',
                                  icon: const Icon(Icons.gps_fixed_rounded, size: 20, color: VoltColors.text2),
                                  onPressed: () => setState(() => _from = _Endpoint('Your location', s.user, isMyLocation: true)),
                                ),
                        ),
                        const Divider(indent: 56),
                        _EndpointRow(
                          icon: Icons.place_rounded,
                          color: VoltColors.volt,
                          label: 'To',
                          value: _to?.name,
                          placeholder: 'Where are you going?',
                          onTap: () async {
                            final e = await _pick('Destination');
                            if (e != null) setState(() => _to = e);
                          },
                        ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: IconButton(
                        tooltip: 'Swap start and destination',
                        onPressed: _to == null ? null : _swap,
                        icon: const Icon(Icons.swap_vert_rounded, color: VoltColors.text),
                      ),
                    ),
                  ]),
                ),
                if (_problem != null) ...[
                  const SizedBox(height: 10),
                  Text(_problem!, style: VoltText.body(13, color: VoltColors.amber)),
                ],
                const SizedBox(height: 22),
                _RangeCard(
                  title: 'Range right now',
                  subtitle: 'As shown in your car',
                  km: _range,
                  miles: _miles,
                  min: AppConfig.minRangeKm,
                  max: AppConfig.maxRangeKm,
                  onChanged: (v) => setState(() {
                    _range = v;
                    if (_full < v) _full = v;
                  }),
                ),
                const SizedBox(height: 12),
                _RangeCard(
                  title: 'Range on a full charge',
                  subtitle: 'Used after each charging stop',
                  km: _full,
                  miles: _miles,
                  min: 80,
                  max: AppConfig.maxRangeKm,
                  onChanged: (v) => setState(() => _full = v < _range ? _range : v),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(color: VoltColors.surface, borderRadius: BorderRadius.circular(18)),
                  child: SwitchListTile(
                    value: _reserve,
                    onChanged: (v) => setState(() => _reserve = v),
                    title: Text('Keep a safety reserve', style: VoltText.body(14.5, weight: FontWeight.w600)),
                    subtitle: Text('Arrive everywhere with at least ${Fmt.rangeKm(_full * 0.1, miles: _miles)} to spare',
                        style: VoltText.body(12.5, color: VoltColors.text2, weight: FontWeight.w400)),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Volt routes you the fastest way and adds a charging stop only where your range needs one, picking the charger with the smallest detour (fast DC preferred). DC stops assume charging to 80%.',
                  style: VoltText.body(12.5, color: VoltColors.text3, weight: FontWeight.w400),
                ),
                const SizedBox(height: 8),
                Text('Units: $unit', style: VoltText.body(12, color: VoltColors.text3)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PrimaryButton(
              label: ready ? 'Plan trip' : 'Choose a destination',
              icon: Icons.alt_route_rounded,
              onTap: ready ? _submit : () async {
                final e = await _pick('Destination');
                if (e != null) setState(() => _to = e);
              },
            ),
          ),
        ]),
      ),
    );
  }
}

class _EndpointRow extends StatelessWidget {
  const _EndpointRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '$label: ${value ?? placeholder}',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
            child: Row(children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: VoltText.body(11.5, weight: FontWeight.w600, color: VoltColors.text3)),
                  const SizedBox(height: 2),
                  Text(
                    value ?? placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VoltText.body(15.5, weight: FontWeight.w600, color: value == null ? VoltColors.text3 : VoltColors.text),
                  ),
                ]),
              ),
              ?trailing,
            ]),
          ),
        ),
      );
}

class _RangeCard extends StatelessWidget {
  const _RangeCard({
    required this.title,
    required this.subtitle,
    required this.km,
    required this.miles,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final double km;
  final bool miles;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final v = Fmt.kmToUnit(km, miles);
    final lo = Fmt.kmToUnit(min, miles), hi = Fmt.kmToUnit(max, miles);
    void step(double d) {
      HapticFeedback.selectionClick();
      onChanged(Fmt.unitToKm((v + d).clamp(lo, hi), miles));
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      decoration: BoxDecoration(color: VoltColors.surface, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: VoltText.body(14.5, weight: FontWeight.w600)),
              Text(subtitle, style: VoltText.body(12.5, color: VoltColors.text2, weight: FontWeight.w400)),
            ]),
          ),
          IconButton(tooltip: 'Less', onPressed: () => step(-5), icon: const Icon(Icons.remove_rounded)),
          SizedBox(
            width: 92,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text('${v.round()}', style: VoltText.display(26)),
              const SizedBox(width: 3),
              Text(Fmt.unit(miles), style: VoltText.body(13, weight: FontWeight.w600, color: VoltColors.volt)),
            ]),
          ),
          IconButton(tooltip: 'More', onPressed: () => step(5), icon: const Icon(Icons.add_rounded)),
        ]),
        Slider(
          value: v.clamp(lo, hi),
          min: lo,
          max: hi,
          onChanged: (x) => onChanged(Fmt.unitToKm(x.roundToDouble(), miles)),
        ),
      ]),
    );
  }
}
