import 'l10n/catalog.dart';
import 'dart:math' as math;
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'deck.dart';
import 'brand.dart';
import 'clay.dart';

class LobbyTable extends StatefulWidget{
  const LobbyTable({super.key,required this.actions,this.diagnosticsButton});
  final List<Widget> actions;
  final Widget? diagnosticsButton;
  @override State<LobbyTable> createState()=>_LobbyTableState();
}

class _LobbyTableState extends State<LobbyTable>{
  final _scroll=ScrollController();
  @override void dispose(){
    _scroll.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>Stack(children:[
    SafeArea(child:LayoutBuilder(builder:(context,box){
      final compact=box.maxHeight<620 || MediaQuery.textScalerOf(context).scale(16)>20;
      final height=compact ? (box.maxHeight-476).clamp(0.0,128.0)
        : math.min(box.maxWidth*.7,(box.maxHeight*.346).clamp(115.0,288.0));
      final title=FittedBox(fit:BoxFit.scaleDown,child:Text(appTitle,style:TextStyle(
        color:ivory,fontFamily:'Lora',fontSize:compact?31:41,fontWeight:FontWeight.w600,letterSpacing:1,
        shadows:const [Shadow(color:Color(0x94031511),offset:Offset(0,2),blurRadius:3)])));
      final content=SingleChildScrollView(controller:_scroll,child:ConstrainedBox(constraints:BoxConstraints(minHeight:box.maxHeight),
        child:Center(child:Container(constraints:const BoxConstraints(maxWidth:456),
          padding:EdgeInsets.fromLTRB(box.maxWidth<360?18:28,compact?9:46,
              box.maxWidth<360?18:28,compact?10:21),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(compact)
              Padding(padding:const EdgeInsets.symmetric(horizontal:34),child:title)
            else ...[
              title,
              const SizedBox(height:4),
              Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                const SizedBox(width:32,child:Divider(color:Color(0x88f6d593))),
                Padding(padding:const EdgeInsets.symmetric(horizontal:13),
                  child:Text(msgText('menuGame').toUpperCase(),style:const TextStyle(
                    color:_shine,letterSpacing:3,fontSize:11,fontWeight:FontWeight.w700))),
                const SizedBox(width:32,child:Divider(color:Color(0x88f6d593))),
              ]),
            ],
            if(height>=36)...[
              SizedBox(height:compact?6:4),
              SizedBox(height:height,child:const RepaintBoundary(child:_Fan())),
            ],
            SizedBox(height:compact?10:12),
            ...widget.actions,
          ])))));
      if(!compact || MediaQuery.disableAnimationsOf(context)) return content;
      return Scrollbar(controller:_scroll,thumbVisibility:true,child:content);
    })),
    if(widget.diagnosticsButton!=null)Positioned(top:0,right:0,child:SafeArea(child:widget.diagnosticsButton!)),
  ]);
}

