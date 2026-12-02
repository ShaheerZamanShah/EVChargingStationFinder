import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import 'common.dart';

String chargerSummary(Charger c) {
  final parts = <String>[];
  final p = c.maxPowerKw;
  if (p != null) parts.add(Fmt.power(p));
  final plugs = c.plugTypes.where((t) => t != PlugType.other).map((t) => t.label).toList();
  if (plugs.isNotEmpty) parts.add(plugs.take(2).join(', '));
  if (parts.isEmpty) parts.add(c.hasDc ? 'DC charging' : 'Charging point');
  if (c.totalPoints > 1) parts.add('${c.totalPoints} points');
  return parts.join(' · ');
}

class ChargerTile extends StatelessWidget {
  const ChargerTile({
    super.key,
    required this.charger,
    required this.onTap,
    this.distance,
    this.duration,
    this.loadingDrive = false,
    this.rank,
    this.highlight = false,
    this.footnote,
    this.footnoteColor,
  });

  final Charger charger;
  final VoidCallback onTap;
  final String? distance;
  final String? duration;
  final bool loadingDrive;
  final int? rank;
  final bool highlight;
  final String? footnote;
  final Color? footnoteColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: [charger.displayName, chargerSummary(charger), ?distance, ?duration, ?footnote].join(', '),
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: highlight ? VoltColors.volt.withValues(alpha: 0.08) : VoltColors.surface2,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: highlight ? VoltColors.volt : VoltColors.line, width: highlight ? 1.5 : 1),
          ),
          child: Row(children: [
            rank != null
                ? Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: highlight ? VoltColors.volt : VoltColors.volt.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: Text('$rank', style: VoltText.display(16, color: highlight ? VoltColors.onVolt : VoltColors.volt)),
                  )
                : ChargerAvatar(charger: charger),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(charger.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: VoltText.body(15, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(
                  (charger.home ? ['Private residence', chargerSummary(charger)] : [if (charger.address != null) charger.address!, chargerSummary(charger)]).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VoltText.body(12.5, color: VoltColors.text2),
                ),
                if (footnote != null) ...[
                  const SizedBox(height: 3),
                  Text(footnote!, style: VoltText.body(12.5, weight: FontWeight.w600, color: footnoteColor ?? VoltColors.volt)),
                ],
              ]),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (distance != null) Text(distance!, style: VoltText.display(16)),
              const SizedBox(height: 4),
              if (loadingDrive)
                const ShimmerBar(width: 38, height: 11)
              else if (duration != null)
                Text(duration!, style: VoltText.body(12.5, color: VoltColors.text2)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class ChargerTileSkeleton extends StatelessWidget {
  const ChargerTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(18)),
        child: const Row(children: [
          ShimmerBar(width: 44, height: 44, radius: 14),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ShimmerBar(width: 170, height: 14),
              SizedBox(height: 8),
              ShimmerBar(width: 120, height: 11),
            ]),
          ),
          ShimmerBar(width: 44, height: 16),
        ]),
      );
}
