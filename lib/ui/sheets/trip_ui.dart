import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/trip.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';
import 'list_sheets.dart';

String _fmtTotal(double seconds) => Fmt.duration(seconds);

class TripHeader extends StatelessWidget {
  const TripHeader({super.key, required this.onBack, required this.onEdit});

  final VoidCallback onBack;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final req = context.select((AppState s) => s.lastTripRequest);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: VoltColors.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(VoltRadii.lg),
        border: Border.all(color: VoltColors.line),
        boxShadow: floatingShadow,
      ),
      child: Row(children: [
        MapIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Close trip', size: 44, background: VoltColors.surface2, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.trip_origin_rounded, size: 12, color: VoltColors.blue),
              const SizedBox(width: 6),
              Expanded(child: Text(req?.originName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(13, color: VoltColors.text2))),
            ]),
            const SizedBox(height: 3),
            Row(children: [
              const Icon(Icons.place_rounded, size: 13, color: VoltColors.volt),
              const SizedBox(width: 5),
              Expanded(
                child: Text(req?.destinationName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(15, weight: FontWeight.w700)),
              ),
            ]),
          ]),
        ),
        Semantics(
          button: true,
          label: 'Edit trip',
          excludeSemantics: true,
          child: Pressable(
            onTap: onEdit,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: VoltColors.volt.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(VoltRadii.sm)),
              alignment: Alignment.center,
              child: Text('Edit', style: VoltText.body(13.5, weight: FontWeight.w700, color: VoltColors.volt)),
            ),
          ),
        ),
      ]),
    );
  }
}

class TripSheetContent extends StatelessWidget {
  const TripSheetContent({super.key, required this.scroll, required this.onFocus, required this.onStart, required this.onEdit});

  final ScrollController scroll;
  final ValueChanged<LatLng> onFocus;
  final VoidCallback onStart;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = s.trip;
    final miles = s.useMiles;

