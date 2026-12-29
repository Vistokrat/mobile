part of 'live_table.dart';

/// All ways of peeking use the same lift, reveal and release callbacks.
/// A screen reader sends a discrete long-press action with no pointer-up.
class _PeekSurface extends StatefulWidget {
  const _PeekSurface({super.key,required this.enabled,required this.face,
    required this.onLift,required this.onPull,required this.onEnd,required this.child});
  final bool enabled;
  final String? face;
  final VoidCallback onLift;
  final ValueChanged<double> onPull;
  final ValueChanged<bool> onEnd;
  final Widget child;
  @override State<_PeekSurface> createState()=>_PeekSurfaceState();
}

class _PeekSurfaceState extends State<_PeekSurface> {
  int? _pointer;
  Offset _origin=Offset.zero;
  Timer? _hold;
  bool _lifted=false;
  bool _cornerDrag=false;
  bool _accessible=false;

  @override void dispose(){
    _hold?.cancel();
    super.dispose();
  }
  void _lift(){
    if(_lifted || !widget.enabled)return;
    _lifted=true;
    widget.onLift();
  }
  void _reveal(){
    if(!widget.enabled || !_lifted)return;
    widget.onPull(1);
  }
  void _end(bool cancel){
    _hold?.cancel();
    _pointer=null;
    if(_lifted)widget.onEnd(cancel);
  }
  void _longPress(){
    if(_lifted || _pointer!=null || !widget.enabled)return;
    _accessible=true;
    _lift();
    _hold=Timer(kLongPressTimeout,_reveal);
  }
  @override Widget build(BuildContext context)=>Semantics(
    container:true, button:true, excludeSemantics:true, liveRegion:widget.face!=null,
    label:widget.face??msgText('nearby_corner_003'),
    hint:_accessible?msgText('nearby_corner_007'):msgText('peekHold'),
    onLongPress:widget.enabled && !_lifted ? _longPress : null,
    onTap:widget.enabled && _accessible ? ()=>_end(false) : null,
    child:Listener(behavior:HitTestBehavior.opaque,
      onPointerDown:(event){
        if(!widget.enabled || _accessible)return;
        if(_pointer!=null){_end(true);return;}
        _pointer=event.pointer;
        _origin=event.position;
        _cornerDrag=event.localPosition.dx>=94 && event.localPosition.dy>=174;
        _lift();
        _hold=Timer(kLongPressTimeout,_reveal);
      },
      onPointerMove:(event){
        if(!widget.enabled || event.pointer!=_pointer)return;
        final delta=_origin-event.position;
        if(delta.distance<=kTouchSlop)return;
        _hold?.cancel();
        if(_lifted && _cornerDrag)widget.onPull(((delta.dx+delta.dy)/175).clamp(.05,1.0));
      },
      onPointerUp:(event){if(event.pointer==_pointer)_end(false);},
      onPointerCancel:(event){if(event.pointer==_pointer)_end(true);},
      child:widget.child));
}

class _Corner extends StatefulWidget {
  const _Corner({super.key,required this.data,required this.name,required this.submit,required this.blocked});
  final _Json data;
  final String name;
  final void Function(_Json) submit;
  final bool blocked;
  @override State<_Corner> createState()=>_CornerState();
}

