import 'l10n/catalog.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

enum Suit {
  spade('пики'), heart('червы'), club('трефы'), diamond('бубны');
  const Suit(this.label);
  final String label;
  Color get ink => this == heart || this == diamond
      ? const Color(0xffb52339) : const Color(0xff142231);
}

enum Rank {
  seven('7'), eight('8'), nine('9'), ten('10'), jack('В'), queen('Д'), king('К'), ace('Т');
  const Rank(this.mark);
  final String mark;
}

typedef PlayingCard = ({Rank rank, Suit suit});

const brass = Color(0xffe6c286);
const ivory = Color(0xfffff5db);
const green = Color(0xff092e28);

TextStyle choiceStyle(bool selected) => TextStyle(
  color:selected ? green : ivory, fontWeight:FontWeight.w700,
);

Paint ink(Color color) => Paint()..color = color;
Paint line(Color color, double width) => ink(color)
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

void pip(Canvas c, Suit suit, Offset at, double width, [Color? color]) {
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(width / 100);
  final p = Path();
  switch (suit) {
    case Suit.diamond:
      p.addPolygon(const [Offset(0,-54),Offset(42,0),Offset(0,54),Offset(-42,0)], true);
    case Suit.heart:
      p.moveTo(0,48);
      p.cubicTo(-8,34,-50,8,-50,-17);
      p.cubicTo(-50,-51,-14,-56,0,-29);
      p.cubicTo(14,-56,50,-51,50,-17);
      p.cubicTo(50,8,8,34,0,48);
      p.close();
    case Suit.club:
    case Suit.spade:
      if (suit == Suit.spade) {
        p.moveTo(0,-55);
        p.cubicTo(12,-36,50,-13,50,9);
        p.cubicTo(50,38,18,44,0,19);
        p.cubicTo(-18,44,-50,38,-50,9);
        p.cubicTo(-50,-13,-12,-36,0,-55);
        p.close();
      } else {
        for (final o in const [Offset(0,-29),Offset(-26,10),Offset(26,10)]) {
          p.addOval(Rect.fromCircle(center:o,radius:24));
        }
      }
      c.drawPath(Path()..moveTo(-5,-12)..quadraticBezierTo(1,33,-22,50)
        ..lineTo(22,50)..quadraticBezierTo(-1,33,5,-12)..close(),ink(color ?? suit.ink));
  }
  c.drawPath(p,ink(color ?? suit.ink));
  c.restore();
}

class CardModel extends StatelessWidget {
  const CardModel(this.card, {super.key, this.flip=0, this.tilt=-0.16, this.width=96,this.cache=true,this.isolate=true});
  final bool cache;
  // When the whole deal moves, paint the cached backs into one shared layer.
  final bool isolate;
  final PlayingCard card;
  final double flip, tilt, width;
  @override
  Widget build(BuildContext context) {
    final size = Size(width,width*1.46);
    Localizations.maybeLocaleOf(context);
    final stock = _Stock(card,flip,tilt,gameTerm(card.rank.mark));
    final pixels = (width * MediaQuery.devicePixelRatioOf(context)).ceil();
    final art = CustomPaint(size:size,
      painter: cache && (flip == 0 || flip == math.pi) && pixels <= 256
          ? _CachedStock(stock, pixels <= 128 ? 128 : pixels <= 192 ? 192 : 256)
          : stock);
    return isolate ? RepaintBoundary(child: art) : art;
  }
}

// Cache the projected art, including the shadow. Moving cards can then share a
// texture. Intermediate flip angles stay vector and never enter the cache.
class _CachedStock extends CustomPainter with WidgetsBindingObserver {
  const _CachedStock(this.stock,this.pixels);
  final _Stock stock;
  final int pixels;
  static final _images = <(PlayingCard?,double,int,String),ui.Image>{};
  static const _limit = 24;
  static const _margin = 16.0;

