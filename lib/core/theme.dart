import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One complete set of Volt colours. [VoltColors] reads from the active one.
class VoltPalette {
  const VoltPalette({
    required this.isDark,
    required this.bg,
    required this.map,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.text2,
    required this.text3,
    required this.volt,
    required this.voltDeep,
    required this.onVolt,
    required this.blue,
    required this.amber,
    required this.red,
    required this.grey,
  });

  final bool isDark;
  final Color bg, map, surface, surface2, surface3, line, lineStrong;
  final Color text, text2, text3;
  final Color volt, voltDeep, onVolt, blue, amber, red, grey;

  static const dark = VoltPalette(
    isDark: true,
    bg: Color(0xFF0A0E13),
    map: Color(0xFF0D1218),
    surface: Color(0xFF121820),
    surface2: Color(0xFF19212B),
    surface3: Color(0xFF222C38),
    line: Color(0x14FFFFFF),
    lineStrong: Color(0x24FFFFFF),
    text: Color(0xFFF3F6F9),
    text2: Color(0xFFA3AEBB),
    text3: Color(0xFF7D8898),
    volt: Color(0xFF3CF2A0),
    voltDeep: Color(0xFF0F2A1E),
    onVolt: Color(0xFF04130C),
    blue: Color(0xFF5AA9FF),
    amber: Color(0xFFFFB547),
    red: Color(0xFFFF6B6B),
    grey: Color(0xFF6B7787),
  );

  /// Light: the brand green is deepened so text and icons on white stay
  /// readable (WCAG AA), with white on green buttons.
  static const light = VoltPalette(
    isDark: false,
    bg: Color(0xFFF3F5F8),
    map: Color(0xFFF8F4F0),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF2F4F7),
    surface3: Color(0xFFE3E8EE),
    line: Color(0x14000000),
    lineStrong: Color(0x26000000),
    text: Color(0xFF0E141B),
    text2: Color(0xFF4D5866),
    text3: Color(0xFF66717E),
    volt: Color(0xFF0B8F58),
    voltDeep: Color(0xFFDDF4E9),
    onVolt: Color(0xFFFFFFFF),
    blue: Color(0xFF1D6FD1),
    amber: Color(0xFFA85F00),
    red: Color(0xFFD33A3A),
    grey: Color(0xFF8792A0),
  );
}

/// Volt colour tokens — kept in one place so the whole app reads as one
/// system. They follow the active [VoltPalette] (light or dark).
abstract final class VoltColors {
  static VoltPalette _p = VoltPalette.dark;
  static VoltPalette get palette => _p;
  static void apply(VoltPalette p) => _p = p;

  static bool get isDark => _p.isDark;
  static Color get bg => _p.bg;
  static Color get map => _p.map;
  static Color get surface => _p.surface;
  static Color get surface2 => _p.surface2;
  static Color get surface3 => _p.surface3;
  static Color get line => _p.line;
  static Color get lineStrong => _p.lineStrong;
  static Color get text => _p.text;
  static Color get text2 => _p.text2;
  static Color get text3 => _p.text3;
  static Color get volt => _p.volt;
  static Color get voltDeep => _p.voltDeep;
  static Color get onVolt => _p.onVolt;
  static Color get blue => _p.blue;
  static Color get amber => _p.amber;
  static Color get red => _p.red;
  static Color get grey => _p.grey;

  /// Elevation shadow tuned per theme (stronger on dark, subtler on light).
  static List<BoxShadow> get floating => [
        BoxShadow(color: Color(isDark ? 0x73000000 : 0x26000000), blurRadius: 24, offset: const Offset(0, 8)),
      ];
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

  static TextStyle display(double size, {FontWeight weight = FontWeight.w700, Color? color, double? spacing}) => TextStyle(
        fontFamily: grotesk,
        fontSize: size,
        fontWeight: weight,
        fontVariations: _w(weight),
        color: color ?? VoltColors.text,
        letterSpacing: spacing ?? (size >= 28 ? -size * 0.035 : -0.2),
        height: 1.05,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle body(double size, {FontWeight weight = FontWeight.w500, Color? color, double height = 1.3}) => TextStyle(
        fontFamily: inter,
        fontSize: size,
        fontWeight: weight,
        fontVariations: _w(weight),
        color: color ?? VoltColors.text,
        height: height,
      );
}

ThemeData buildVoltTheme(VoltPalette p) {
  final dark = p.isDark;
  final base = ThemeData(useMaterial3: true, brightness: dark ? Brightness.dark : Brightness.light);
  final scheme = (dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
    primary: p.volt,
    onPrimary: p.onVolt,
    secondary: p.blue,
    onSecondary: p.bg,
    surface: p.surface,
    onSurface: p.text,
    error: p.red,
    onError: p.bg,
    surfaceContainerHighest: p.surface2,
    outline: p.lineStrong,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.surface,
    textTheme: base.textTheme.apply(fontFamily: VoltText.inter, bodyColor: p.text, displayColor: p.text),
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: p.text,
      elevation: 0,
      systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      modalBackgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(VoltRadii.xl))),
    ),
    dialogTheme: DialogThemeData(backgroundColor: p.surface, surfaceTintColor: Colors.transparent),
    sliderTheme: SliderThemeData(
      trackHeight: 10,
      activeTrackColor: p.volt,
      inactiveTrackColor: p.surface3,
      thumbColor: dark ? p.text : p.surface,
      overlayColor: p.volt.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13, elevation: 2),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onVolt : (dark ? p.text2 : p.surface)),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.volt : p.surface3),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? p.surface2 : const Color(0xFF1B232D),
      contentTextStyle: VoltText.body(14, color: dark ? p.text : Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(VoltRadii.md)),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.volt,
      selectionColor: p.volt.withValues(alpha: 0.3),
      selectionHandleColor: p.volt,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.volt),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.text),
  );
}