class _CornerState extends State<_Corner> with WidgetsBindingObserver {
  double pull=0;
  bool seen=false,done=false;
  final watch=Stopwatch();
  Timer? pulse;
  int get limit=>widget.data['watch_ms'];
  int get elapsed=>watch.elapsedMilliseconds;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }
  @override void dispose(){
    pulse?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed)finish(cancel:true);
  }
  void finish({bool cancel=false}){
    if(done)return;
    watch.stop();
    pulse?.cancel();
    setState((){done=true;pull=0;});
    widget.submit({'op':'peek_finish','held_ms':elapsed,'revealed':!cancel&&seen});
  }
  void begin(){
    if(widget.blocked||done||watch.isRunning)return;
    watch.start();
    setState(()=>pull=.08);
    pulse=Timer.periodic(const Duration(milliseconds:24),(_){
      if(elapsed>=limit){finish();}else if(elapsed>=limit-750){setState((){});}
    });
  }
  @override Widget build(BuildContext context){
    final turn=((elapsed-limit+750)/750).clamp(0.0,1.0);
    final warn=turn>0;
    final ink=warn?const Color(0xffffa26e):brass;
    return PopScope(canPop:false,onPopInvokedWithResult:(pop,_){if(!pop)finish(cancel:true);},
      child:Stack(fit:StackFit.expand,children:[
        const RepaintBoundary(child:CustomPaint(painter:Felt(ornament:false))),
        Center(child:FittedBox(fit:BoxFit.scaleDown,child:SizedBox(width:306,child:Column(mainAxisSize:MainAxisSize.min,children:[
          const SizedBox(height:14),
          Container(width:84,height:52,decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),
            color:const Color(0xff072324),border:Border.all(color:ink,width:2)),
            child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              for(int i=0;i<2;i++)Container(margin:const EdgeInsets.all(3),width:23,height:26,
                decoration:const BoxDecoration(color:ivory,shape:BoxShape.circle),
                alignment:Alignment(-.92*(1-turn),.25*turn),
                child:CircleAvatar(radius:7,backgroundColor:warn?Colors.deepOrange:const Color(0xff102733))),
            ])),
          const SizedBox(height:9),
          Text(warn?msgText('peek_corner_001'):msgText('peek_corner_002', [widget.name]),style:_heading.copyWith(color:warn?ink:ivory)),
          const SizedBox(height:16),
          _PeekSurface(key:const Key('corner-card'),enabled:!widget.blocked&&!done,
            face:pull>=.55 && !done?_label(widget.data['card']):null,
            onLift:begin,
            onPull:(value){
              if(done||widget.blocked||!watch.isRunning)return;
              if(elapsed>=limit){finish();return;}
              setState((){
                pull=value;
                seen=seen||pull>=.55;
              });
            },
            onEnd:(cancel)=>finish(cancel:cancel),
            child:CustomPaint(foregroundPainter:_Fold(pull,widget.data['card']),
              child:ClipPath(clipper:_Cut(pull),child:Stack(children:[
                CardModel(_card(0),width:200,flip:math.pi,tilt:0),
                if(!watch.isRunning && !done)const Positioned(bottom:10,right:10,child:CircleAvatar(backgroundColor:brass,
                  child:Icon(Icons.north_west_rounded,color:Color(0xff122f2d)))),
              ])))),
          const SizedBox(height:20),
          Text(msgText('peek_corner_003'),style:TextStyle(color:ivory,fontSize:17,fontWeight:FontWeight.w600),textAlign:TextAlign.center),
          const SizedBox(height:6),
          Text(msgText('peek_corner_004'),style:_light),
          TextButton(onPressed:widget.blocked?null:(){
            if(done){widget.submit({'op':'peek_finish','held_ms':elapsed,'revealed':false});}
            else{finish(cancel:true);}
          },child:Text(done?msgText('peek_corner_005'):msgText('nearby_corner_007'),style:_gold)),
        ])))),
      ]));
  }
}

class _Cut extends CustomClipper<Path>{
  const _Cut(this.progress);
  final double progress;
  @override Path getClip(Size size){
    final w=size.width,h=size.height,d=w*.74*progress;
    return Path()..lineTo(w,0)..lineTo(w,h-d)..lineTo(w-d,h)..lineTo(0,h)..close();
  }
  @override bool shouldReclip(_Cut old)=>old.progress!=progress;
}

class _Fold extends CustomPainter{
  const _Fold(this.progress,this.id);
  final double progress;
  final int id;
  @override void paint(Canvas canvas,Size size){
    if(progress==0)return;
    final d=size.width*.74*progress;
    canvas.translate(size.width-d,size.height-d);
    final flap=Path()..moveTo(0,d)..quadraticBezierTo(6,d*.48,0,9)..quadraticBezierTo(0,0,9,0)
      ..quadraticBezierTo(d*.48,6,d,0)..close();
    canvas.drawShadow(flap,Colors.black,9,false);
    canvas.drawPath(flap,Paint()..shader=const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[ivory,Color(0xfffffbef),Color(0xffad986e),ivory],stops:[0,.36,.47,.5]).createShader(Rect.fromLTWH(0,0,d,d)));
    if(progress<.55)return;
    final card=_card(id);
    final label=TextPainter(text:TextSpan(text:'${gameTerm(card.rank.mark)}${['♠','♣','♦','♥'][id~/8]}',
      style:TextStyle(color:card.suit.ink,fontWeight:FontWeight.w900,fontSize:d*.24)),textDirection:TextDirection.ltr)..layout();
    label.paint(canvas,Offset(d*.075,d*.08));
    label.dispose();
  }
  @override bool shouldRepaint(_Fold old)=>old.progress!=progress||old.id!=id;
}
