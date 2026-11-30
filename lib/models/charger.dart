import 'package:latlong2/latlong.dart';

enum ChargerStatus { operational, partial, offline, unknown }

/// Where a charger record came from. Drives badges and de-duplication.
enum ChargerOrigin {
  /// Volt's researched Pakistan dataset shipped with the app.
  curated,

  /// Added or approved by the app owner.
  owner,

  /// Submitted by a user and approved by the owner.
  community,

  /// This user's own submission still waiting for review (only they see it).
  pending,

  /// Live open data (OpenStreetMap / Open Charge Map).
  network,
}

/// Normalised connector families used for filtering and icons.
enum PlugType {
  ccs('CCS2', true),
  gbt('GB/T', false),
  chademo('CHAdeMO', true),
  tesla('Tesla / NACS', true),
  type2('Type 2', false),
  type1('Type 1', false),
  domestic('Domestic', false),
  other('Other', false);

  const PlugType(this.label, this.typicallyDc);
  final String label;
  final bool typicallyDc;

  static PlugType? fromName(String n) {
    for (final t in values) {
      if (t.name == n) return t;
    }
    return null;
  }

  /// Parses free-text connector names from research data / user input.
  static PlugType parse(String raw) {
    final t = raw.toLowerCase();
    if (t.contains('gb')) return PlugType.gbt;
    if (t.contains('ccs') || t.contains('combo')) return PlugType.ccs;
    if (t.contains('chademo')) return PlugType.chademo;
    if (t.contains('tesla') || t.contains('nacs')) return PlugType.tesla;
    if (t.contains('type 2') || t.contains('type2') || t.contains('mennekes')) return PlugType.type2;
    if (t.contains('type 1') || t.contains('j1772')) return PlugType.type1;
    if (t.contains('schuko') || t.contains('3-pin') || t.contains('domestic')) return PlugType.domestic;
    return PlugType.other;
  }
}

class Connector {
  const Connector({required this.type, required this.title, this.powerKw, this.quantity = 1, this.isDc});

  final PlugType type;
  final String title;
  final double? powerKw;
  final int quantity;
  final bool? isDc;

  bool get dc => isDc ?? (type.typicallyDc || (powerKw ?? 0) >= 40);

  Map<String, dynamic> toJson() => {'t': type.name, 'n': title, 'p': powerKw, 'q': quantity, 'd': isDc};

  factory Connector.fromJson(Map<String, dynamic> j) => Connector(
        type: PlugType.fromName(j['t'] as String? ?? '') ?? PlugType.other,
        title: j['n'] as String? ?? '',
        powerKw: (j['p'] as num?)?.toDouble(),
        quantity: (j['q'] as num?)?.toInt() ?? 1,
        isDc: j['d'] as bool?,
      );
}

class Charger {
  const Charger({
    required this.id,
    required this.name,
    required this.position,
    this.address,
    this.city,
    this.operator,
    this.connectors = const [],
    this.capacity,
    this.status = ChargerStatus.unknown,
    this.openingHours,
    this.cost,
    this.source = 'OpenStreetMap',
    this.origin = ChargerOrigin.network,
    this.notes,
    this.sourceUrl,
    this.approximate = false,
    this.home = false,
  });

  final String id;
  final String name;
  final LatLng position;
  final String? address;
  final String? city;
  final String? operator;
  final List<Connector> connectors;
  final int? capacity;
  final ChargerStatus status;
  final String? openingHours;
  final String? cost;
  final String source;
  final ChargerOrigin origin;
  final String? notes;
  final String? sourceUrl;

  /// Location known only roughly (e.g. city-level from a press release).
  final bool approximate;

  /// A charger at a private residence that the host shares with other
  /// drivers. Shown discreetly: house icon, no house number in the address,
  /// and never picked automatically as a trip stop.
  final bool home;

  /// Name safe to display. Home chargers are often listed under the host's
  /// own name, so they're shown as "Home charger · <area>" instead.
  String get displayName {
    if (!home) return name;
    final where = displayAddress!.replaceFirst('Residential area', '').replaceFirst(RegExp(r'^,\s*'), '');
    return where.isEmpty ? 'Home charger' : 'Home charger · $where';
  }

  /// Address safe to display. For home chargers only the area is shown
  /// ("Residential area, Vehari"): no house number, street or host name.
  String? get displayAddress {
    if (!home) return address;
    var area = city;
    if (area == null || area.trim().isEmpty) {
      final parts = (address ?? '').split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      area = parts.isEmpty ? null : parts.last;
    }
    return area == null ? 'Residential area' : 'Residential area, $area';
  }
  double? get maxPowerKw {
    double? best;
    for (final c in connectors) {
      final p = c.powerKw;
      if (p != null && (best == null || p > best)) best = p;
    }
    return best;
  }

  bool get hasDc => connectors.any((c) => c.dc);
  bool get isFast => (maxPowerKw ?? 0) >= 50 || (maxPowerKw == null && hasDc);
  Set<PlugType> get plugTypes => {for (final c in connectors) c.type};
  bool get isPending => origin == ChargerOrigin.pending;
  bool get isVerified => origin == ChargerOrigin.curated || origin == ChargerOrigin.owner;

