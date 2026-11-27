import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/route_plan.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';
import 'list_sheets.dart';

IconData maneuverIcon(RouteStep s) {
  final m = s.modifier ?? '';
  switch (s.type) {
    case 'arrive':
      return Icons.ev_station_rounded;
    case 'depart':
      return Icons.navigation_rounded;
    case 'roundabout':
    case 'rotary':
    case 'roundabout turn':
    case 'exit roundabout':
    case 'exit rotary':
      return m.contains('left') ? Icons.roundabout_left_rounded : Icons.roundabout_right_rounded;
    case 'merge':
      return Icons.merge_rounded;
    case 'fork':
      return m.contains('left') ? Icons.fork_left_rounded : Icons.fork_right_rounded;
    case 'on ramp':
    case 'off ramp':
      return m.contains('left') ? Icons.ramp_left_rounded : Icons.ramp_right_rounded;
  }
  return switch (m) {
    'uturn' => Icons.u_turn_left_rounded,
    'sharp right' => Icons.turn_sharp_right_rounded,
    'right' => Icons.turn_right_rounded,
    'slight right' => Icons.turn_slight_right_rounded,
    'sharp left' => Icons.turn_sharp_left_rounded,
    'left' => Icons.turn_left_rounded,
    'slight left' => Icons.turn_slight_left_rounded,
    _ => Icons.straight_rounded,
  };
}

class ManeuverCard extends StatelessWidget {
  const ManeuverCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.route, p = s.progress;
    if (r == null || r.steps.isEmpty) return const SizedBox.shrink();
    final idx = (p?.nextStepIndex ?? 0).clamp(0, r.steps.length - 1);
    final step = r.steps[idx];
    final then = idx + 1 < r.steps.length ? r.steps[idx + 1] : null;
    final dist = p?.distanceToNextStep ?? step.distance;
    final (num, unit) = Fmt.distanceParts(dist, miles: s.useMiles);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        liveRegion: true,
        label: 'In $num $unit, ${step.instruction}',
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.fromLTRB(16, 16, 18, 16),
          decoration: BoxDecoration(
            color: s.rerouting ? VoltColors.amber : VoltColors.volt,
            borderRadius: BorderRadius.circular(24),
            boxShadow: floatingShadow,
          ),
          child: Row(children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: VoltColors.onVolt.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: s.rerouting
                    ? const Padding(
                        key: ValueKey('rr'),
                        padding: EdgeInsets.all(17),
                        child: CircularProgressIndicator(strokeWidth: 2.6, color: VoltColors.onVolt),
                      )
                    : Icon(maneuverIcon(step), key: ValueKey('$idx'), size: 36, color: VoltColors.onVolt),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: s.rerouting
                  ? Text('Rerouting…', style: VoltText.display(24, color: VoltColors.onVolt))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Text(num, style: VoltText.display(32, color: VoltColors.onVolt)),
                        const SizedBox(width: 4),
                        Text(unit, style: VoltText.display(18, weight: FontWeight.w600, color: VoltColors.onVolt)),
                      ]),
                      const SizedBox(height: 2),
                      Text(step.instruction,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VoltText.body(16, weight: FontWeight.w600, color: VoltColors.onVolt)),
                    ]),
            ),
          ]),
        ),
      ),
      if (then != null && !s.rerouting)
        Container(
          margin: const EdgeInsets.only(left: 14),
          padding: const EdgeInsets.fromLTRB(12, 7, 14, 8),
          decoration: const BoxDecoration(
            color: VoltColors.voltDeep,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Then', style: VoltText.body(12.5, weight: FontWeight.w600, color: VoltColors.volt)),
            const SizedBox(width: 6),
            Icon(maneuverIcon(then), size: 16, color: VoltColors.volt),
          ]),
        ),
    ]);
  }
}

class NavigationPanel extends StatelessWidget {
  const NavigationPanel({super.key, required this.onEnd, required this.onOverview});

  final VoidCallback onEnd;
  final VoidCallback onOverview;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.selected;
    final p = s.progress;
    final r = s.route;
    if (c == null || r == null) return const SizedBox.shrink();
    final remM = p?.remainingMeters ?? r.distanceMeters;
    final remS = p?.remainingSeconds ?? r.durationSeconds;
    final eta = DateTime.now().add(Duration(seconds: remS.round()));
    final arrivalKm = s.rangeResults.isNotEmpty ? s.rangeKm - remM / 1000 : null;

    return Container(
      decoration: sheetDecoration,
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.paddingOf(context).bottom),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: s.arrived
            ? Column(key: const ValueKey('arrived'), mainAxisSize: MainAxisSize.min, children: [
                const SheetHandle(),
                const SizedBox(height: 8),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(color: VoltColors.volt.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: const Icon(Icons.ev_station_rounded, color: VoltColors.volt, size: 32),
                ),
                const SizedBox(height: 12),
                Text('You\'ve arrived', style: VoltText.display(24, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(c.name, textAlign: TextAlign.center, style: VoltText.body(14, color: VoltColors.text2)),
                const SizedBox(height: 18),
                PrimaryButton(label: 'Done', icon: Icons.check_rounded, onTap: s.finishTrip),
              ])
            : Column(key: const ValueKey('nav'), mainAxisSize: MainAxisSize.min, children: [
                const SheetHandle(),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: Semantics(
                      label: '${Fmt.duration(remS)} remaining, ${Fmt.distance(remM, miles: s.useMiles)}, arriving ${Fmt.clock(eta)}',
                      excludeSemantics: true,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                          Text(Fmt.duration(remS), style: VoltText.display(30, color: VoltColors.volt)),
                          const SizedBox(width: 10),
                          Text(Fmt.distance(remM, miles: s.useMiles), style: VoltText.display(17, weight: FontWeight.w600)),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                          [
                            'Arrive ${Fmt.clock(eta)}',
                            if (arrivalKm != null) '~${Fmt.rangeKm(arrivalKm.clamp(0, 9999), miles: s.useMiles)} left',
                          ].join(' · '),
                          style: VoltText.body(13.5, color: VoltColors.text2),
                        ),
                      ]),
                    ),
                  ),
                  MapIconButton(icon: Icons.alt_route_rounded, tooltip: 'Route overview', background: VoltColors.surface2, size: 52, onTap: onOverview),
                  const SizedBox(width: 10),
                  Semantics(
                    button: true,
                    label: 'End navigation',
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: onEnd,
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        decoration: BoxDecoration(color: VoltColors.red, borderRadius: BorderRadius.circular(VoltRadii.md)),
                        alignment: Alignment.center,
                        child: Text('End', style: VoltText.body(15, weight: FontWeight.w700, color: const Color(0xFF1A0606))),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(VoltRadii.md)),
                  child: Row(children: [
                    ChargerAvatarSmall(color: VoltColors.volt),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(14, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(chargerSummary(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(12.5, color: VoltColors.text2)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Row(children: [
                      Container(width: 7, height: 7, decoration: const BoxDecoration(color: VoltColors.volt, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Live', style: VoltText.body(12, weight: FontWeight.w700, color: VoltColors.volt)),
                    ]),
                  ]),
                ),
              ]),
      ),
    );
  }
}

class ChargerAvatarSmall extends StatelessWidget {
  const ChargerAvatarSmall({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
        child: Icon(Icons.bolt_rounded, color: color, size: 20),
      );
}
