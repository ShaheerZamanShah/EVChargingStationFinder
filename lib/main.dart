import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/perf.dart';
import 'core/theme.dart';
import 'state/app_state.dart';
import 'ui/screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  PerfMonitor.start();
  runApp(const VoltApp());
}

class VoltApp extends StatefulWidget {
  const VoltApp({super.key, this.state});

  /// Injected in tests.
  final AppState? state;

  @override
  State<VoltApp> createState() => _VoltAppState();
}

/// Owns the app's light/dark palette: follows the user's setting (or the
/// system), and repaints the whole app in place when it changes — without
/// resetting the map, sheets or anything else on screen.
class _VoltAppState extends State<VoltApp> with WidgetsBindingObserver {
  late final AppState _state = (widget.state ?? AppState())..init();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.removeListener(_sync);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _sync();

  bool get _wantDark => switch (_state.appTheme) {
        AppTheme.dark => true,
        AppTheme.light => false,
        AppTheme.system => PlatformDispatcher.instance.platformBrightness == Brightness.dark,
      };

  void _sync() {
    final dark = _wantDark;
    if (dark == VoltColors.isDark && mounted && _applied) return;
    _applied = true;
    VoltColors.apply(dark ? VoltPalette.dark : VoltPalette.light);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    ));
    if (mounted) {
      setState(() {});
      // Widgets read VoltColors directly, so ask every one to rebuild.
      WidgetsBinding.instance.reassembleApplication();
    }
  }

  bool _applied = false;

  @override
  Widget build(BuildContext context) {
    final palette = VoltColors.palette;
    return ChangeNotifierProvider<AppState>.value(
      value: _state,
      child: MaterialApp(
        title: 'Volt',
        debugShowCheckedModeBanner: false,
        theme: buildVoltTheme(palette),
        themeAnimationDuration: Duration.zero,
        home: const _Gate(),
      ),
    );
  }
}
/// Shows a branded splash until preferences are loaded, then the map.
class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final ready = context.select<AppState, bool>((s) => s.ready);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      child: ready ? const HomeScreen() : const _Splash(),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: VoltColors.bg,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: VoltColors.volt,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [BoxShadow(color: VoltColors.volt.withValues(alpha: 0.4), blurRadius: 40)],
              ),
              child: Icon(Icons.bolt_rounded, size: 44, color: VoltColors.onVolt),
            ),
            const SizedBox(height: 18),
            Text('Volt', style: VoltText.display(30)),
          ]),
        ),
      );
}
