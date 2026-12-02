import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// A rendered map icon: PNG bytes at [pixelRatio], plus how far the visual
/// "tip" sits above the image's bottom edge (shadow padding), so the symbol
/// layer can anchor the tip exactly on the coordinate.
class PinImage {
  const PinImage(this.bytes, this.pixelRatio, this.tipOffset);
  final Uint8List bytes;
  final double pixelRatio;
  final double tipOffset;
}

/// Draws Volt's map pins once, as bitmaps, for MapLibre symbol layers.
/// Because they're pre-rendered, soft shadows and glows cost nothing while
/// the map moves.
class PinFactory {
  PinFactory(this.pixelRatio);

  final double pixelRatio;
  final Map<String, PinImage> _cache = {};

  static const _shadowPad = 6.0;

  Future<PinImage> get(String key) async => _cache[key] ??= await _render(key);

  /// Key grammar (all parts colon-separated, first part = theme 'd'/'l'):
  /// `  c:<colorKey>:<label|->:<home 0/1>:<selected 0/1>   charger pin`
  /// `  r:<n>:<selected 0/1>                               ranked pin`
  /// `  dot                                                small reachable dot`
  /// `  s:<n>                                              trip stop`
  /// `  dest / origin`
  static String charger(String colorKey, String? label, {bool home = false, bool selected = false}) =>
      '${_t()}:c:$colorKey:${label ?? '-'}:${home ? 1 : 0}:${selected ? 1 : 0}';
  static String ranked(int n, {bool selected = false}) => '${_t()}:r:$n:${selected ? 1 : 0}';
  static String dot() => '${_t()}:dot';
  static String stop(int n) => '${_t()}:s:$n';
  static String dest() => '${_t()}:dest';
  static String origin() => '${_t()}:origin';

  static String _t() => VoltColors.isDark ? 'd' : 'l';

  static Color colorFor(String key) => switch (key) {
        'fast' => VoltColors.volt,
        'ac' => VoltColors.blue,
        'partial' || 'pending' => VoltColors.amber,
        'offline' => VoltColors.grey,
        _ => VoltColors.volt,
      };

  Future<PinImage> _render(String key) {
    final p = key.split(':');
    final kind = p[1];
    switch (kind) {
      case 'c':
        return _pill(
          color: colorFor(p[2]),
          label: p[3] == '-' ? null : p[3],
          icon: p[4] == '1' ? Icons.home_rounded : Icons.bolt_rounded,
          filled: p[5] == '1',
          scale: p[5] == '1' ? 1.18 : 1,
        );
      case 'r':
        return _pill(color: VoltColors.volt, label: p[2], icon: Icons.bolt_rounded, filled: true, scale: p[3] == '1' ? 1.18 : 1);
      case 'dot':
        return _dot();
      case 's':
        return _stop(p[2]);
      case 'dest':
        return _dest();
      default:
        return _origin();
    }
  }

  Future<PinImage> _paint(Size size, void Function(Canvas c) draw, double tipOffset) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(pixelRatio);
    draw(canvas);
    final img = await rec.endRecording().toImage((size.width * pixelRatio).ceil(), (size.height * pixelRatio).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return PinImage(data!.buffer.asUint8List(), pixelRatio, tipOffset);
  }

