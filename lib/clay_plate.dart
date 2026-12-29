import 'package:material_ui/material_ui.dart';
import 'clay.dart';
import 'deck.dart' show brass;

/// The highlight stays outside the Material so ink can follow the same contour.
class ClayPlate extends StatelessWidget {
  const ClayPlate({super.key, required this.child, this.radius = 20, this.inset = false});
  final Widget child;
  final double radius;
  final bool inset;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: claySurface(radius: radius, inset: inset),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class ClayEmblem extends StatelessWidget {
  const ClayEmblem(this.icon, {super.key, this.muted = false});
  final IconData icon;
  final bool muted;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: claySurface(radius: 18, inset: !muted),
    child: SizedBox.square(
      dimension: 36,
      child: Icon(icon, size: 21, color: muted ? const Color(0xffb7d0c6) : brass),
    ),
  );
}

/// Personal seal in the colours of the deck. No device or network identifiers.
class ProfileSeal extends StatelessWidget {
  const ProfileSeal({super.key, required this.name, this.side = 82});
  final String name;
  final double side;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: RepaintBoundary(
    child: SizedBox.square(dimension: side, child: Stack(fit: StackFit.expand, children: [
      const CustomPaint(painter: _SealPainter()),
      Positioned.fill(top: side * .25, bottom: side * .19,
        child: Center(child: FittedBox(child: Text(
          name.trim().isEmpty ? 'V' : name.trim().characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontFamily: 'Lora', fontSize: side * .35,
            fontWeight: FontWeight.w700, color: const Color(0xff17362c),
            shadows: const [Shadow(color: Color(0x99fffbe8), offset: Offset(0, 1))]))))),
    ])),
  ));
}

class _SealPainter extends CustomPainter {
  const _SealPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    const c = Offset(50, 50);
    final p = Paint();
    const bounds = Rect.fromLTWH(0, 0, 100, 100);
    final coin = Path()..addOval(const Rect.fromLTWH(4, 4, 92, 92));
    canvas.drawShadow(coin, const Color(0xb0001411), 6, false);
    p.shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xfffff8da), Color(0xffdca148), Color(0xff986331), Color(0xffffd991)],
      stops: [0,.38,.72,1]).createShader(bounds);
    canvas.drawCircle(c, 47, p);
    p.shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xff051e1a), Color(0xff205e50), Color(0xff2d7660)]).createShader(bounds);
    canvas.drawCircle(c, 44, p);
    p.shader = null;
    p.color = const Color(0x91f9d99b);
    p.style = PaintingStyle.stroke;
    p.strokeWidth = .9;
    canvas.drawCircle(c, 39.5, p);
    p.style = PaintingStyle.fill;
    final spade = Path()..moveTo(50, 19)
      ..cubicTo(42, 30, 21, 39, 21, 54)
      ..cubicTo(21, 68, 36, 74, 47, 64)
      ..quadraticBezierTo(46, 73, 38, 78)
      ..lineTo(62, 78)..quadraticBezierTo(54,73,53,64)
      ..cubicTo(64,74,79,68,79,54)
      ..cubicTo(79,39,58,30,50,19)..close();
    canvas.save();
    canvas.translate(0, 3);
    canvas.drawPath(spade, p..color = const Color(0xff815128));
    canvas.restore();
    p.shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xfffffae1), Color(0xffffe39b), Color(0xffedb45b)],
      stops: [0,.45,1]).createShader(const Rect.fromLTWH(20, 20, 60, 60));
    canvas.drawPath(spade, p);
    p.shader = null;
    canvas.drawPath(spade, p..style = PaintingStyle.stroke
      ..color = const Color(0x95fff4cd)..strokeWidth = 1.1);
  }
  @override
  bool shouldRepaint(_SealPainter oldDelegate) => false;
}

class ProfileMetric extends StatelessWidget {
  const ProfileMetric(this.icon, this.value, this.label, {super.key});
  final IconData icon;
  final String value, label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label, $value', excludeSemantics: true,
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 20, color: brass),
      const SizedBox(height: 4),
      FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(
        fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xfffff5db)))),
      Text(label, textAlign: TextAlign.center, style: const TextStyle(
        fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xffc7e0d5))),
    ]),
  );
}
