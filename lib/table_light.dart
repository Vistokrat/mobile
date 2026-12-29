import 'dart:developer' as developer;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'table_art.dart';

/// Programs are cached by Flutter. Each surface owns its mutable uniforms.
class TableLight extends StatefulWidget {
  const TableLight.felt({super.key, this.load = ui.FragmentProgram.fromAsset})
    : _card = false;
  const TableLight.glint({super.key, this.load = ui.FragmentProgram.fromAsset})
    : _card = true;

  final Future<ui.FragmentProgram> Function(String) load;
  final bool _card;

  @override
  State<TableLight> createState() => _TableLightState();
}

class _TableLightState extends State<TableLight> {
  ui.FragmentShader? _shader;
  Object? _request;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TableLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget._card != oldWidget._card || widget.load != oldWidget.load) {
      _shader?.dispose();
      _shader = null;
      _load();
    }
  }

  Future<void> _load() async {
    final request = _request = Object();
    final card = widget._card;
    final path = card ? 'shaders/card_glint.frag' : 'shaders/felt.frag';
    try {
      final program = await widget.load(path);
      if (!mounted || _request != request) return;
      final shader = program.fragmentShader();
      setState(() => _shader = shader);
    } catch (error, stack) {
      developer.log('Using static artwork for $path', name: 'preferans.render',
          error: error, stackTrace: stack);
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (!widget._card) {
      return CustomPaint(
        painter: shader == null
            ? const Felt(ornament: false)
            : _Lighting(shader),
      );
    }
    if (shader == null || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 460),
          builder: (_, progress, _) => progress == 1
              ? const SizedBox.shrink()
              : CustomPaint(painter: _Lighting(shader, progress)),
        ),
      ),
    );
  }
}

class _Lighting extends CustomPainter {
  const _Lighting(this.shader, [this.progress]);
  final ui.FragmentShader shader;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height);
    final rect = Offset.zero & size;
    if (progress case final t?) {
      shader.setFloat(2, t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(size.width * .07)),
        Paint()..shader = shader,
      );
    } else {
      canvas.drawRect(rect, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_Lighting old) =>
      old.shader != shader || old.progress != progress;
}
