import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/geo.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../services/location_service.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';

BoxDecoration get sheetDecoration => BoxDecoration(
      color: VoltColors.surface,
      borderRadius: BorderRadius.vertical(top: Radius.circular(VoltRadii.xl)),
      border: Border(top: BorderSide(color: VoltColors.line)),
      boxShadow: [BoxShadow(color: Color(VoltColors.isDark ? 0x80000000 : 0x1F000000), blurRadius: 40, offset: Offset(0, -12))],
    );

/// Browse mode: nearby chargers, closest first.
class NearbySheetContent extends StatelessWidget {
  const NearbySheetContent({super.key, required this.scroll, required this.onSelect, required this.onFindRange});

  final ScrollController scroll;
  final ValueChanged<Charger> onSelect;
  final VoidCallback onFindRange;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final user0 = s.user;
    // Panned away from yourself? List what's on screen, nearest the middle
    // first, so the sheet follows the map as you explore.
    final area = s.browsingElsewhere;
    final List<Charger> list;
    if (area) {
      list = s.chargersInView(limit: 40);
    } else {
      // Closest by road once driving distances are known (else ~straight line).
      list = [...s.nearest(limit: 40)];
      if (user0 != null) {
        double key(Charger c) => s.driveInfo[c.id]?.meters ?? haversine(user0, c.position) * 1.35;
        list.sort((a, b) => key(a).compareTo(key(b)));
      }
    }
    final user = s.user;