  int get totalPoints {
    if (capacity != null && capacity! > 0) return capacity!;
    final sum = connectors.fold<int>(0, (s, c) => s + c.quantity);
    return sum == 0 ? 1 : sum;
  }

  bool get open247 {
    final h = openingHours?.toLowerCase().trim();
    return h == '24/7' || h == '24 hours' || h == 'mo-su 00:00-24:00';
  }

  Charger copyWith({String? id, ChargerOrigin? origin, ChargerStatus? status, bool? home}) => Charger(
        id: id ?? this.id,
        name: name,
        position: position,
        address: address,
        city: city,
        operator: operator,
        connectors: connectors,
        capacity: capacity,
        status: status ?? this.status,
        openingHours: openingHours,
        cost: cost,
        source: source,
        origin: origin ?? this.origin,
        notes: notes,
        sourceUrl: sourceUrl,
        approximate: approximate,
        home: home ?? this.home,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'lat': position.latitude,
        'lng': position.longitude,
        'address': address,
        'city': city,
        'operator': operator,
        'connectors': connectors.map((c) => c.toJson()).toList(),
        'capacity': capacity,
        'status': status.name,
        'hours': openingHours,
        'cost': cost,
        'source': source,
        'origin': origin.name,
        'notes': notes,
        'url': sourceUrl,
        'approx': approximate,
        if (home) 'home': true,
      };

  factory Charger.fromJson(Map<String, dynamic> j) => Charger(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'EV charging station',
        position: LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        address: j['address'] as String?,
        city: j['city'] as String?,
        operator: j['operator'] as String?,
        connectors: ((j['connectors'] as List?) ?? const [])
            .map((e) => Connector.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        capacity: (j['capacity'] as num?)?.toInt(),
        status: ChargerStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => ChargerStatus.unknown),
        openingHours: j['hours'] as String?,
        cost: j['cost'] as String?,
        source: j['source'] as String? ?? 'OpenStreetMap',
        origin: ChargerOrigin.values.firstWhere((o) => o.name == j['origin'], orElse: () => ChargerOrigin.network),
        notes: j['notes'] as String?,
        sourceUrl: j['url'] as String?,
        approximate: j['approx'] as bool? ?? false,
        home: j['home'] as bool? ?? false,
      );
}

/// A charger that is reachable on the current range, with real driving figures.
class RangeResult {
  const RangeResult({
    required this.charger,
    required this.driveMeters,
    required this.driveSeconds,
    required this.arrivalRangeKm,
    this.estimated = false,
  });

  final Charger charger;
  final double driveMeters;
  final double driveSeconds;
  final double arrivalRangeKm;

  /// True when the routing server could not be reached and figures are a
  /// straight-line estimate.
  final bool estimated;
}

class ChargerFilter {
  const ChargerFilter({this.fastOnly = false, this.plugs = const {}, this.open247 = false, this.showHome = true});

  final bool fastOnly;
  final Set<PlugType> plugs;
  final bool open247;

  /// Whether home chargers appear at all (a preference, not a chip).
  final bool showHome;

  bool get isEmpty => !fastOnly && plugs.isEmpty && !open247;

  bool matches(Charger c) {
    if (!showHome && c.home) return false;
    if (fastOnly && !c.isFast) return false;
    if (open247 && !c.open247) return false;
    if (plugs.isNotEmpty && c.plugTypes.intersection(plugs).isEmpty) return false;
    return true;
  }

  ChargerFilter copyWith({bool? fastOnly, Set<PlugType>? plugs, bool? open247, bool? showHome}) => ChargerFilter(
        fastOnly: fastOnly ?? this.fastOnly,
        plugs: plugs ?? this.plugs,
        open247: open247 ?? this.open247,
        showHome: showHome ?? this.showHome,
      );

  /// Clears the quick-filter chips but keeps preferences.
  ChargerFilter cleared() => ChargerFilter(showHome: showHome);
}

/// A user's charger submission awaiting (or after) owner review.
enum SubmissionStatus { pending, approved, rejected }

class Submission {
  const Submission({
    required this.id,
    required this.charger,
    required this.submittedAt,
    this.status = SubmissionStatus.pending,
    this.submitter,
    this.reviewNote,
  });

  final String id;
  final Charger charger;
  final DateTime submittedAt;
  final SubmissionStatus status;
  final String? submitter;
  final String? reviewNote;

  Submission copyWith({SubmissionStatus? status, String? reviewNote}) => Submission(
        id: id,
        charger: charger,
        submittedAt: submittedAt,
        status: status ?? this.status,
        submitter: submitter,
        reviewNote: reviewNote ?? this.reviewNote,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'charger': charger.toJson(),
        'at': submittedAt.toIso8601String(),
        'status': status.name,
        'by': submitter,
        'note': reviewNote,
      };

  factory Submission.fromJson(Map<String, dynamic> j) => Submission(
        id: j['id'] as String,
        charger: Charger.fromJson((j['charger'] as Map).cast<String, dynamic>()),
        submittedAt: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        status: SubmissionStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => SubmissionStatus.pending),
        submitter: j['by'] as String?,
        reviewNote: j['note'] as String?,
      );
}