class _Fan extends StatelessWidget {
  const _Fan();
  static const _cards = <PlayingCard>[
    (rank: Rank.jack, suit: Suit.club),
    (rank: Rank.king, suit: Suit.heart),
    (rank: Rank.ace, suit: Suit.spade),
    (rank: Rank.queen, suit: Suit.diamond),
    (rank: Rank.ten, suit: Suit.club),
  ];

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(child: LayoutBuilder(builder: (context, box) {
      final width = math.min(box.maxWidth / 3.15, box.maxHeight * .47);
      Widget spread(double ms) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Outside cards peel off first, leaving the ace on top.
          for (final (layer, slot) in const [-2, 2, -1, 1, 0].indexed)
            _card(width, layer, slot, ms),
        ],
      );
      if (reduced) return spread(2400);
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 2400),
        duration: const Duration(milliseconds: 2400),
        builder: (_, ms, _) => spread(ms),
      );
    }));
  }

  Widget _card(double width, int layer, int slot, double ms) {
    final local = ms - layer * 105;
    final open = Curves.easeInOutCubic.transform((local / 710).clamp(0.0, 1.0));
    final turn = Curves.easeInOut.transform(((local - 100) / 490).clamp(0.0, 1.0));
    final lift = 4 * turn * (1 - turn);
    // Let the fan settle, then stop ticking while the menu stays open.
    final rest = ((ms - 950) / 1450).clamp(0.0, 1.0);
    final sway = math.sin(rest * 2 * math.pi) * (1 - rest);
    final x = slot * (.025 + .38 * open);
    final y = (4 - layer) * .014 * (1 - open) +
        (slot.abs() * .15 - .1) * open - .105 * lift + (.042 + .01 * slot) * sway;
    return Transform.translate(
      offset: Offset(x * width, y * width),
      child: Transform.rotate(
        angle: slot * (.015 + .235 * open) + .038 * sway,
        // CardModel projects the front, back, rim and shadow as one solid.
        child: CardModel(_cards[slot + 2], width: width,
          flip: math.pi * (1 - turn), tilt: -.16 - lift * .13),
      ),
    );
  }
}

class _Press extends StatefulWidget {
  const _Press({required this.child, this.face});
  final Widget child;
  final Widget Function(bool pressed, Widget child)? face;
  @override State<_Press> createState()=>_PressState();
}
class _PressState extends State<_Press>{
  int? pointer;
  void release(PointerEvent event){
    if(pointer==event.pointer)setState(()=>pointer=null);
  }
  @override Widget build(BuildContext context)=>Listener(
    onPointerDown:(event){if(pointer==null)setState(()=>pointer=event.pointer);},
    onPointerCancel:release,onPointerUp:release,onPointerMove:(event){
      if(!(Offset.zero & context.size!).contains(event.localPosition))release(event);
    },child:AnimatedScale(duration:pointer!=null||MediaQuery.disableAnimationsOf(context)
      ?Duration.zero:const Duration(milliseconds:95),scale:pointer!=null ? 0.964 : 1,
      child:widget.face?.call(pointer!=null,widget.child)??widget.child));
}

const _shine=Color(0xffffe6af);

class GoldAction extends StatelessWidget{
  const GoldAction({super.key,required this.label,required this.onTap,this.subtitle,this.buttonKey});
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final Key? buttonKey;
  @override
  Widget build(BuildContext context) => _Press(
    face: (pressed, child) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 7),
      child: Transform.translate(
        offset: pressed ? const Offset(0, 3) : Offset.zero,
        child: DecoratedBox(
          decoration: claySurface(radius: 21, gold: true, pressed: pressed),
          child: Padding(padding: const EdgeInsets.all(1.6), child: child),
        ),
      ),
    ),
    child: FilledButton(
      key: buttonKey,
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent, foregroundColor: const Color(0xff39270f),
        shadowColor: Colors.transparent, elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        minimumSize: const Size(0, 66),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
      ),
      onPressed: onTap,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.play_arrow_rounded, size: 35, shadows: [
          Shadow(color: Color(0x70fff5db), offset: Offset(0, 1)),
        ]),
        const SizedBox(width: 4),
        Flexible(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label, textAlign: TextAlign.center, style: TextStyle(
            fontWeight: FontWeight.w900, fontSize: MediaQuery.sizeOf(context).width<360 ? 17 : 21,
            shadows: const [Shadow(color: Color(0x65fff5db), offset: Offset(0, 1))],
          )),
          if (subtitle != null) Text(subtitle!, textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        ])),
      ]),
    ),
  );
}