  @override
  void didHaveMemoryPressure() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    WidgetsBinding.instance.removeObserver(this);
  }

  ui.Image _render() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixels/100)..translate(_margin,_margin);
    stock.paint(canvas, const Size(100,146));
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(((100+2*_margin)*pixels/100).ceil(),
        ((146+2*_margin)*pixels/100).ceil());
    } finally {
      picture.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final key = (stock.flip == 0 ? stock.card : null, stock.tilt, pixels, stock.flip == 0 ? stock.mark : '');
    if (_images.isEmpty) WidgetsBinding.instance.addObserver(this);
    final image = _images.remove(key) ?? _render();
    _images[key] = image;
    if (_images.length > _limit) _images.remove(_images.keys.first)!.dispose();
    canvas.save();
    canvas.scale(size.width/pixels);
    canvas.drawImage(image,Offset(-_margin*pixels/100,-_margin*pixels/100),
      Paint()..filterQuality=FilterQuality.low);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CachedStock old) =>
    pixels != old.pixels || stock.shouldRepaint(old.stock);
}

class _Stock extends CustomPainter {
  const _Stock(this.card,this.flip,this.tilt,this.mark);
  final String mark;
  final PlayingCard card;
  final double flip, tilt;
  static const face = Rect.fromLTWH(0,0,100,146);
  static final slab = RRect.fromRectAndRadius(face,const Radius.circular(7));
  static final ring = Path()..addRRect(slab);
  static final rim = _rim();
  static List<Offset> _rim() {
    final path = ring.computeMetrics().first;
    final points = [for(var i=0;i<128;i++) path.getTangentForOffset(path.length*i/128)!.position];
    return [for(final p in points) if ((p.dx <= 10 || p.dx >= 90) &&
      (p.dy <= 10 || p.dy >= 136)) p];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final reverse = math.cos(flip)<0;
    final view = Matrix4.identity()..setEntry(3,2,-1/540)
      ..rotateX(tilt)..rotateY(flip)..translateByDouble(-50,-73,0,1);
    // Two rounded planes and the exposed quads form a thin solid in local space.
    List<Offset> project(double z) {
      final m = view.clone()..translateByDouble(0,0,z,1);
      return [for(final p in rim) MatrixUtils.transformPoint(m,p)];
    }
    canvas.save();
    canvas.translate(size.width/2,size.height/2);
    canvas.scale(size.width/100);
    final front = project(1.05);
    final back = project(-1.05);
    final shadow = Path()..addPolygon(reverse?back:front,true);
    canvas.drawPath(shadow.shift(const Offset(0,5)),ink(const Color(0x73000809))
      ..maskFilter=const MaskFilter.blur(BlurStyle.normal,4));
    for (var i=0;i<rim.length;i++) {
      final j = (i+1)%rim.length;
      final edge = front[j]-front[i];
      final side = back[i]-front[i];
      if ((edge.dx*side.dy-edge.dy*side.dx)>=0) continue;
      final shade = Color.lerp(const Color(0xff836345),const Color(0xffecdfc2),
        (edge.dx.abs()/math.max(.001,edge.distance)).clamp(0,1))!;
      canvas.drawPath(Path()..addPolygon([front[i],front[j],back[j],back[i]],true),
        ink(shade)..isAntiAlias=false);
    }
    if(reverse) {
      view..translateByDouble(100,0,-1.05,1)..scaleByDouble(-1,1,1,1);
    } else {
      view.translateByDouble(0,0,1.05,1);
    }
    canvas.transform(view.storage);
    canvas.drawRRect(slab,ink(ivory)..shader=const LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xfffffff9),Color(0xfff9f4e7),Color(0xffe9e1d0)]).createShader(face));
    if(reverse) { _back(canvas); } else { _front(canvas); }
    canvas.drawRRect(slab.deflate(.6),line(const Color(0xbffffef3),1.2));
    canvas.restore();
  }

  void _back(Canvas c) {
    final field=slab.deflate(4);
    c.drawRRect(field,ink(const Color(0xff173b4c)));
    c.drawRRect(field.deflate(3),line(brass,1.1));
    c.save();
    c.clipRRect(field.deflate(5));
    for(double x=-70;x<200;x+=12) {
      for(final d in [-1,1]) {
        c.drawLine(Offset(x,0),Offset(x+d*146,146),line(const Color(0x88e6c286),.85));
      }
    }
    c.restore();
    for(final r in [24.0,20.0]) {
      c.drawCircle(face.center,r,ink(const Color(0xff143247)));
      c.drawCircle(face.center,r,line(brass,1.3));
    }
    pip(c,Suit.spade,face.center,26,brass);
  }

  void _front(Canvas c) {
    final suit=card.suit;
    final rank=card.rank;
    final label = TextPainter(text:TextSpan(text:mark,style:TextStyle(
        color:suit.ink,fontFamily:'Lora',fontSize:rank==Rank.ten?20:25,
        fontVariations:const [FontVariation('wght',700)])),textDirection:TextDirection.ltr)..layout();
    for(var side=0;side<2;side++) {
      label.paint(c,Offset(14-label.width/2,16-label.height/2));
      pip(c,suit,const Offset(14,39),16);
      c.translate(100,146);
      c.rotate(math.pi);
    }
    label.dispose();
    if(rank==Rank.ace) {
      for(int i=0;i<48;i++){
        c.save(); c.translate(50,73); c.rotate(i*math.pi/24);
        c.drawLine(const Offset(0,26),Offset(0,i.isEven?33:30),line(brass,1));
        c.restore();
      }
      pip(c,suit,face.center,46);
    } else if(rank.index>=Rank.jack.index) {
      _court(c);
    } else {
      final rows = rank==Rank.seven || rank==Rank.eight ? [23.0,73.0,123.0] : [21.0,55.0,91.0,125.0];
      for(final y in rows) {
        for(final x in [36.0,64.0]) { _small(c,x,y); }
      }
      if(rank==Rank.nine) { _small(c,50,73); }
      else {
        _small(c,50,rank==Rank.ten?38:48);
        if(rank!=Rank.seven) { _small(c,50,rank==Rank.ten?108:98); }
      }
    }
  }

  void _small(Canvas c,double x,double y){
    c.save(); c.translate(x,y);
    if(y>73) c.rotate(math.pi);
    pip(c,card.suit,Offset.zero,17.5);
    c.restore();
  }

  void _court(Canvas c){
    final dark=card.suit.ink;
    const gold=Color(0xffc29951);
    final king=card.rank==Rank.king, queen=card.rank==Rank.queen;
    final frame=RRect.fromRectAndRadius(const Rect.fromLTWH(26,14,48,118),const Radius.circular(22));
    c.drawRRect(frame,ink(dark));
    c.drawRRect(frame.deflate(2),line(gold,1));
    for(var i=0;i<2;i++){
      c.drawCircle(const Offset(50,44),18,ink(gold));
      c.drawCircle(const Offset(50,44),15,ink(dark));
      c.drawPath(Path()..moveTo(41,36)..lineTo(59,36)..lineTo(59,43)..lineTo(64,48)
        ..lineTo(59,49)..lineTo(58,55)..lineTo(51,55)..lineTo(51,61)..lineTo(37,56)
        ..quadraticBezierTo(47,49,41,36),ink(ivory));
      c.drawCircle(const Offset(55,43),1.5,ink(dark));
      if(king) {
        c.drawPath(Path()..moveTo(47,46)..lineTo(58,51)..lineTo(61,50)..lineTo(55,62)
          ..lineTo(45,53)..close(),ink(gold));
      }
      if(queen) {
        c.drawCircle(const Offset(42,48),4,ink(brass));
        c.drawCircle(const Offset(42,48),2,ink(ivory));
      }
      final crown=Path()..moveTo(38,37)..lineTo(33,king?21:30)..lineTo(43,30)
        ..lineTo(50,20)..lineTo(56,30)..lineTo(65,king?21:30)..lineTo(61,37)..close();
      if(king||queen) {c.drawPath(crown,ink(brass));}
      else {c.drawOval(const Rect.fromLTWH(34,26,28,12),ink(brass));}
      pip(c,card.suit,const Offset(50,31),7);
      c.drawPath(Path()..moveTo(29,55)..lineTo(71,73)..lineTo(29,73)..close(),ink(gold));
      c.drawLine(const Offset(29,60),const Offset(59,73),line(dark,2));
      c.translate(100,146); c.rotate(math.pi);
    }
    c.drawCircle(face.center,9,ink(ivory));
    pip(c,card.suit,face.center,12);
  }

  @override
  bool shouldRepaint(_Stock old) => mark!=old.mark || card!=old.card || flip!=old.flip || tilt!=old.tilt;
}
