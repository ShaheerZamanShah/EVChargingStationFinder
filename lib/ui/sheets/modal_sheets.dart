import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';

Future<T?> showVoltSheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // The sheet paints its own background so it follows a light/dark
      // switch made while it's open.
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: VoltColors.isDark ? 0.55 : 0.35),
      builder: (_) => _SheetSurface(child: child),
    );

class _SheetSurface extends StatelessWidget {
  const _SheetSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: VoltColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(VoltRadii.xl))),
        child: child,
      );
}

// ------------------------------------------------------------------ range

/// "How far can you go?" — returns true when the user asked to search.
class RangeInputSheet extends StatefulWidget {
  const RangeInputSheet({super.key});

  @override
  State<RangeInputSheet> createState() => _RangeInputSheetState();
}

class _RangeInputSheetState extends State<RangeInputSheet> {
  late final AppState s = context.read<AppState>();
  late bool _miles = s.useMiles;
  late bool _reserve = s.reserve;
  late double _km = s.rangeKm;
  late final TextEditingController _text = TextEditingController(text: _display());
  final _focus = FocusNode();

  String _display() => Fmt.kmToUnit(_km, _miles).round().toString();

  double get _minU => Fmt.kmToUnit(AppConfig.minRangeKm, _miles);
  double get _maxU => Fmt.kmToUnit(AppConfig.maxRangeKm, _miles);