class ModeTile extends StatelessWidget{
  const ModeTile({super.key,required this.label,required this.subtitle,required this.icon,required this.onTap});
  final String label,subtitle;
  final LobbyMark icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _Press(
    face: (pressed, child) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Transform.translate(
        offset: pressed ? const Offset(0, 1.5) : Offset.zero,
        child: DecoratedBox(
          decoration: claySurface(radius: 18, pressed: pressed),
          child: child,
        ),
      ),
    ),
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        foregroundColor: ivory,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: LayoutBuilder(builder:(context,box){
        final wide=box.maxWidth>=222;
        final text=Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:wide?CrossAxisAlignment.start:CrossAxisAlignment.center,children:[
          Text(label,textAlign:wide?TextAlign.start:TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          Text(subtitle,textAlign:wide?TextAlign.start:TextAlign.center,
            style: const TextStyle(fontSize: 12, color: _shine, height: 1.25)),
        ]);
        if(wide){
          return Padding(padding:const EdgeInsets.symmetric(horizontal:12),
            child:Row(children:[_Mark(icon,_shine),const SizedBox(width:14),Expanded(child:text)]));
        }
        return Column(mainAxisSize:MainAxisSize.min,children:[
          if(MediaQuery.sizeOf(context).height>=700 && MediaQuery.textScalerOf(context).scale(16)<=20)...[
            _Mark(icon,_shine),const SizedBox(height:5),
          ],
          text,
        ]);
      }),
    ),
  );
}

class LobbyModes extends StatelessWidget {
  const LobbyModes({super.key, required this.nearby, required this.manual,
    this.online, this.resumeOnline = false});
  final VoidCallback nearby;
  final VoidCallback manual;
  final VoidCallback? online;
  final bool resumeOnline;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final left = ModeTile(icon: LobbyMark.nearby, label: msgText('game_config_022'),
      subtitle: msgText('modeNearby'), onTap: nearby);
    final right = ModeTile(key: const Key('manual'), icon: LobbyMark.ledger, label: msgText('application_037'),
      subtitle: msgText('modeManual'), onTap: manual);
    // Bluetooth peers require an AOT build. A widget test may simulate the
    // Android theme on a desktop, so check the operating system itself.
    final hideNearby = kDebugMode && !kIsWeb && Platform.isAndroid;
    final pair = hideNearby ? right : box.maxWidth < MediaQuery.textScalerOf(context).scale(15) * 15
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            left, const SizedBox(height: 10), right,
          ])
        : Row(children: [Expanded(child: left), const SizedBox(width: 12), Expanded(child: right)]);
    if (online == null) return pair;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Press(face: (pressed, child) => DecoratedBox(
        decoration: claySurface(radius: 18, pressed: pressed),
        child: child,
      ), child: OutlinedButton.icon(
        key: const Key('online'),
        onPressed: online,
        style: OutlinedButton.styleFrom(
          side: BorderSide.none, shadowColor: Colors.transparent, elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: ivory,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        icon: Icon(resumeOnline ? Icons.play_circle_outline : Icons.public, color: _shine),
        label: Text(resumeOnline ? msgText('menu_001') : msgText('menu_002'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      )),
      const SizedBox(height: 12),
      pair,
    ]);
  });
}

