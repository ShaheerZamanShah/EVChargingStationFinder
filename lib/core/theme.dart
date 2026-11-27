import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Volt colour tokens — kept in one place so the whole app reads as one system.
abstract final class VoltColors {
  static const bg = Color(0xFF0A0E13);
  static const map = Color(0xFF0D1218);
  static const surface = Color(0xFF121820);
  static const surface2 = Color(0xFF19212B);
  static const surface3 = Color(0xFF222C38);
  static const line = Color(0x14FFFFFF);
  static const lineStrong = Color(0x24FFFFFF);
  static const text = Color(0xFFF3F6F9);
  static const text2 = Color(0xFFA3AEBB);
  static const text3 = Color(0xFF7D8898);
  static const volt = Color(0xFF3CF2A0);
  static const voltDeep = Color(0xFF0F2A1E);
  static const onVolt = Color(0xFF04130C);
  static const blue = Color(0xFF5AA9FF);
  static const amber = Color(0xFFFFB547);
  static const red = Color(0xFFFF6B6B);
  static const grey = Color(0xFF6B7787);
}

abstract final class VoltRadii {
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 28.0;
}

/// Type uses bundled variable fonts (no runtime downloads, so no text
/// reflow on first launch). The weight axis is set explicitly.
abstract final class VoltText {
  static const inter = 'Inter';
  static const grotesk = 'SpaceGrotesk';

  static List<FontVariation> _w(FontWeight w) => [FontVariation('wght', w.value.toDouble())];

  static TextStyle display(double size, {FontWeight weight = FontWeight.w700, Color color = VoltColors.text, double? spacing}) =>
      TextStyle(
        fontFamily: grotesk,
        fontSize: size,
        fontWeight: weight,
        fontVariations: _w(weight),
        color: color,
        letterSpacing: spacing ?? (size >= 28 ? -size * 0.035 : -0.2),
        height: 1.05,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle body(double size, {FontWeight weight = FontWeight.w500, Color color = VoltColors.text, double height = 1.3}) =>
      TextStyle(
        fontFamily: inter,
        fontSize: size,
        fontWeight: weight,
        fontVariations: _w(weight),
        color: color,
        height: height,
      );
}

ThemeData buildVoltTheme() {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark);
  const scheme = ColorScheme.dark(
    primary: VoltColors.volt,
    onPrimary: VoltColors.onVolt,
    secondary: VoltColors.blue,
    onSecondary: VoltColors.bg,
    surface: VoltColors.surface,
    onSurface: VoltColors.text,
    error: VoltColors.red,
    onError: VoltColors.bg,
    surfaceContainerHighest: VoltColors.surface2,
    outline: VoltColors.lineStrong,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: VoltColors.bg,
    canvasColor: VoltColors.surface,
    textTheme: base.textTheme.apply(
      fontFamily: VoltText.inter,
      bodyColor: VoltColors.text,
      displayColor: VoltColors.text,
    ),
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: VoltColors.surface,
      modalBackgroundColor: VoltColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: false,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(VoltRadii.xl))),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 10,
      activeTrackColor: VoltColors.volt,
      inactiveTrackColor: VoltColors.surface3,
      thumbColor: VoltColors.text,
      overlayColor: VoltColors.volt.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13, elevation: 2),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VoltColors.onVolt : VoltColors.text2),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VoltColors.volt : VoltColors.surface3),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: VoltColors.surface2,
      contentTextStyle: VoltText.body(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(VoltRadii.md)),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: VoltColors.volt,
      selectionColor: VoltColors.volt.withValues(alpha: 0.3),
      selectionHandleColor: VoltColors.volt,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: VoltColors.volt),
    dividerTheme: const DividerThemeData(color: VoltColors.line, thickness: 1, space: 1),
  );
}
