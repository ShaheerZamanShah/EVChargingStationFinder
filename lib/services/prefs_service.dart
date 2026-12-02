import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/charger.dart';

class PrefsService {
  SharedPreferences? _p;

  Future<void> init() async => _p = await SharedPreferences.getInstance();

  double? get rangeKm => _p?.getDouble('rangeKm');
  set rangeKm(double? v) => v == null ? _p?.remove('rangeKm') : _p?.setDouble('rangeKm', v);

  double? get fullRangeKm => _p?.getDouble('fullRangeKm');
  set fullRangeKm(double? v) => v == null ? _p?.remove('fullRangeKm') : _p?.setDouble('fullRangeKm', v);

  bool get useMiles => _p?.getBool('useMiles') ?? false;
  set useMiles(bool v) => _p?.setBool('useMiles', v);

  bool get showHome => _p?.getBool('showHome') ?? true;
  set showHome(bool v) => _p?.setBool('showHome', v);

  bool get reserve => _p?.getBool('reserve') ?? true;
  set reserve(bool v) => _p?.setBool('reserve', v);

  String? get appTheme => _p?.getString('appTheme');
  set appTheme(String? v) => v == null ? _p?.remove('appTheme') : _p?.setString('appTheme', v);

  String? get mapStyle => _p?.getString('mapStyle');
  set mapStyle(String? v) => v == null ? _p?.remove('mapStyle') : _p?.setString('mapStyle', v);

  List<Charger> get saved {
    final raw = _p?.getStringList('saved') ?? const [];
    final out = <Charger>[];
    for (final s in raw) {
      try {
        out.add(Charger.fromJson((jsonDecode(s) as Map).cast<String, dynamic>()));
      } catch (_) {}
    }
    return out;
  }

  set saved(List<Charger> v) => _p?.setStringList('saved', v.map((c) => jsonEncode(c.toJson())).toList());

  // 'lastCamera2': zoom is on MapLibre's scale (the old key used flutter_map's).
  (double, double, double)? get lastCamera {
    final l = _p?.getStringList('lastCamera2');
    if (l == null || l.length != 3) return null;
    final a = double.tryParse(l[0]), b = double.tryParse(l[1]), z = double.tryParse(l[2]);
    if (a == null || b == null || z == null) return null;
    return (a, b, z);
  }

  void setLastCamera(double lat, double lng, double zoom) =>
      _p?.setStringList('lastCamera2', ['$lat', '$lng', '$zoom']);
}
