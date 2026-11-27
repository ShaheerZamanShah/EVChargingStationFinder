import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Frame-time logger, enabled with `--dart-define=PERF_LOG=true`.
/// Every 2 s with activity it prints build/raster percentiles and how many
/// frames missed the display's frame budget.
class PerfMonitor {
  static const enabled = bool.fromEnvironment('PERF_LOG');
  static final _frames = <FrameTiming>[];

  static void start() {
    if (!enabled) return;
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    Stream.periodic(const Duration(seconds: 2)).listen((_) => _report());
  }

  static void _report() {
    if (_frames.isEmpty) return;
    final budget = 1000 / (PlatformDispatcher.instance.displays.firstOrNull?.refreshRate ?? 60);
    final build = _frames.map((f) => f.buildDuration.inMicroseconds / 1000).toList()..sort();
    final raster = _frames.map((f) => f.rasterDuration.inMicroseconds / 1000).toList()..sort();
    final total = _frames.map((f) => f.totalSpan.inMicroseconds / 1000).toList();
    final janky = _frames.where((f) => f.buildDuration.inMicroseconds / 1000 > budget || f.rasterDuration.inMicroseconds / 1000 > budget).length;
    double p(List<double> l, double q) => l[((l.length - 1) * q).round()];
    debugPrint('PERF frames=${_frames.length} budget=${budget.toStringAsFixed(1)}ms '
        'build p50=${p(build, .5).toStringAsFixed(1)} p90=${p(build, .9).toStringAsFixed(1)} max=${build.last.toStringAsFixed(1)} '
        'raster p50=${p(raster, .5).toStringAsFixed(1)} p90=${p(raster, .9).toStringAsFixed(1)} max=${raster.last.toStringAsFixed(1)} '
        'janky=$janky (${(janky * 100 / _frames.length).toStringAsFixed(0)}%) span-max=${total.reduce((a, b) => a > b ? a : b).toStringAsFixed(1)}');
    _frames.clear();
  }
}
