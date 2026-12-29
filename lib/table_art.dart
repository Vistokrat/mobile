import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data' show Float32List;
import 'package:material_ui/material_ui.dart';
import 'deck.dart';

class Felt extends CustomPainter {
  const Felt({this.ornament=true});
  final bool ornament;
  // One seamless tile for the whole table, reused during transitions and deals.
  static const _tilePixels=384;
  static final _grain=_makeGrain();
  static Paint _makeGrain(){
    final rng=math.Random(43);
    final points=Float32List.fromList(List.generate(7000,(_)=>rng.nextDouble()*_tilePixels));
    final recorder=ui.PictureRecorder();
    Canvas(recorder).drawRawPoints(ui.PointMode.points,points,line(const Color(0x12ecdab1),1.28));
    final picture=recorder.endRecording();
    final image=picture.toImageSync(_tilePixels,_tilePixels);
    picture.dispose();
    final shader=ui.ImageShader(image,TileMode.repeated,TileMode.repeated,
      Matrix4.diagonal3Values(.5,.5,1).storage,filterQuality:FilterQuality.low);
    image.dispose();
    return Paint()..shader=shader;
  }
  @override
  void paint(Canvas c, Size size) {
    final field=Offset.zero & size;
    c.drawRect(field,ink(green)..shader=const RadialGradient(
      center:Alignment(0,-.17),radius:1.04,
      colors:[Color(0xff226451),Color(0xff0c4237),Color(0xff052c27),Color(0xff041f1e)],
      stops:[0,.48,.8,1]).createShader(field));
    c.drawRect(field,_grain);
    if(!ornament)return;
    final center=Offset(size.width/2,size.height*.437);
    final radius=math.min(size.width*.425,size.height*.182);
    c.translate(center.dx,center.dy);
    for(final r in [radius,radius-5]) {
      c.drawCircle(Offset.zero,r,line(const Color(0x49eed9a3),.65));
    }
    for(var i=0;i<60;i++){
      c.rotate(math.pi/30);
      if(i%15==14) {
        pip(c,Suit.diamond,Offset(0,radius-2.5),12,brass);
      } else {
        c.drawLine(Offset(0,radius-10),Offset(0,radius-11.5),line(const Color(0x66e8cb93),1));
      }
    }
  }
  @override
  bool shouldRepaint(Felt oldDelegate)=>oldDelegate.ornament!=ornament;
}

class Dealer extends CustomPainter {
  const Dealer();
  @override
  void paint(Canvas c,Size size) {
    final at=size.center(Offset.zero);
    final r=size.width/2;
    c.drawCircle(at+const Offset(0,4),r,ink(const Color(0xaa041616))
      ..maskFilter=const MaskFilter.blur(BlurStyle.normal,2));
    c.translate(0,at.dy*.1);
    c.scale(1,.9);
    // The projected cylinder has a milled edge and a bevel on its top face.
    for(int i=0;i<32;i++) {
      final a=at+Offset.fromDirection(math.pi*i/32,r);
      final b=at+Offset.fromDirection(math.pi*(i+1)/32,r);
      const depth=Offset(0,3.8);
      c.drawPath(Path()..addPolygon([a,b,b+depth,a+depth],true),
        ink(i.isEven?const Color(0xff835426):const Color(0xffcb944f))..isAntiAlias=false);
    }
    c.drawCircle(at,r,ink(brass)..shader=const LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xffad762e),Color(0xffffe8ad),Color(0xffc28e49),Color(0xffffdc8c)]
    ).createShader(Offset.zero & size));
    c.drawCircle(at,r-3,line(const Color(0xff966831),1.2));
    c.drawCircle(at,r-4.5,line(ivory,.6));
  }
  @override
  bool shouldRepaint(Dealer oldDelegate)=>false;
}

class Crest extends CustomPainter {
  const Crest();
  @override
  void paint(Canvas c, Size size) {
    pip(c,Suit.spade,size.center(Offset.zero),size.width*.94,brass);
    pip(c,Suit.diamond,size.center(Offset.zero),size.width*.27,green);
  }
  @override
  bool shouldRepaint(Crest oldDelegate)=>false;
}