  TextPainter _glyph(IconData icon, double size, Color color) => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color, height: 1),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  TextPainter _text(String s, double size, Color color) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontFamily: VoltText.grotesk,
            fontSize: size,
            fontWeight: FontWeight.w700,
            fontVariations: const [FontVariation('wght', 700)],
            color: color,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  Future<PinImage> _pill({required Color color, required String? label, required IconData icon, required bool filled, double scale = 1}) {
    const h = 30.0, tailH = 6.0, tailW = 11.0, border = 1.6;
    final fg = filled ? VoltColors.onVolt : color;
    final glyph = _glyph(icon, icon == Icons.home_rounded ? 15 : 17, fg);
    final text = label == null ? null : _text(label, 13, fg);
    final contentW = glyph.width + (text == null ? 0 : text.width + 1);
    final w = math.max(h, contentW + 6 + (text == null ? 6 : 10));
    final pad = _shadowPad + (filled ? 4 : 0);
    final size = Size((w * scale) + pad * 2, (h + tailH) * scale + pad * 2);
    return _paint(size, (c) {
      c.translate(pad, pad);
      c.scale(scale);
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(h / 2));
      final tail = Path()
        ..moveTo(w / 2 - tailW / 2, h - 1)
        ..lineTo(w / 2 + tailW / 2, h - 1)
        ..lineTo(w / 2, h + tailH)
        ..close();
      // soft drop shadow (+ glow when filled)
      c.drawRRect(rr.shift(const Offset(0, 2.5)), Paint()
        ..color = Colors.black.withValues(alpha: VoltColors.isDark ? 0.55 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5));
      if (filled) {
        c.drawRRect(rr.inflate(2.5), Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      }
      c.drawPath(tail, Paint()..color = color);
      c.drawRRect(rr, Paint()..color = filled ? color : VoltColors.surface);
      c.drawRRect(rr.deflate(border / 2), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = border
        ..color = color);
      final startX = (w - contentW) / 2 + (text == null ? 0 : -1);
      glyph.paint(c, Offset(startX, (h - glyph.height) / 2));
      text?.paint(c, Offset(startX + glyph.width + 1, (h - text.height) / 2 + 0.5));
    }, pad);
  }

  Future<PinImage> _dot() {
    const d = 14.0;
    const pad = 4.0;
    return _paint(const Size(d + pad * 2, d + pad * 2), (c) {
      final center = const Offset(pad + d / 2, pad + d / 2);
      c.drawCircle(center + const Offset(0, 1), d / 2, Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      c.drawCircle(center, d / 2, Paint()..color = VoltColors.onVolt);
      c.drawCircle(center, d / 2 - 2, Paint()..color = VoltColors.volt);
    }, 0);
  }

  Future<PinImage> _stop(String n) {
    const h = 32.0, stem = 8.0;
    final glyph = _glyph(Icons.ev_station_rounded, 17, VoltColors.onVolt);
    final text = _text(n, 14, VoltColors.onVolt);
    final w = glyph.width + text.width + 2 + 18;
    const pad = 10.0;
    return _paint(Size(w + pad * 2, h + stem + pad * 2), (c) {
      c.translate(pad, pad);
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(h / 2));
      c.drawRRect(rr.inflate(4), Paint()
        ..color = VoltColors.volt.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      c.drawRect(Rect.fromLTWH(w / 2 - 1.5, h - 1, 3, stem + 1), Paint()..color = VoltColors.volt);
      c.drawRRect(rr, Paint()..color = VoltColors.volt);
      c.drawRRect(rr.deflate(1), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = VoltColors.onVolt);
      glyph.paint(c, Offset(8, (h - glyph.height) / 2));
      text.paint(c, Offset(8 + glyph.width + 2, (h - text.height) / 2 + 0.5));
    }, pad);
  }

  Future<PinImage> _dest() {
    const s = 46.0;
    const pad = 6.0;
    final glyph = _glyph(Icons.location_on_rounded, s, VoltColors.red);
    final shadow = _glyph(Icons.location_on_rounded, s, Colors.black.withValues(alpha: 0.4));
    return _paint(const Size(s + pad * 2, s + pad * 2), (c) {
      c.save();
      c.translate(pad, pad + 2);
      c.drawCircle(Offset(s / 2, s * 0.38), s * 0.16, Paint()..color = Colors.white);
      c.restore();
      c.saveLayer(null, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2));
      shadow.paint(c, const Offset(pad, pad + 2));
      c.restore();
      glyph.paint(c, const Offset(pad, pad));
    }, pad + s * 0.06);
  }

  Future<PinImage> _origin() {
    const d = 22.0;
    return _paint(const Size(d + 4, d + 4), (c) {
      const center = Offset(d / 2 + 2, d / 2 + 2);
      c.drawCircle(center, d / 2, Paint()..color = VoltColors.blue);
      c.drawCircle(center, d / 2 - 4, Paint()..color = VoltColors.bg);
    }, 0);
  }
}
