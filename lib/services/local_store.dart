import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import '../models/charger.dart';

/// Small JSON-file store in the app's private documents folder.
class JsonFile {
  JsonFile(this.name);
  final String name;
  File? _file;
  Timer? _debounce;

  Future<File> _f() async => _file ??= File('${(await getApplicationSupportDirectory()).path}/$name');

  Future<dynamic> read() async {
    try {
      final f = await _f();
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      return text.length > 200000 ? compute(jsonDecode, text) : jsonDecode(text);
    } catch (e) {
      debugPrint('JsonFile $name read failed: $e');
      return null;
    }
  }

  Future<void> write(Object data) async {
    try {
      final f = await _f();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('JsonFile $name write failed: $e');
    }
  }

  /// Coalesces bursts of writes (e.g. many map loads) into one.
  void writeSoon(Object Function() data, {Duration delay = const Duration(seconds: 4)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, () => write(data()));
  }
}

/// Chargers fetched from open data, kept between launches so the map is
/// populated instantly on start instead of waiting on public servers.
class ChargerCache {
  final _file = JsonFile('charger_cache_v1.json');

  Future<List<Charger>> load() async {
    final raw = await _file.read();
    if (raw is! List) return const [];
    final out = <Charger>[];
    for (final e in raw) {
      try {
        out.add(Charger.fromJson((e as Map).cast<String, dynamic>()));
      } catch (_) {}
    }
    return out;
  }

  void save(Iterable<Charger> chargers) =>
      _file.writeSoon(() => chargers.take(6000).map((c) => c.toJson()).toList());
}

/// Volt's researched Pakistan charger dataset, bundled as an asset.
class CuratedDataset {
  static const asset = 'assets/data/pk_chargers.json';

  Future<List<Charger>> load() async {
    try {
      final text = await rootBundle.loadString(asset);
      final raw = jsonDecode(text) as List;
      return [
        for (final e in raw) Charger.fromJson((e as Map).cast<String, dynamic>()).copyWith(origin: ChargerOrigin.curated),
      ];
    } catch (e) {
      debugPrint('Curated dataset unavailable: $e');
      return const [];
    }
  }
}
