import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../models/charger.dart';

/// Scales down slightly while pressed — gives every tappable surface the same
/// tactile feel.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.haptic = true, this.scale = 0.97});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool haptic;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: enabled
          ? () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            }
          : null,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Floating square icon button used over the map.
class MapIconButton extends StatelessWidget {
  const MapIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.color,
    this.size = 48,
    this.background,
    this.child,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;
  final Color? color;
  final double size;
  final Color? background;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Pressable(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: background ?? VoltColors.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(VoltRadii.md),
              border: Border.all(color: VoltColors.line),
              boxShadow: floatingShadow,
            ),
            alignment: Alignment.center,
            child: child ?? Icon(icon, color: color ?? VoltColors.text, size: 22),
          ),
        ),
      ),
    );
  }
}

List<BoxShadow> get floatingShadow => VoltColors.floating;

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.loading = false,
    this.color,
    this.foreground,
    this.height = 58,
    this.trailingIcon,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final Color? color;
  final Color? foreground;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !loading;
    final color = this.color ?? VoltColors.volt;
    final foreground = this.foreground ?? VoltColors.onVolt;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: height,
          decoration: BoxDecoration(
            color: enabled ? color : VoltColors.surface3,
            borderRadius: BorderRadius.circular(18),
            boxShadow: enabled
                ? [BoxShadow(color: color.withValues(alpha: 0.28), blurRadius: 30, offset: const Offset(0, 12))]
                : null,
          ),
          alignment: Alignment.center,
          child: loading
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: foreground))
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[Icon(icon, color: enabled ? foreground : VoltColors.text3, size: 21), const SizedBox(width: 10)],
                    Text(label, style: VoltText.body(16, weight: FontWeight.w700, color: enabled ? foreground : VoltColors.text3)),
                    if (trailingIcon != null) ...[
                      const SizedBox(width: 10),
                      Icon(trailingIcon, color: enabled ? foreground : VoltColors.text3, size: 20),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, required this.onTap, this.icon, this.height = 48});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: VoltColors.surface2,
            borderRadius: BorderRadius.circular(VoltRadii.md),
            border: Border.all(color: VoltColors.lineStrong),
          ),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 19, color: VoltColors.text), const SizedBox(width: 8)],
            Text(label, style: VoltText.body(14, weight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 5,
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          decoration: BoxDecoration(color: VoltColors.text.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(3)),
        ),
      );
}

/// Colour that represents a charger on the map and in lists.
Color chargerColor(Charger c) {
  if (c.isPending) return VoltColors.amber;
  switch (c.status) {
    case ChargerStatus.offline:
      return VoltColors.grey;
    case ChargerStatus.partial:
      return VoltColors.amber;
    default:
      return c.isFast ? VoltColors.volt : VoltColors.blue;
  }
}

class ChargerAvatar extends StatelessWidget {
  const ChargerAvatar({super.key, required this.charger, this.size = 44, this.label});

  final Charger charger;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final color = chargerColor(charger);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(size * 0.32)),
      alignment: Alignment.center,
      child: label != null
          ? Text(label!, style: VoltText.display(size * 0.38, color: color))
          : Icon(charger.home ? Icons.home_rounded : Icons.bolt_rounded, color: color, size: size * (charger.home ? 0.46 : 0.52)),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});

  final ChargerStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      ChargerStatus.operational => ('Operational', VoltColors.volt),
      ChargerStatus.partial => ('Partly working', VoltColors.amber),
      ChargerStatus.offline => ('Out of service', VoltColors.red),
      ChargerStatus.unknown => ('Status not reported', VoltColors.text2),
    };
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: VoltText.body(11.5, weight: FontWeight.w600, color: color)),
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.highlight = false, this.loading = false});

  final String label;
  final String value;
  final bool highlight;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: highlight ? VoltColors.volt.withValues(alpha: 0.10) : VoltColors.surface2,
        borderRadius: BorderRadius.circular(VoltRadii.md),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: VoltText.body(11.5, color: VoltColors.text2)),
        const SizedBox(height: 6),
        SizedBox(
          height: 24,
          child: loading
              ? const Align(alignment: Alignment.centerLeft, child: ShimmerBar(width: 56, height: 16))
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: VoltText.display(20, color: highlight ? VoltColors.volt : VoltColors.text)),
                ),
        ),
      ]),
    );
  }
}

/// Lightweight pulsing placeholder.
class ShimmerBar extends StatefulWidget {
  const ShimmerBar({super.key, this.width = 80, this.height = 14, this.radius = 6});

  final double width;
  final double height;
  final double radius;

  @override
  State<ShimmerBar> createState() => _ShimmerBarState();
}

class _ShimmerBarState extends State<ShimmerBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 0.35, end: 0.8).animate(_c),
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(color: VoltColors.surface3, borderRadius: BorderRadius.circular(widget.radius)),
        ),
      );
}

/// Reports its child's size after layout.
class MeasureSize extends SingleChildRenderObjectWidget {
  const MeasureSize({super.key, required this.onChange, required Widget super.child});

  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureRender(onChange);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _MeasureRender).onChange = onChange;
}

class _MeasureRender extends RenderProxyBox {
  _MeasureRender(this.onChange);

  ValueChanged<Size> onChange;
  Size? _old;

  @override
  void performLayout() {
    super.performLayout();
    final s = child?.size ?? Size.zero;
    if (s == _old) return;
    _old = s;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(s));
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: VoltColors.surface2, borderRadius: BorderRadius.circular(18)),
          child: Icon(icon, color: VoltColors.text2, size: 26),
        ),
        const SizedBox(height: 14),
        Text(title, textAlign: TextAlign.center, style: VoltText.display(18, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(message, textAlign: TextAlign.center, style: VoltText.body(14, color: VoltColors.text2, weight: FontWeight.w400)),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]),
    );
  }
}