    final List<Widget> body;
    if (s.tripLoading) {
      body = [
        Text('Planning your trip…', style: VoltText.display(20, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text('Finding the fastest route and the best charging stops for your range.',
            style: VoltText.body(13.5, color: VoltColors.text2, weight: FontWeight.w400)),
        const SizedBox(height: 18),
        const ChargerTileSkeleton(),
        const SizedBox(height: 10),
        const ChargerTileSkeleton(),
      ];
    } else if (s.tripError != null || t == null) {
      body = [
        EmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Couldn\'t plan this trip',
          message: s.tripError ?? 'Something went wrong.',
          action: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SecondaryButton(label: 'Edit trip', icon: Icons.tune_rounded, onTap: onEdit),
            const SizedBox(width: 10),
            SecondaryButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              onTap: s.lastTripRequest == null ? null : () => s.planTrip(s.lastTripRequest!),
            ),
          ]),
        ),
      ];
    } else {
      final eta = DateTime.now().add(Duration(seconds: t.totalSeconds.round()));
      body = [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(_fmtTotal(t.totalSeconds), style: VoltText.display(30, color: VoltColors.volt)),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(Fmt.distance(t.route.distanceMeters, miles: miles), style: VoltText.display(17, weight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            'Arrive ${Fmt.clock(eta)}',
            t.needsCharging
                ? '${t.stops.length} charging stop${t.stops.length == 1 ? '' : 's'} · ${Fmt.duration(t.chargeMinutes * 60)} charging'
                : 'No charging needed',
          ].join(' · '),
          style: VoltText.body(13.5, color: VoltColors.text2),
        ),
        if (t.warning != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: VoltColors.amber.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(VoltRadii.md),
              border: Border.all(color: VoltColors.amber.withValues(alpha: 0.4)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, color: VoltColors.amber, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(t.warning!, style: VoltText.body(13, color: VoltColors.text))),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        PrimaryButton(label: 'Start navigation', icon: Icons.navigation_rounded, onTap: onStart),
        const SizedBox(height: 20),
        _Timeline(trip: t, miles: miles, onFocus: onFocus),
        const SizedBox(height: 8),
        Text(
          'Charging times are estimates (${t.stops.any((x) => x.charger.hasDc) ? 'DC stops to 80%' : 'AC to full'}). Check charger availability before you set off.',
          style: VoltText.body(11.5, color: VoltColors.text3),
        ),
      ];
    }

    return Container(
      decoration: sheetDecoration,
      child: ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(context).bottom),
        children: [const SheetHandle(), const SizedBox(height: 8), ...body],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.trip, required this.miles, required this.onFocus});

  final TripPlan trip;
  final bool miles;
  final ValueChanged<LatLng> onFocus;

  @override
  Widget build(BuildContext context) {
    final r = trip.request;
    final rows = <Widget>[
      _Node(
        icon: Icons.trip_origin_rounded,
        color: VoltColors.blue,
        title: r.originName,
        subtitle: 'Start with ${Fmt.rangeKm(r.startRangeKm, miles: miles)}',
        onTap: () => onFocus(r.origin),
      ),
    ];
    for (var i = 0; i < trip.stops.length; i++) {
      final st = trip.stops[i];
      rows.add(_Leg(meters: st.legMeters, seconds: st.legSeconds, miles: miles));
      rows.add(_Node(
        number: i + 1,
        color: st.arriveRangeKm < 0 ? VoltColors.red : VoltColors.volt,
        title: st.charger.displayName,
        subtitle: chargerSummary(st.charger),
        detail:
            'Arrive with ~${Fmt.rangeKm(st.arriveRangeKm.clamp(0, 9999), miles: miles)} · charge ~${Fmt.duration(st.chargeMinutes * 60)} to ${Fmt.rangeKm(st.departRangeKm, miles: miles)}'
            '${st.detourKm >= 1 ? ' · +${st.detourKm.round()} km detour' : ''}',
        detailColor: st.arriveRangeKm < r.fullRangeKm * 0.1 ? VoltColors.amber : VoltColors.volt,
        onTap: () => onFocus(st.charger.position),
      ));
    }
    rows.add(_Leg(meters: trip.finalLegMeters, seconds: trip.finalLegSeconds, miles: miles));
    rows.add(_Node(
      icon: Icons.flag_rounded,
      color: trip.arrivalRangeKm < 0 ? VoltColors.red : VoltColors.text,
      title: r.destinationName,
      subtitle: 'Arrive with ~${Fmt.rangeKm(trip.arrivalRangeKm.clamp(0, 9999), miles: miles)}',
      onTap: () => onFocus(r.destination),
      last: true,
    ));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _Node extends StatelessWidget {
  const _Node({
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.icon,
    this.number,
    this.detail,
    this.detailColor = VoltColors.volt,
    this.last = false,
  });

  final IconData? icon;
  final int? number;
  final Color color;
  final String title;
  final String subtitle;
  final String? detail;
  final Color detailColor;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final isStop = number != null;
    return Semantics(
      button: true,
      label: '$title. $subtitle. ${detail ?? ''}',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: isStop
              ? BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(18), border: Border.all(color: VoltColors.line))
              : null,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isStop ? color : color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(isStop ? 12 : 18),
              ),
              alignment: Alignment.center,
              child: isStop
                  ? Text('$number', style: VoltText.display(16, color: VoltColors.onVolt))
                  : Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: VoltText.body(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(12.5, color: VoltColors.text2)),
                if (detail != null) ...[
                  const SizedBox(height: 4),
                  Text(detail!, style: VoltText.body(12.5, weight: FontWeight.w600, color: detailColor)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Leg extends StatelessWidget {
  const _Leg({required this.meters, required this.seconds, required this.miles});

  final double meters;
  final double seconds;
  final bool miles;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 29),
        child: Row(children: [
          Container(width: 2, height: 34, color: VoltColors.lineStrong),
          const SizedBox(width: 22),
          Icon(Icons.directions_car_rounded, size: 15, color: VoltColors.text3),
          const SizedBox(width: 6),
          Text('${Fmt.distance(meters, miles: miles)} · ${Fmt.duration(seconds)}', style: VoltText.body(12.5, color: VoltColors.text3)),
        ]),
      );
}

/// Numbered charging stops and the destination flag on the map.
class TripStopsLayer extends StatelessWidget {
  const TripStopsLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final (mode, trip, nav) = context.select((AppState s) => (s.mode, s.trip, s.tripNav));
    if (trip == null || !(mode == AppMode.trip || (mode == AppMode.navigating && nav))) return const SizedBox.shrink();
    final markers = <Marker>[
      Marker(
        point: trip.request.destination,
        width: 44,
        height: 52,
        alignment: Alignment.topCenter,
        child: const _DestinationPin(),
      ),
      for (var i = 0; i < trip.stops.length; i++)
        Marker(
          point: trip.stops[i].charger.position,
          width: 64,
          height: 50,
          alignment: Alignment.topCenter,
          rotate: true,
          child: _StopPin(number: i + 1),
        ),
    ];
    if (mode == AppMode.trip) {
      markers.insert(
        0,
        Marker(
          point: trip.request.origin,
          width: 22,
          height: 22,
          child: Container(
            decoration: BoxDecoration(color: VoltColors.bg, shape: BoxShape.circle, border: Border.all(color: VoltColors.blue, width: 4)),
          ),
        ),
      );
    }
    return MarkerLayer(markers: markers, rotate: true);
  }
}

class _StopPin extends StatelessWidget {
  const _StopPin({required this.number});
  final int number;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: 32,
            padding: const EdgeInsets.fromLTRB(7, 0, 11, 0),
            decoration: BoxDecoration(
              color: VoltColors.volt,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: VoltColors.onVolt, width: 2),
              boxShadow: [BoxShadow(color: VoltColors.volt.withValues(alpha: 0.3), spreadRadius: 4)],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.ev_station_rounded, size: 17, color: VoltColors.onVolt),
              const SizedBox(width: 2),
              Text('$number', style: VoltText.display(14, color: VoltColors.onVolt)),
            ]),
          ),
          Container(width: 3, height: 8, color: VoltColors.volt),
        ]),
      );
}

class _DestinationPin extends StatelessWidget {
  const _DestinationPin();

  @override
  Widget build(BuildContext context) => const Align(
        alignment: Alignment.bottomCenter,
        child: Icon(Icons.location_on_rounded, size: 46, color: VoltColors.red, shadows: [Shadow(color: Colors.black54, blurRadius: 6)]),
      );
}