    return Container(
      decoration: sheetDecoration,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          const SliverToBoxAdapter(child: SheetHandle()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      area ? 'In this area' : (user == null ? 'Chargers on the map' : 'Nearby chargers'),
                      key: ValueKey(area),
                      style: VoltText.display(21, weight: FontWeight.w600),
                    ),
                  ),
                ),
                if (s.loadingChargers)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  Text(area || user == null ? '${list.length}${list.length == 40 ? '+' : ''} on map' : '${list.length} nearby',
                      style: VoltText.body(13, color: VoltColors.text2)),
              ]),
            ),
          ),
          if (list.isEmpty && s.loadingChargers)
            SliverList.separated(
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, _) => const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: ChargerTileSkeleton()),
            )
          else if (list.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.ev_station_outlined,
                title: s.filter.isEmpty ? 'No chargers in view' : 'No chargers match your filters',
                message: s.filter.isEmpty
                    ? 'Move or zoom the map to explore, or search for a place.'
                    : 'Try removing a filter to see more stations.',
                action: s.filter.isEmpty
                    ? null
                    : SecondaryButton(label: 'Clear filters', onTap: () => s.setFilter(s.filter.cleared())),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final c = list[i];
                  final leg = area ? null : s.driveInfo[c.id];
                  final straight = user == null ? null : haversine(user, c.position);
                  return ChargerTile(
                    charger: c,
                    onTap: () => onSelect(c),
                    distance: leg != null
                        ? Fmt.distance(leg.meters, miles: s.useMiles)
                        : straight != null
                            ? '≈ ${Fmt.distance(straight, miles: s.useMiles)}'
                            : null,
                    duration: leg != null ? Fmt.duration(leg.seconds) : null,
                    loadingDrive: !area && leg == null && straight != null && s.driveLoading,
                    footnote: c.isPending ? 'Your suggestion — pending review' : null,
                    footnoteColor: VoltColors.amber,
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 18, 16, 18 + MediaQuery.paddingOf(context).bottom),
              child: Text(
                'Charger data: ${s.allChargers.isNotEmpty ? s.allChargers.first.source : 'OpenStreetMap'} contributors. Always check on-site availability.',
                textAlign: TextAlign.center,
                style: VoltText.body(11.5, color: VoltColors.text3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Range mode: chargers reachable on the remaining range.
class RangeSheetContent extends StatefulWidget {
  const RangeSheetContent({super.key, required this.scroll, required this.onSelect, required this.onEdit});

  final ScrollController scroll;
  final ValueChanged<Charger> onSelect;
  final VoidCallback onEdit;

  @override
  State<RangeSheetContent> createState() => _RangeSheetContentState();
}

class _RangeSheetContentState extends State<RangeSheetContent> {
  bool _byPower = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final results = [...s.rangeResults];
    if (_byPower) results.sort((a, b) => (b.charger.maxPowerKw ?? 0).compareTo(a.charger.maxPowerKw ?? 0));
    final rankOf = {for (var i = 0; i < s.rangeResults.length; i++) s.rangeResults[i].charger.id: i + 1};

    Widget body;
    if (s.rangeLoading) {
      body = SliverList.separated(
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: ChargerTileSkeleton()),
      );
    } else if (s.rangeError != null) {
      body = SliverToBoxAdapter(
        child: EmptyState(
          icon: s.access == LocationAccess.granted ? Icons.wifi_off_rounded : Icons.location_off_outlined,
          title: s.access == LocationAccess.granted ? 'Search failed' : 'Location needed',
          message: s.rangeError!,
          action: s.access == LocationAccess.granted
              ? SecondaryButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: s.findInRange)
              : SecondaryButton(label: 'Enable location', icon: Icons.my_location_rounded, onTap: s.openLocationSettings),
        ),
      );
    } else if (results.isEmpty) {
      body = SliverToBoxAdapter(
        child: EmptyState(
          icon: Icons.battery_alert_rounded,
          title: 'Nothing within ${Fmt.rangeKm(s.usableRangeKm, miles: s.useMiles)}',
          message: s.filter.isEmpty
              ? 'No charging stations are reachable by road on your usable range. Check the range you entered.'
              : 'No stations match your filters within reach. Try clearing filters.',
          action: SecondaryButton(label: 'Adjust range', icon: Icons.tune_rounded, onTap: widget.onEdit),
        ),
      );
    } else {
      body = SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: results.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final r = results[i];
            final left = r.arrivalRangeKm;
            final tight = left < s.rangeKm * 0.15;
            return ChargerTile(
              charger: r.charger,
              rank: rankOf[r.charger.id],
              highlight: i == 0 && !_byPower,
              onTap: () => widget.onSelect(r.charger),
              distance: '${r.estimated ? '≈ ' : ''}${Fmt.distance(r.driveMeters, miles: s.useMiles)}',
              duration: Fmt.duration(r.driveSeconds),
              footnote: 'Arrive with ~${Fmt.rangeKm(left, miles: s.useMiles)} left',
              footnoteColor: tight ? VoltColors.amber : VoltColors.volt,
            );
          },
        ),
      );
    }

    return Container(
      decoration: sheetDecoration,
      child: CustomScrollView(
        controller: widget.scroll,
        slivers: [
          const SliverToBoxAdapter(child: SheetHandle()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Row(children: [
                Expanded(
                  child: Text(
                    s.rangeLoading ? 'Checking road distances…' : (_byPower ? 'Most powerful first' : 'Closest first'),
                    style: VoltText.display(19, weight: FontWeight.w600),
                  ),
                ),
                if (!s.rangeLoading && results.length > 1) ...[
                  _SortChip(label: 'Distance', selected: !_byPower, onTap: () => setState(() => _byPower = false)),
                  const SizedBox(width: 6),
                  _SortChip(label: 'Power', selected: _byPower, onTap: () => setState(() => _byPower = true)),
                ],
              ]),
            ),
          ),
          if (s.rangeEstimated && results.isNotEmpty && !s.rangeLoading)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Text('Routing server unavailable — distances are estimates.',
                    style: VoltText.body(12.5, color: VoltColors.amber)),
              ),
            ),
          body,
          SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: 'Sort by $label',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected ? VoltColors.text : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: selected ? VoltColors.text : VoltColors.lineStrong),
            ),
            alignment: Alignment.center,
            child: Text(label, style: VoltText.body(12.5, weight: FontWeight.w600, color: selected ? VoltColors.bg : VoltColors.text)),
          ),
        ),
      );
}
