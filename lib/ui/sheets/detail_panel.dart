import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import 'list_sheets.dart';

class ChargerDetailPanel extends StatelessWidget {
  const ChargerDetailPanel({super.key, required this.onStart, required this.maxHeight, this.onPlanTrip});

  final VoidCallback onStart;

  /// Called when the charger is beyond the current range.
  final ValueChanged<Charger>? onPlanTrip;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.selected;
    if (c == null) return const SizedBox.shrink();
    final route = s.route;
    final prog = s.progress;
    final range = s.rangeResultFor(c);
    final distM = prog?.remainingMeters ?? route?.distanceMeters ?? range?.driveMeters;
    final timeS = prog?.remainingSeconds ?? route?.durationSeconds ?? range?.driveSeconds;
    final loading = s.routing && route == null;
    final arrivalKm = distM != null && (range != null || s.rangeResults.isNotEmpty) ? s.rangeKm - distM / 1000 : null;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        decoration: sheetDecoration,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const SheetHandle(),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (c.origin != ChargerOrigin.network) _OriginBadge(origin: c.origin) else StatusBadge(status: c.status),
              if (c.operator != null || c.open247)
                Text(
                  [if (c.operator != null) c.operator!, if (c.open247) 'Open 24/7'].join(' · '),
                  style: VoltText.body(12.5, color: VoltColors.text2),
                ),
            ]),
            const SizedBox(height: 10),
            Text(c.displayName, style: VoltText.display(24, weight: FontWeight.w600)),
            if (c.home) ...[
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.home_outlined, size: 16, color: VoltColors.text2)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Hosted at a private residence. Please be considerate and arrange access with the host.',
                    style: VoltText.body(12.5, color: VoltColors.text2, weight: FontWeight.w400),
                  ),
                ),
              ]),
            ],
            if (c.address != null) ...[
              const SizedBox(height: 4),
              Text(c.displayAddress!, style: VoltText.body(14, color: VoltColors.text2, weight: FontWeight.w400)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: StatTile(
                  label: 'Distance',
                  value: distM == null ? '—' : Fmt.distance(distM, miles: s.useMiles),
                  loading: loading && distM == null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  label: 'Drive time',
                  value: timeS == null ? '—' : Fmt.duration(timeS),
                  loading: loading && timeS == null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: arrivalKm != null
                    ? StatTile(label: 'On arrival', value: Fmt.rangeKm(arrivalKm.clamp(0, 9999), miles: s.useMiles), highlight: true)
                    : StatTile(
                        label: 'Arrive at',
                        value: timeS == null ? '—' : Fmt.clock(DateTime.now().add(Duration(seconds: timeS.round()))),
                        loading: loading && timeS == null,
                      ),
              ),
            ]),
            if (c.approximate) ...[
              const SizedBox(height: 10),
              Row(children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: VoltColors.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Pin is approximate — confirm the exact spot on arrival.',
                      style: VoltText.body(12.5, color: VoltColors.amber)),
                ),
              ]),
            ],
            if (distM != null && onPlanTrip != null && distM / 1000 > s.usableRangeKm && s.mode == AppMode.detail) ...[
              const SizedBox(height: 12),
              Semantics(
                button: true,
                label: 'Beyond your range. Plan a trip with charging stops',
                excludeSemantics: true,
                child: Pressable(
                  onTap: () => onPlanTrip!(c),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    decoration: BoxDecoration(
                      color: VoltColors.amber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(VoltRadii.md),
                      border: Border.all(color: VoltColors.amber.withValues(alpha: 0.45)),
                    ),
                    child: Row(children: [
                      const Icon(Icons.battery_alert_rounded, color: VoltColors.amber, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Beyond your ${Fmt.rangeKm(s.rangeKm, miles: s.useMiles)} range',
                              style: VoltText.body(13.5, weight: FontWeight.w700)),
                          Text('Plan this trip with charging stops', style: VoltText.body(12.5, color: VoltColors.text2)),
                        ]),
                      ),
                      const Icon(Icons.alt_route_rounded, color: VoltColors.volt),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, color: VoltColors.text2),
                    ]),
                  ),
                ),
              ),
            ],
            if (s.routeError != null) ...[
              const SizedBox(height: 12),
              _InlineError(message: s.routeError!, onRetry: s.retryRoute),
            ],
            if (c.connectors.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text('Connectors', style: VoltText.body(13, weight: FontWeight.w600, color: VoltColors.text2)),
              const SizedBox(height: 8),
              for (final con in c.connectors.take(6)) ...[
                _ConnectorRow(connector: con),
                const SizedBox(height: 8),
              ],
            ],
            if (c.cost != null || c.openingHours != null) ...[
              const SizedBox(height: 10),
              if (c.cost != null) _InfoRow(icon: Icons.payments_outlined, text: c.cost!),
              if (c.openingHours != null && !c.open247) _InfoRow(icon: Icons.schedule_rounded, text: c.openingHours!),
            ],
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                child: PrimaryButton(
                  label: s.routeError != null && route == null ? 'Directions unavailable' : 'Start route',
                  icon: Icons.navigation_rounded,
                  loading: loading,
                  onTap: route != null ? onStart : null,
                ),
              ),
              const SizedBox(width: 10),
              MapIconButton(
                icon: s.isSaved(c) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: s.isSaved(c) ? VoltColors.volt : VoltColors.text,
                tooltip: s.isSaved(c) ? 'Remove from saved' : 'Save charger',
                size: 58,
                background: VoltColors.surface2,
                onTap: () => s.toggleSaved(c),
              ),
              const SizedBox(width: 10),
              MapIconButton(
                icon: Icons.open_in_new_rounded,
                tooltip: 'Open in another maps app',
                size: 58,
                background: VoltColors.surface2,
                onTap: () => _openExternal(c),
              ),
            ]),
            const SizedBox(height: 10),
            if (s.ownerMode && (c.origin == ChargerOrigin.owner || c.origin == ChargerOrigin.community))
              Center(
                child: TextButton.icon(
                  onPressed: () => s.removePublished(c),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: VoltColors.red),
                  label: Text('Remove from map (owner)', style: VoltText.body(13, weight: FontWeight.w600, color: VoltColors.red)),
                ),
              ),
            Center(
              child: GestureDetector(
                onTap: c.sourceUrl == null ? null : () => launchUrl(Uri.parse(c.sourceUrl!), mode: LaunchMode.externalApplication),
                child: Text(
                  'Data: ${c.source}${c.sourceUrl != null ? '  ·  View source' : ''}',
                  style: VoltText.body(11.5, color: c.sourceUrl != null ? VoltColors.text2 : VoltColors.text3),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  static Future<void> _openExternal(Charger c) async {
    final uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${c.position.latitude},${c.position.longitude}&travelmode=driving');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _ConnectorRow extends StatelessWidget {
  const _ConnectorRow({required this.connector});

  final Connector connector;

  @override
  Widget build(BuildContext context) {
    final dc = connector.dc;
    final color = dc ? VoltColors.volt : VoltColors.blue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(VoltRadii.md)),
      child: Row(children: [
        Icon(Icons.power_rounded, color: color, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(connector.title, style: VoltText.body(14, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              [dc ? 'DC' : 'AC', if (connector.powerKw != null) 'up to ${Fmt.power(connector.powerKw)}'].join(' · '),
              style: VoltText.body(12.5, color: VoltColors.text2),
            ),
          ]),
        ),
        Text('×${connector.quantity}', style: VoltText.display(15, color: color)),
      ]),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: VoltColors.text2),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: VoltText.body(13.5, color: VoltColors.text2, weight: FontWeight.w400))),
        ]),
      );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(color: VoltColors.red.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(VoltRadii.md)),
        child: Row(children: [
          const Icon(Icons.error_outline_rounded, color: VoltColors.red, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: VoltText.body(13, color: VoltColors.text))),
          TextButton(onPressed: onRetry, child: Text('Retry', style: VoltText.body(13, weight: FontWeight.w700, color: VoltColors.volt))),
        ]),
      );
}

class _OriginBadge extends StatelessWidget {
  const _OriginBadge({required this.origin});

  final ChargerOrigin origin;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (origin) {
      ChargerOrigin.curated => ('Verified station', Icons.verified_rounded, VoltColors.volt),
      ChargerOrigin.owner => ('Verified by Volt', Icons.verified_rounded, VoltColors.volt),
      ChargerOrigin.community => ('Community added', Icons.groups_rounded, VoltColors.blue),
      ChargerOrigin.pending => ('Pending review', Icons.schedule_rounded, VoltColors.amber),
      ChargerOrigin.network => ('Open data', Icons.public_rounded, VoltColors.text2),
    };
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(label, style: VoltText.body(11.5, weight: FontWeight.w600, color: color)),
      ]),
    );
  }
}