  void _setKm(double km, {bool updateText = true}) {
    setState(() => _km = km.clamp(AppConfig.minRangeKm, AppConfig.maxRangeKm).toDouble());
    if (updateText) {
      _text.text = _display();
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    s.setUseMiles(_miles);
    s.setReserve(_reserve);
    s.setRange(_km);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final unit = Fmt.unit(_miles);
    final value = Fmt.kmToUnit(_km, _miles);
    final usableKm = _km * (_reserve ? 1 - AppConfig.reserveFraction : 1);
    final presets = _miles ? const [15.0, 30.0, 60.0, 100.0] : const [25.0, 50.0, 100.0, 150.0];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          const SheetHandle(),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('How far can you go?', style: VoltText.display(24, weight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('Enter the remaining range shown in your car.',
                    style: VoltText.body(14, color: VoltColors.text2, weight: FontWeight.w400)),
              ]),
            ),
            MapIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Close',
              size: 44,
              background: VoltColors.surface2,
              onTap: () => Navigator.of(context).pop(false),
            ),
          ]),
          const SizedBox(height: 22),
          // Big editable readout with steppers
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _Stepper(icon: Icons.remove_rounded, label: 'Decrease range', onTap: () => _setKm(Fmt.unitToKm(value - 5, _miles))),
            const SizedBox(width: 12),
            Flexible(
              child: GestureDetector(
                onTap: () => _focus.requestFocus(),
                child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  IntrinsicWidth(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                      style: VoltText.display(84, spacing: -3),
                      decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
                      onChanged: (t) {
                        final v = double.tryParse(t);
                        if (v != null) _setKm(Fmt.unitToKm(v, _miles), updateText: false);
                      },
                      onSubmitted: (_) => _setKm(_km),
                      onTapOutside: (_) {
                        _focus.unfocus();
                        _setKm(_km);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(unit, style: VoltText.display(24, weight: FontWeight.w600, color: VoltColors.volt)),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            _Stepper(icon: Icons.add_rounded, label: 'Increase range', onTap: () => _setKm(Fmt.unitToKm(value + 5, _miles))),
          ]),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: _reserve ? 'Usable after 10% reserve: ' : 'Searching the full range: '),
              TextSpan(
                text: Fmt.rangeKm(usableKm, miles: _miles),
                style: VoltText.body(13.5, weight: FontWeight.w700, color: VoltColors.text),
              ),
            ]),
            textAlign: TextAlign.center,
            style: VoltText.body(13.5, color: VoltColors.text2),
          ),
          const SizedBox(height: 14),
          Semantics(
            label: 'Remaining range',
            value: '${value.round()} $unit',
            child: Slider(
              value: value.clamp(_minU, _maxU),
              min: _minU,
              max: _maxU,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                _setKm(Fmt.unitToKm(v.roundToDouble(), _miles));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${_minU.round()}', style: VoltText.body(12, color: VoltColors.text3)),
              Text('${_maxU.round()} $unit', style: VoltText.body(12, color: VoltColors.text3)),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            for (var i = 0; i < presets.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _Preset(
                  label: '${presets[i].round()}',
                  selected: value.round() == presets[i].round(),
                  onTap: () => _setKm(Fmt.unitToKm(presets[i], _miles)),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 18),
          Container(
            decoration: BoxDecoration(
              color: VoltColors.surface2,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: VoltColors.line),
            ),
            child: Column(children: [
              MergeSemantics(
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
                  title: Text('Keep a safety reserve', style: VoltText.body(14.5, weight: FontWeight.w600)),
                  subtitle: Text('Only show chargers you reach with 10% to spare',
                      style: VoltText.body(12.5, color: VoltColors.text2, weight: FontWeight.w400)),
                  trailing: Switch(value: _reserve, onChanged: (v) => setState(() => _reserve = v)),
                  onTap: () => setState(() => _reserve = !_reserve),
                ),
              ),
              const Divider(indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                child: Row(children: [
                  Expanded(child: Text('Units', style: VoltText.body(14.5, weight: FontWeight.w600))),
                  _Segmented(
                    options: const ['km', 'mi'],
                    index: _miles ? 1 : 0,
                    onChanged: (i) {
                      setState(() => _miles = i == 1);
                      _text.text = _display();
                    },
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          PrimaryButton(label: 'Show reachable chargers', trailingIcon: Icons.arrow_forward_rounded, onTap: _submit),
        ]),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      MapIconButton(icon: icon, tooltip: label, size: 48, background: VoltColors.surface2, onTap: onTap);
}

class _Preset extends StatelessWidget {
  const _Preset({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 46,
            decoration: BoxDecoration(
              color: selected ? VoltColors.volt.withValues(alpha: 0.14) : VoltColors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? VoltColors.volt : VoltColors.line),
            ),
            alignment: Alignment.center,
            child: Text(label, style: VoltText.display(15, weight: FontWeight.w600, color: selected ? VoltColors.volt : VoltColors.text)),
          ),
        ),
      );
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.index, required this.onChanged});

  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: VoltColors.bg, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < options.length; i++)
            Semantics(
              button: true,
              selected: i == index,
              label: options[i],
              excludeSemantics: true,
              child: Pressable(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 36,
                  width: 52,
                  decoration: BoxDecoration(
                    color: i == index ? VoltColors.surface3 : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(options[i],
                      style: VoltText.body(13.5, weight: FontWeight.w600, color: i == index ? VoltColors.text : VoltColors.text2)),
                ),
              ),
            ),
        ]),
      );
}

// ----------------------------------------------------------------- layers

class LayersSheet extends StatelessWidget {
  const LayersSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    Widget card(MapStyle style, String label, IconData icon, List<Color> colors, Color iconColor) {
      final sel = s.mapStyle == style;
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          label: '$label map',
          excludeSemantics: true,
          child: Pressable(
            onTap: () {
              HapticFeedback.selectionClick();
              s.setMapStyle(style);
            },
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 74,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: colors,
                    stops: colors.length == 4 ? const [0, 0.5, 0.5, 1] : null,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: sel ? VoltColors.volt : VoltColors.line, width: sel ? 2.5 : 1),
                ),
                child: Center(child: Icon(icon, color: iconColor)),
              ),
              const SizedBox(height: 8),
              Text(label, style: VoltText.body(12.5, weight: FontWeight.w600, color: sel ? VoltColors.volt : VoltColors.text)),
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SheetHandle(),
        const SizedBox(height: 8),
        Text('Appearance', style: VoltText.display(20, weight: FontWeight.w600)),
        const SizedBox(height: 12),
        const AppearanceSelector(),
        const SizedBox(height: 22),
        Text('Map style', style: VoltText.display(20, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text('Auto matches the map to light or dark mode.', style: VoltText.body(13, color: VoltColors.text2)),
        const SizedBox(height: 14),
        Row(children: [
          card(MapStyle.auto, 'Auto', Icons.brightness_auto_rounded,
              const [Color(0xFFF2EEE8), Color(0xFFDCE6EE), Color(0xFF1F2732), Color(0xFF0D1218)], Colors.white),
          const SizedBox(width: 10),
          card(MapStyle.day, 'Day', Icons.light_mode_rounded, const [Color(0xFFF8F4F0), Color(0xFFBFD8EC)], const Color(0xFF4D5866)),
          const SizedBox(width: 10),
          card(MapStyle.night, 'Night', Icons.dark_mode_rounded, const [Color(0xFF283240), Color(0xFF0D1218)], const Color(0xFFDDE3EA)),
          const SizedBox(width: 10),
          card(MapStyle.satellite, 'Satellite', Icons.satellite_alt_rounded, const [Color(0xFF4A6B45), Color(0xFF1F2B1C)], Colors.white),
        ]),
      ]),
    );
  }
}

