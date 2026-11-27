import 'package:latlong2/latlong.dart';

class Place {
  const Place({required this.name, required this.subtitle, required this.position, this.kind});

  final String name;
  final String subtitle;
  final LatLng position;
  final String? kind;
}
