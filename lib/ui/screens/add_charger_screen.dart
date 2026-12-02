import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../services/community_repository.dart';
import '../../services/geocoding_service.dart';
import '../../state/app_state.dart';
import '../map/map_styles.dart';
import '../widgets/common.dart';

/// Add a charger: drag the map under a fixed pin, fill in a short form.
/// Owners publish straight away; everyone else submits for review.
class AddChargerScreen extends StatefulWidget {
  const AddChargerScreen({super.key, this.initial});

  final LatLng? initial;

  static Future<String?> open(BuildContext context, {LatLng? at}) =>
      Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => AddChargerScreen(initial: at)));

  @override
  State<AddChargerScreen> createState() => _AddChargerScreenState();
}

const kPkOperators = [
  'PSO',
  'Shell',
  'Attock (APL)',
  'TotalEnergies',
  'GO',
  'HUBCO Green',
  'Go Green Avenue',
  'Indigost',
  'BYD',
  'Hotel / Mall',
];

const _plugChoices = <(String, PlugType, bool)>[
  ('CCS2', PlugType.ccs, true),
  ('GB/T DC', PlugType.gbt, true),
  ('GB/T AC', PlugType.gbt, false),
  ('Type 2', PlugType.type2, false),
  ('CHAdeMO', PlugType.chademo, true),
  ('Tesla / NACS', PlugType.tesla, true),
];