/// System / Light / Dark switch for the whole app.
class AppearanceSelector extends StatelessWidget {
  const AppearanceSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    Widget seg(AppTheme t, String label, IconData icon) {
      final sel = s.appTheme == t;
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          label: '$label appearance',
          excludeSemantics: true,
          child: Pressable(
            onTap: () {
              if (sel) return;
              HapticFeedback.selectionClick();
              s.setAppTheme(t);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 44,
              decoration: BoxDecoration(
                color: sel ? VoltColors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                boxShadow: sel ? [BoxShadow(color: Colors.black.withValues(alpha: VoltColors.isDark ? 0.4 : 0.1), blurRadius: 8, offset: const Offset(0, 2))] : null,
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: sel ? VoltColors.volt : VoltColors.text2),
                const SizedBox(width: 6),
                Text(label, style: VoltText.body(13.5, weight: FontWeight.w600, color: sel ? VoltColors.text : VoltColors.text2)),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: VoltColors.surface3, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        seg(AppTheme.system, 'System', Icons.phone_android_rounded),
        seg(AppTheme.light, 'Light', Icons.light_mode_rounded),
        seg(AppTheme.dark, 'Dark', Icons.dark_mode_rounded),
      ]),
    );
  }
}

// ---------------------------------------------------- saved & preferences

class SavedSheet extends StatefulWidget {
  const SavedSheet({super.key, required this.onSelect, required this.onAddCharger, required this.onOwnerTools});

  final ValueChanged<Charger> onSelect;
  final VoidCallback onAddCharger;
  final VoidCallback onOwnerTools;

  @override
  State<SavedSheet> createState() => _SavedSheetState();
}

class _SavedSheetState extends State<SavedSheet> {
  int _versionTaps = 0;

