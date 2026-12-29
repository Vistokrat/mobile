import 'package:flutter/gestures.dart' show GestureBinding, DragStartBehavior, PointerCancelEvent, PointerDownEvent, PointerEvent;
import 'package:material_ui/material_ui.dart';

import 'deck.dart' show ivory;

/// A controlled setting. The grip follows the finger, but the owner only
/// commits a value on release, never during a drag or a cancelled gesture.
class ClaySwitchTile extends StatefulWidget {
  const ClaySwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.contentPadding = EdgeInsets.zero,
    this.dense = false,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry contentPadding;
  final bool dense;

  @override
  State<ClaySwitchTile> createState() => _ClaySwitchTileState();
}

class _ClaySwitchTileState extends State<ClaySwitchTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController(
    vsync: this,
    value: widget.value ? 1 : 0,
    duration: const Duration(milliseconds: 155),
  );
  int? _pointer;
  bool _cancelled = false;
  bool _reduceMotion = false;
  bool get _enabled => widget.onChanged != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _settle();
  }

  @override
  void didUpdateWidget(ClaySwitchTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value ||
        _enabled != (oldWidget.onChanged != null)) {
      if (_pointer != null) _cancelled = true;
      _settle();
    }
  }

  void _settle() {
    final target = widget.value ? 1.0 : 0.0;
    if (_reduceMotion) {
      _position.value = target;
    } else {
      _position.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) {
      _cancel();
      return;
    }
    _pointer = event.pointer;
    _cancelled = false;
    // A second finger can land outside the row. Observe it only while held.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_observe);
    setState(() {});
  }

  void _observe(PointerEvent event) {
    if (event is PointerDownEvent && event.pointer != _pointer) _cancel();
  }

  void _cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _settle();
    setState(() {});
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerCancelEvent) _cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_observe);
    _pointer = null;
    setState(() {});
  }

  void _tap() {
    if (!_cancelled) widget.onChanged?.call(!widget.value);
  }

  void _drag(DragUpdateDetails details) {
    if (!_cancelled && _enabled) {
      _position.value += details.delta.dx / _GripPainter.travel;
    }
  }

  void _release(DragEndDetails details) {
    final next = _position.value >= .5;
    _settle();
    if (!_cancelled && next != widget.value) widget.onChanged?.call(next);
  }

  @override
  void dispose() {
    if (_pointer != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_observe);
    }
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pressed = _enabled && _pointer != null && !_cancelled;
    final grip = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: _enabled ? _drag : null,
      onHorizontalDragEnd: _enabled ? _release : null,
      onHorizontalDragCancel: _enabled ? _settle : null,
      child: SizedBox(
        width: 72,
        height: 48,
        child: Center(
          child: RepaintBoundary(
            child: AnimatedScale(
              duration: _reduceMotion ? Duration.zero : const Duration(milliseconds: 85),
              scale: pressed ? .96 : 1,
              child: CustomPaint(
                size: const Size(72, 40),
                painter: _GripPainter(_position),
              ),
            ),
          ),
        ),
      ),
    );
    final label = Padding(
      padding: EdgeInsets.symmetric(vertical: widget.dense ? 4 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DefaultTextStyle.merge(
            style: TextStyle(color: ivory, fontSize: widget.dense ? 15 : 16,
                fontWeight: FontWeight.w700, height: 1.28),
            child: widget.title,
          ),
          if (widget.subtitle != null) ...[
            const SizedBox(height: 3),
            DefaultTextStyle.merge(
              style: const TextStyle(color: Color(0xffb5d3c7), fontSize: 14, height: 1.35),
              child: widget.subtitle!,
            ),
          ],
        ],
      ),
    );
    return MergeSemantics(
      child: Semantics(
        enabled: _enabled,
        toggled: widget.value,
        onTap: _enabled ? () => widget.onChanged?.call(!widget.value) : null,
        child: Listener(
          onPointerDown: _enabled ? _down : null,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            excludeFromSemantics: true,
            onTap: _enabled ? _tap : null,
            child: Opacity(
              opacity: _enabled ? 1 : .55,
              child: Padding(
                padding: widget.contentPadding,
                child: LayoutBuilder(builder: (context, constraints) {
                  if (constraints.maxWidth < 220 ||
                      (constraints.maxWidth < 360 && MediaQuery.textScalerOf(context).scale(16) > 21)) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [label, Align(alignment: Alignment.centerRight, child: grip)],
                    );
                  }
                  return Row(children: [Expanded(child: label), const SizedBox(width: 12), grip]);
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One compact paint pass. All coordinates are local logical pixels.
/// The dark top bevel and pale lower lip make the well read as recessed.
class _GripPainter extends CustomPainter {
  _GripPainter(this.position) : super(repaint: position);
  final Animation<double> position;
  static const travel = 32.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = position.value;
    final paint = Paint();
    const rim = Rect.fromLTWH(0, 1, 72, 38);
    const well = Rect.fromLTWH(3, 4, 66, 32);
    const radius = Radius.circular(20);
    paint.shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xff031c19), Color(0xff0a352e), Color(0xff448773)],
      stops: [0, .48, 1],
    ).createShader(rim);
    canvas.drawRRect(RRect.fromRectAndRadius(rim, radius), paint);
    paint.shader = LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [
        Color.lerp(const Color(0xff021a17), const Color(0xff975220), t)!,
        Color.lerp(const Color(0xff08332b), const Color(0xffedac42), t)!,
        Color.lerp(const Color(0xff15453a), const Color(0xffffd477), t)!,
      ],
      stops: const [0, .34, 1],
    ).createShader(well);
    canvas.drawRRect(RRect.fromRectAndRadius(well, radius), paint);
    paint.shader = null;
    paint.style = PaintingStyle.stroke;
    paint.strokeWidth = 2.2;
    paint.strokeCap = StrokeCap.round;
    paint.strokeJoin = StrokeJoin.round;
    paint.color = Color.lerp(Colors.transparent, const Color(0xff533112), t)!;
    canvas.drawPath(Path()..moveTo(15, 20)..lineTo(18.5, 23.5)..lineTo(25, 16), paint);
    paint.color = Color.lerp(const Color(0xffb9d1c5), Colors.transparent, t)!;
    canvas.drawCircle(const Offset(52, 20), 4, paint);

    final center = Offset(20 + travel * t, 20);
    final shadow = center.translate(1.1, 1.5);
    paint.color = Colors.white;
    paint.style = PaintingStyle.fill;
    paint.shader = const RadialGradient(
      colors: [Color(0x87071612), Color(0x72071612), Color(0x00071612)],
      stops: [0, .78, 1],
    ).createShader(Rect.fromCircle(center: shadow, radius: 19));
    canvas.drawCircle(shadow, 19, paint);
    final disc = Rect.fromCircle(center: center, radius: 15);
    paint.shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xfffffff8), Color(0xfff9ebce), Color(0xffb6a37f)],
      stops: [0, .54, 1],
    ).createShader(disc);
    canvas.drawCircle(center, 15, paint);
    paint.shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xfffffbee), Color(0xfffff4d9), Color(0xffe6d6b8)],
    ).createShader(disc);
    canvas.drawCircle(center, 13.9, paint);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    final ribs = Path()
      ..moveTo(-6, -7)..lineTo(6, -7)
      ..moveTo(-8.5, -3.5)..lineTo(8.5, -3.5)
      ..moveTo(-9.5, 0)..lineTo(9.5, 0)
      ..moveTo(-8.5, 3.5)..lineTo(8.5, 3.5)
      ..moveTo(-6, 7)..lineTo(6, 7);
    paint.shader = null;
    paint.style = PaintingStyle.stroke;
    paint.strokeWidth = 1.15;
    paint.color = const Color(0x55967e56);
    canvas.drawPath(ribs, paint);
    canvas.translate(0, 1);
    paint.color = const Color(0xe6fffef5);
    canvas.drawPath(ribs, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GripPainter oldDelegate) => oldDelegate.position != position;
}
