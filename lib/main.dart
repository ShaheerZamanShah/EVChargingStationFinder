import 'dart:ui';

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
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // The vector map cancels tile jobs that scroll off screen; those surface as
  // harmless unhandled "Cancelled" errors. Swallow just those.
  PlatformDispatcher.instance.onError = (error, stack) => error.runtimeType.toString() == 'CancellationException';
  PerfMonitor.start();
  runApp(const VoltApp());
}

class VoltApp extends StatelessWidget {
  const VoltApp({super.key, this.state});

  /// Injected in tests.
  final AppState? state;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>(
      create: (_) => (state ?? AppState())..init(),
      child: MaterialApp(
        title: 'Volt',
        debugShowCheckedModeBanner: false,
        theme: buildVoltTheme(),
        darkTheme: buildVoltTheme(),
        themeMode: ThemeMode.dark,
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
              child: const Icon(Icons.bolt_rounded, size: 44, color: VoltColors.onVolt),
            ),
            const SizedBox(height: 18),
            Text('Volt', style: VoltText.display(30)),
          ]),
        ),
      );
}