enum LobbyMark { history, play, guide, nearby, ledger }
class _Mark extends StatelessWidget{
  const _Mark(this.mark,this.color);
  final LobbyMark mark;
  final Color color;
  @override Widget build(BuildContext context)=>CustomPaint(size:const Size.square(29),painter:_MarkPainter(mark,color));
}
class _MarkPainter extends CustomPainter{
  const _MarkPainter(this.mark,this.color);
  final LobbyMark mark;
  final Color color;
  @override void paint(Canvas c, Size size){
    final pen=Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=1.85..strokeJoin=StrokeJoin.round..strokeCap=StrokeCap.round;
    void line(double x,double y,double u,double v)=>c.drawLine(Offset(x,y),Offset(u,v),pen);
    void card(double x,double y,double w,double h)=>c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,w,h),const Radius.circular(2.5)),pen);
    switch(mark){
      case LobbyMark.play:
        c.drawPath(Path()..moveTo(7,22)..lineTo(2,8)..lineTo(9,5),pen);
        card(10,3,15,22);
        c.drawPath(Path()..moveTo(17.5,8)..lineTo(21.3,14)..lineTo(17.5,20)..lineTo(13.7,14)..close(),pen..style=PaintingStyle.fill);
      case LobbyMark.history:
        c.drawArc(const Rect.fromLTWH(3,3,23,23),-2.67,5.93,false,pen);
        line(3,4,3,10);line(3,10,9,10);line(14,8,14,15);line(14,15,19,18);
      case LobbyMark.guide:
        for(final sign in [-1,1]){
          c.save();c.translate(14.5,0);c.scale(sign.toDouble(),1);
          c.drawPath(Path()..moveTo(0,24)..quadraticBezierTo(5,20,12,21)..lineTo(12,5)..quadraticBezierTo(5,4,0,8)..close(),pen);
          line(4,12,8,11);line(4,16,8,15);c.restore();
        }
      case LobbyMark.nearby:
        card(9,5,11,19);line(13,20,16,20);
        for(final radius in [9.0,13.0]){
          final r=Rect.fromCircle(center:const Offset(14.5,14.5),radius:radius);
          for(final a in [0.0,math.pi]){c.drawArc(r,a-.51,1.02,false,pen);}
        }
      case LobbyMark.ledger:
        card(5,4,19,21);
        for(final y in [9.0,14.0,19.0]){line(3,y,7,y);line(11,y,15,y);line(19,y,19.5,y);}
    }
  }
  @override bool shouldRepaint(_MarkPainter old)=>old.mark!=mark||old.color!=color;
}

class MenuTabs extends StatelessWidget {
  const MenuTabs({super.key, required this.selected, required this.onChanged});
  final int selected;
  final ValueChanged<int> onChanged;
  static List<String> get _labels => [msgText('menu_003'), msgText('menu_004'), msgText('guide_001')];

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(8, 0, 8, 5),
    child: Center(heightFactor: 1, child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Stack(children: [
        const Divider(height: 1, thickness: 1, color: Color(0x22b5d3c7)),
        Positioned.fill(child: IgnorePointer(child: AnimatedAlign(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero : const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          alignment: Alignment(selected - 1.0, -1),
          child: FractionallySizedBox(widthFactor: 1/3, heightFactor: 1, child: Stack(
            alignment: Alignment.topCenter,
            children: [
              const Positioned.fill(child: DecoratedBox(decoration:BoxDecoration(
                gradient:RadialGradient(center:Alignment.topCenter,radius:1.04,
                  colors:[Color(0x23ffda84),Color(0x00ffda84)])))),
              const DecoratedBox(
                key: Key('tab-indicator'),
                decoration: BoxDecoration(
                  color: Color(0xffffcd64), borderRadius: BorderRadius.all(Radius.circular(2)),
                  boxShadow: [BoxShadow(color: Color(0x383c2406), offset: Offset(0, 1), blurRadius: 2)],
                ),
                child: SizedBox(width: 34, height: 3),
              ),
            ],
          )),
        ))),
        Row(children: [
          for (final (i, title) in _labels.indexed)
            Expanded(child: Semantics(
              label: title, button: true, selected: selected == i,
              child: Tooltip(
                message: title, excludeFromSemantics: true,
                child: _Press(child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () { if (selected != i) onChanged(i); },
                    child: ExcludeSemantics(child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Transform.scale(scale: .8,
                          child: _Mark(LobbyMark.values[i], selected == i ? _shine : const Color(0xffb5d3c7))),
                        const SizedBox(height: 2),
                        Text(title, textAlign: TextAlign.center, style: TextStyle(
                          color: selected == i ? _shine : const Color(0xffb5d3c7),
                          fontSize: 12, height: 1.16, fontWeight: selected == i ? FontWeight.w800 : FontWeight.w600)),
                      ]),
                    )),
                  ),
                )),
              ),
            )),
        ]),
      ]),
    )),
  );
}
