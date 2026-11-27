abstract final class Fmt {
  static const kmPerMile = 1.609344;

  static double kmToUnit(double km, bool miles) => miles ? km / kmPerMile : km;
  static double unitToKm(double v, bool miles) => miles ? v * kmPerMile : v;
  static String unit(bool miles) => miles ? 'mi' : 'km';

  /// "350 m", "4.1 km", "128 km" (or feet/miles).
  static String distance(double meters, {bool miles = false}) {
    if (miles) {
      final mi = meters / 1609.344;
      if (mi < 0.1) return '${(meters * 3.28084 / 10).round() * 10} ft';
      return mi < 10 ? '${mi.toStringAsFixed(1)} mi' : '${mi.round()} mi';
    }
    if (meters < 1000) {
      final rounded = meters < 100 ? (meters / 5).round() * 5 : (meters / 10).round() * 10;
      return '$rounded m';
    }
    final km = meters / 1000;
    return km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';
  }

  /// Splits a distance into number + unit for big display numerals.
  static (String, String) distanceParts(double meters, {bool miles = false}) {
    final s = distance(meters, miles: miles);
    final i = s.lastIndexOf(' ');
    return (s.substring(0, i), s.substring(i + 1));
  }

  static String duration(double seconds) {
    final mins = (seconds / 60).round();
    if (mins < 1) return '<1 min';
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '$h h' : '$h h $m min';
  }

  static String clock(DateTime t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String rangeKm(double km, {bool miles = false}) => '${kmToUnit(km, miles).round()} ${unit(miles)}';

  static String power(double? kw) {
    if (kw == null) return '';
    return kw >= 10 ? '${kw.round()} kW' : '${kw.toStringAsFixed(1)} kW';
  }
}