  ValueChanged<Charger> get onSelect => widget.onSelect;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const SheetHandle(),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('Saved chargers', style: VoltText.display(22, weight: FontWeight.w600))),
          ]),
          const SizedBox(height: 12),
          Semantics(
            button: true,
            label: 'Add a charger that is missing from the map',
            excludeSemantics: true,
            child: Pressable(
              onTap: () {
                Navigator.of(context).pop();
                widget.onAddCharger();
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: VoltColors.volt.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: VoltColors.volt.withValues(alpha: 0.45)),
                ),
                child: Row(children: [
                  Icon(Icons.add_location_alt_rounded, color: VoltColors.volt),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Add a missing charger', style: VoltText.body(15, weight: FontWeight.w700)),
                      Text('Help other drivers — takes 30 seconds', style: VoltText.body(12.5, color: VoltColors.text2)),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: VoltColors.text2),
                ]),
              ),
            ),
          ),
          if (s.mySubmissions.isNotEmpty) ...[
            Text('Your submissions', style: VoltText.display(16, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final sub in s.mySubmissions.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Icon(
                    switch (sub.status) {
                      SubmissionStatus.pending => Icons.schedule_rounded,
                      SubmissionStatus.approved => Icons.check_circle_rounded,
                      SubmissionStatus.rejected => Icons.cancel_rounded,
                    },
                    size: 18,
                    color: switch (sub.status) {
                      SubmissionStatus.pending => VoltColors.amber,
                      SubmissionStatus.approved => VoltColors.volt,
                      SubmissionStatus.rejected => VoltColors.red,
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(sub.charger.name, style: VoltText.body(14, weight: FontWeight.w600))),
                  Text(
                    switch (sub.status) {
                      SubmissionStatus.pending => 'In review',
                      SubmissionStatus.approved => 'Live',
                      SubmissionStatus.rejected => 'Not approved',
                    },
                    style: VoltText.body(12.5, color: VoltColors.text2),
                  ),
                ]),
              ),
            const SizedBox(height: 10),
          ],
          if (s.saved.isEmpty)
            const EmptyState(
              icon: Icons.favorite_border_rounded,
              title: 'Nothing saved yet',
              message: 'Tap the heart on any charger to keep it here for quick access.',
            )
          else
            for (final c in s.saved) ...[
              Dismissible(
                key: ValueKey('saved-${c.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(color: VoltColors.red.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(18)),
                  child: Icon(Icons.delete_outline_rounded, color: VoltColors.red),
                ),
                onDismissed: (_) => s.toggleSaved(c),
                child: ChargerTile(
                  charger: c,
                  onTap: () {
                    Navigator.of(context).pop();
                    onSelect(c);
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 18),
          Text('Preferences', style: VoltText.display(18, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          const AppearanceSelector(),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(18)),
            child: Column(children: [
              SwitchListTile(
                value: s.useMiles,
                onChanged: s.setUseMiles,
                title: Text('Use miles', style: VoltText.body(14.5, weight: FontWeight.w600)),
                subtitle: Text('Distances and range in miles', style: VoltText.body(12.5, color: VoltColors.text2)),
              ),
              const Divider(indent: 16, endIndent: 16),
              SwitchListTile(
                value: s.filter.showHome,
                onChanged: s.setShowHome,
                title: Text('Show home chargers', style: VoltText.body(14.5, weight: FontWeight.w600)),
                subtitle: Text('Chargers shared from private residences', style: VoltText.body(12.5, color: VoltColors.text2)),
              ),
              const Divider(indent: 16, endIndent: 16),
              SwitchListTile(
                value: s.reserve,
                onChanged: s.setReserve,
                title: Text('Keep 10% range reserve', style: VoltText.body(14.5, weight: FontWeight.w600)),
                subtitle: Text('Used when finding chargers in range', style: VoltText.body(12.5, color: VoltColors.text2)),
              ),
            ]),
          ),
          const SizedBox(height: 22),
          Text('Data sources', style: VoltText.display(18, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          _SourceLink('Live charger data: ${AppConfig.hasOcm ? 'Open Charge Map' : 'OpenStreetMap contributors'}',
              AppConfig.hasOcm ? 'https://openchargemap.org' : 'https://www.openstreetmap.org/copyright'),
          const _SourceLink('Routing: OSRM, OpenStreetMap data', 'https://project-osrm.org'),
          const _SourceLink('Map: OpenFreeMap, © OpenStreetMap contributors', 'https://openfreemap.org'),
          const _SourceLink('Satellite: © Esri and partners', 'https://www.esri.com'),
          const _SourceLink('Search: Photon by Komoot', 'https://photon.komoot.io'),
          if (s.curatedCount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text('Pakistan stations: ${s.curatedCount} researched from operator sites, NEECA registry and charger directories.',
                  style: VoltText.body(13.5, color: VoltColors.text2)),
            ),
          const SizedBox(height: 18),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (s.ownerMode) {
                widget.onOwnerTools();
                return;
              }
              if (++_versionTaps >= 5) {
                _versionTaps = 0;
                widget.onOwnerTools();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(s.ownerMode ? 'Volt 1.1 · Owner tools' : 'Volt 1.1',
                    style: VoltText.body(12.5, color: s.ownerMode ? VoltColors.volt : VoltColors.text3)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink(this.label, this.url);

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(child: Text(label, style: VoltText.body(13.5, color: VoltColors.text2))),
            Icon(Icons.open_in_new_rounded, size: 16, color: VoltColors.text3),
          ]),
        ),
      );
}