class _AddChargerScreenState extends State<AddChargerScreen> {
  ml.MapLibreMapController? _map;
  final _geo = GeocodingService();
  final _name = TextEditingController();
  final _otherOperator = TextEditingController();
  final _address = TextEditingController();
  final _power = TextEditingController();
  final _notes = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  late LatLng _center;
  String? _operator;
  final Set<String> _plugs = {};
  int _points = 1;
  bool _open247 = false;
  bool _home = false;
  bool _addressTouched = false;
  bool _locating = false;
  bool _saving = false;
  Timer? _reverseTimer;
  String? _city;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    _center = widget.initial ?? s.user ?? AppConfig.fallbackCenter;
    _reverse();
  }

  @override
  void dispose() {
    _reverseTimer?.cancel();
    for (final c in [_name, _otherOperator, _address, _power, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onCameraIdle() {
    final t = _map?.cameraPosition?.target;
    if (t == null) return;
    _center = LatLng(t.latitude, t.longitude);
    _reverseTimer?.cancel();
    _reverseTimer = Timer(const Duration(milliseconds: 350), _reverse);
  }

  Future<void> _reverse() async {
    final at = _center;
    try {
      final r = await _geo.reverse(at);
      if (!mounted || at != _center) return;
      _city = r.city;
      if (!_addressTouched && r.address != null) setState(() => _address.text = r.address!);
    } catch (_) {}
  }

  Future<void> _useMyLocation() async {
    final s = context.read<AppState>();
    setState(() => _locating = true);
    if (s.user == null) await s.refreshLocationAccess();
    if (!mounted) return;
    setState(() => _locating = false);
    final u = s.user;
    if (u == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Location unavailable — move the map to place the pin.')));
      return;
    }
    _map?.animateCamera(ml.CameraUpdate.newLatLngZoom(ml.LatLng(u.latitude, u.longitude), 16), duration: const Duration(milliseconds: 600));
    _center = u;
    _reverse();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_plugs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick at least one connector type.')));
      return;
    }
    final power = double.tryParse(_power.text.trim());
    final op = _operator == 'Other' ? _otherOperator.text.trim() : _operator;
    final connectors = [
      for (final choice in _plugChoices)
        if (_plugs.contains(choice.$1))
          Connector(
            type: choice.$2,
            title: choice.$1,
            isDc: choice.$3,
            powerKw: power == null ? null : (choice.$3 ? power : (power > 22 ? 22 : power)),
            quantity: 1,
          ),
    ];
    final s = context.read<AppState>();
    final charger = Charger(
      id: newId('new'),
      name: _name.text.trim(),
      position: _center,
      address: _address.text.trim().isEmpty ? null : _address.text.trim(),
      city: _city,
      operator: _home ? null : ((op == null || op.isEmpty) ? null : op),
      home: _home,
      connectors: connectors,
      capacity: _points,
      openingHours: _open247 ? '24/7' : null,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      source: s.ownerMode ? 'Volt' : 'Volt community',
    );
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();
    try {
      final msg = await s.addCharger(charger);
      if (mounted) Navigator.of(context).pop(msg);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t save. Check your connection and try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final owner = context.select((AppState s) => s.ownerMode);
    final mapH = MediaQuery.sizeOf(context).height * 0.38;
    return Scaffold(
      backgroundColor: VoltColors.bg,
      body: Column(children: [
        SizedBox(
          height: mapH,
          child: Stack(children: [
            ml.MapLibreMap(
              styleString: MapStyles.asset(s.mapStyle),
              initialCameraPosition: ml.CameraPosition(target: ml.LatLng(_center.latitude, _center.longitude), zoom: 15.5),
              minMaxZoomPreference: const ml.MinMaxZoomPreference(3, 19),
              rotateGesturesEnabled: false,
              tiltGesturesEnabled: false,
              compassEnabled: false,
              attributionEnabled: false,
              trackCameraPosition: true,
              myLocationEnabled: s.user != null,
              onMapCreated: (c) => _map = c,
              onCameraIdle: _onCameraIdle,
            ),
            // fixed centre pin
            IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 44),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: VoltColors.volt,
                        shape: BoxShape.circle,
                        border: Border.all(color: VoltColors.onVolt, width: 3),
                        boxShadow: [BoxShadow(color: VoltColors.volt.withValues(alpha: 0.5), blurRadius: 18)],
                      ),
                      child: Icon(Icons.ev_station_rounded, color: VoltColors.onVolt, size: 24),
                    ),
                    Container(width: 3, height: 14, color: VoltColors.volt),
                    Container(width: 8, height: 4, decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4))),
                  ]),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              top: MediaQuery.paddingOf(context).top + 8,
              child: Row(children: [
                MapIconButton(icon: Icons.close_rounded, tooltip: 'Cancel', onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: VoltColors.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(VoltRadii.md),
                      border: Border.all(color: VoltColors.line),
                    ),
                    alignment: Alignment.centerLeft,
                    child: Text('Move the map to place the pin', style: VoltText.body(13.5, color: VoltColors.text2)),
                  ),
                ),
              ]),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: MapIconButton(
                icon: Icons.my_location_rounded,
                color: VoltColors.blue,
                tooltip: 'Use my location',
                onTap: _locating ? null : _useMyLocation,
                child: _locating ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
              ),
            ),
          ]),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: VoltColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(VoltRadii.xl)),
            ),
            transform: Matrix4.translationValues(0, -20, 0),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.paddingOf(context).bottom),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Text(owner ? 'Add a charger' : 'Suggest a charger', style: VoltText.display(22, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    owner
                        ? 'As the owner, it goes live for everyone straight away.'
                        : 'Know a charger that isn\'t on the map? Add it — we\'ll review it before it goes live.',
                    style: VoltText.body(13.5, color: VoltColors.text2, weight: FontWeight.w400),
                  ),
                  const SizedBox(height: 18),
                  _Field(controller: _name, label: 'Station name', hint: 'e.g. PSO Kalma Chowk', required: true),
                  const SizedBox(height: 12),
                  _Field(controller: _address, label: 'Address', hint: 'Filled in from the pin', onChanged: (_) => _addressTouched = true),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(14)),
                    child: SwitchListTile(
                      value: _home,
                      onChanged: (v) => setState(() => _home = v),
                      secondary: Icon(Icons.home_outlined, color: _home ? VoltColors.volt : VoltColors.text2),
                      title: Text('Home charger', style: VoltText.body(14.5, weight: FontWeight.w600)),
                      subtitle: Text(
                        'A charger at a private residence. Shown discreetly, without the house number.',
                        style: VoltText.body(12.5, color: VoltColors.text2, weight: FontWeight.w400),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (!_home) const _Label('Operator'),
                  if (!_home) Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final op in [...kPkOperators, 'Other'])
                      _Chip(label: op, selected: _operator == op, onTap: () => setState(() => _operator = _operator == op ? null : op)),
                  ]),
                  if (!_home && _operator == 'Other') ...[
                    const SizedBox(height: 10),
                    _Field(controller: _otherOperator, label: 'Operator name', hint: 'Company running the charger'),
                  ],
                  const SizedBox(height: 18),
                  const _Label('Connectors'),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final p in _plugChoices)
                      _Chip(
                        label: p.$1,
                        selected: _plugs.contains(p.$1),
                        onTap: () => setState(() => _plugs.contains(p.$1) ? _plugs.remove(p.$1) : _plugs.add(p.$1)),
                      ),
                  ]),
                  const SizedBox(height: 18),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: _Field(
                        controller: _power,
                        label: 'Max power (kW)',
                        hint: 'e.g. 60',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final d = double.tryParse(v.trim());
                          return d == null || d <= 0 || d > 1000 ? 'Enter kW' : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const _Label('Charging points'),
                        Container(
                          height: 52,
                          decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            IconButton(
                              tooltip: 'Fewer',
                              onPressed: _points > 1 ? () => setState(() => _points--) : null,
                              icon: const Icon(Icons.remove_rounded),
                            ),
                            Expanded(child: Center(child: Text('$_points', style: VoltText.display(18)))),
                            IconButton(
                              tooltip: 'More',
                              onPressed: _points < 40 ? () => setState(() => _points++) : null,
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ]),
                        ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(14)),
                    child: SwitchListTile(
                      value: _open247,
                      onChanged: (v) => setState(() => _open247 = v),
                      title: Text('Open 24/7', style: VoltText.body(14.5, weight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Field(controller: _notes, label: 'Notes (optional)', hint: 'Access, price, which bay…', maxLines: 3),
                  const SizedBox(height: 22),
                  PrimaryButton(
                    label: owner ? 'Publish charger' : 'Submit for review',
                    icon: owner ? Icons.check_rounded : Icons.send_rounded,
                    loading: _saving,
                    onTap: _submit,
                  ),
                  if (!s.community.isShared) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Server not connected yet — this is saved on this phone only.',
                      textAlign: TextAlign.center,
                      style: VoltText.body(12, color: VoltColors.text3),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(text, style: VoltText.body(13, weight: FontWeight.w600, color: VoltColors.text2)),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.required = false,
    this.keyboard,
    this.maxLines = 1,
    this.validator,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool required;
  final TextInputType? keyboard;
  final int maxLines;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Label(label),
        TextFormField(
          controller: controller,
          keyboardType: keyboard,
          maxLines: maxLines,
          onChanged: onChanged,
          textCapitalization: TextCapitalization.words,
          style: VoltText.body(15),
          validator: validator ?? (required ? (v) => (v == null || v.trim().length < 2) ? 'Required' : null : null),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: VoltText.body(15, color: VoltColors.text3),
            filled: true,
            fillColor: VoltColors.surface2,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: VoltColors.volt, width: 1.5),
            ),
          ),
        ),
      ]);
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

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
            duration: const Duration(milliseconds: 160),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? VoltColors.volt.withValues(alpha: 0.15) : VoltColors.surface2,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: selected ? VoltColors.volt : VoltColors.line),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (selected) ...[Icon(Icons.check_rounded, size: 16, color: VoltColors.volt), const SizedBox(width: 4)],
              Text(label, style: VoltText.body(13.5, weight: FontWeight.w600, color: selected ? VoltColors.volt : VoltColors.text)),
            ]),
          ),
        ),
      );
}
