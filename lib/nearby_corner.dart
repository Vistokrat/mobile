part of 'live_table.dart';

/// The back can be drawn locally. The rank does not exist on this client
/// until the host grants this particular gesture.
class NetworkCorner extends StatefulWidget {
  const NetworkCorner({super.key,required this.name,required this.card,
      required this.onLift,required this.onReveal,required this.onClose});
  final String name;
  final int? card;
  final VoidCallback onLift,onReveal,onClose;
  @override State<NetworkCorner> createState()=>_NetworkCornerState();
}

class _NetworkCornerState extends State<NetworkCorner>{
  bool _lifted=false,_requested=false,_closed=false;
  double _progress=0;
  void _close(){
    if(_closed)return;
    setState((){_closed=true;_progress=0;});
    widget.onClose();
  }
  @override Widget build(BuildContext context){
    final visible=!_closed && _requested && widget.card!=null && _progress>=.55;
    return Material(color:const Color(0xf5092e28),child:Center(
      child:FittedBox(fit:BoxFit.scaleDown,child:SizedBox(width:306,child:Column(
        mainAxisSize:MainAxisSize.min,children:[
        Text(widget.name,style:_heading,textAlign:TextAlign.center),
        const SizedBox(height:8),
        Text(!_lifted?msgText('nearby_corner_001'):msgText('nearby_corner_002'),
          style:_gold,textAlign:TextAlign.center),
        const SizedBox(height:22),
        _PeekSurface(key:const Key('nearby-corner'),enabled:!_closed,
          face:visible?_label(widget.card!):null,
          onLift:(){
            if(_lifted || _closed)return;
            setState((){_progress=.08;_lifted=true;});
            widget.onLift();
          },
          onPull:(value){
            if(_closed||!_lifted)return;
            setState(()=>_progress=value);
            if(!_requested && _progress>=.55){
              _requested=true;
              widget.onReveal();
            }
          },
          onEnd:(_)=>_close(),
          child:CustomPaint(
              foregroundPainter:_Fold(visible?_progress:math.min(_progress,.49),widget.card??0),
              child:ClipPath(clipper:_Cut(visible?_progress:math.min(_progress,.49)),child:Stack(children:[
                CardModel(_card(0),width:200,flip:math.pi,tilt:0),
                if(!_lifted)const Positioned(bottom:10,right:10,child:CircleAvatar(backgroundColor:brass,
                  child:Icon(Icons.north_west_rounded,color:green))),
              ])))),
        const SizedBox(height:20),
        Text(visible?msgText('nearby_corner_004'):msgText('nearby_corner_005'),style:_heading,
          textAlign:TextAlign.center),
        const SizedBox(height:8),
        Text(msgText('nearby_corner_006'),style:_light,
          textAlign:TextAlign.center),
        TextButton(onPressed:_close,child:Text(msgText('nearby_corner_007'),style:_gold)),
      ])))));
  }
}

class _Stir extends StatefulWidget{
  const _Stir({required this.enabled,required this.child,this.fullHand=false});
  final bool enabled;
  final bool fullHand;
  final Widget child;
  @override State<_Stir> createState()=>_StirState();
}

class _StirState extends State<_Stir> with SingleTickerProviderStateMixin {
  late final AnimationController _movement=AnimationController(vsync:this,duration:const Duration(milliseconds:520));
  @override void dispose(){_movement.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final reduced=MediaQuery.disableAnimationsOf(context);
    if(!widget.enabled || reduced){
      _movement.stop();
    }else if(!_movement.isAnimating){
      _movement.repeat();
    }
    if(!widget.enabled)return widget.child;
    return Semantics(label:msgText('nearby_corner_008'),liveRegion:true,
      child:AnimatedBuilder(animation:_movement,child:widget.child,builder:(context,child){
        final wave=reduced?0.0:math.sin(_movement.value*2*math.pi);
        return Transform.translate(offset:Offset(2*wave,-4*wave.abs()),
          child:Transform.rotate(angle:wave*(widget.fullHand ? .012 : .04),
            child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:BorderRadius.circular(9),
              border:Border.all(width:reduced?3:1.6,color:const Color(0xffff9877))),
              child:child)));
      }));
  }
}
