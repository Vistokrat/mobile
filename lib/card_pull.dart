part of 'live_table.dart';

typedef _BeginPull = _Pull? Function(_Json action, Rect source, Offset down);
typedef _ReleasePull = void Function(_Pull pull, bool cancel);

/// Coordinates stay in screen space until paint, even inside a scrollable hand.
class _Pull extends ValueNotifier<Offset> {
  _Pull({required this.action, required this.down, required this.origin,
    required this.source, required this.target, required this.kitty,
    required this.phase, required this.revision}) : super(down);

  final _Json action;
  final Offset down, origin;
  final Rect source, target;
  final List<int>? kitty;
  final String phase;
  final int? revision;
  bool returning = false;
  bool active = true;
  Offset get center => source.center + (value - down) - const Offset(0, 12);
  bool get inside => target.contains(value) &&
      (kitty == null ? down.dy - value.dy : value.dy - down.dy) >= 36;

  @override
  void dispose() {
    active = false;
    super.dispose();
  }
}

class _CardGrip extends StatefulWidget {
  const _CardGrip({super.key, required this.child, required this.action,
    required this.begin, required this.release, required this.lifted, this.onTap});
  final Widget child;
  final _Json? action;
  final _BeginPull? begin;
  final _ReleasePull? release;
  final bool lifted;
  final VoidCallback? onTap;

  @override
  State<_CardGrip> createState() => _CardGripState();
}

class _CardGripState extends State<_CardGrip> {
  _Pull? pull;
  _Json? candidate;
  bool pressed = false;

  void press(bool value) {
    if (mounted && pressed != value) setState(() => pressed = value);
  }

  void finish(bool cancel) {
    final current = pull;
    candidate = null;
    pull = null;
    press(false);
    if (current != null && current.active) widget.release?.call(current, cancel);
  }

  @override
  void didUpdateWidget(_CardGrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.action, oldWidget.action)) {
      candidate = null;
      pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final canDrag = widget.action != null && widget.begin != null;
    final motion = !MediaQuery.disableAnimationsOf(context);
    final duration = motion ? const Duration(milliseconds: 95) : Duration.zero;
    // Resolve a diagonal pull before the surrounding vertical scroll view.
    return MediaQuery(data:MediaQuery.of(context).copyWith(
      gestureSettings:const DeviceGestureSettings(touchSlop:8)),
      child:Listener(onPointerCancel: (_) => finish(true), child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      dragStartBehavior: DragStartBehavior.down,
      onPanDown: !canDrag ? null : (_) {
        candidate = widget.action;
        press(true);
      },
      onPanStart: !canDrag ? null : (details) {
        if (candidate == null || !identical(candidate, widget.action)) return;
        final box = context.findRenderObject() as RenderBox;
        pull = widget.begin!(candidate!, box.localToGlobal(Offset.zero) & box.size,
            details.globalPosition);
      },
      onPanUpdate: !canDrag ? null : (details) {
        if (pull?.active == true) pull!.value = details.globalPosition;
      },
      onPanEnd: !canDrag ? null : (_) => finish(false),
      onPanCancel: !canDrag ? null : () => finish(true),
      child: Opacity(opacity: widget.lifted ? .14 : 1,
        child: AnimatedSlide(
          duration: duration, curve: Curves.easeOutCubic,
          offset: pressed && motion ? const Offset(0,-.055) : Offset.zero,
          child: AnimatedScale(scale: pressed && motion ? 1.075 : 1,
            duration: duration, curve: Curves.easeOutCubic, child: widget.child))),
    )));
  }
}

/// Only this layer repaints on pointer movement. The stationary hand keeps
/// its layout and hit targets until the engine accepts a move.
class _PullLayer extends StatelessWidget {
  const _PullLayer({required this.pull, required this.onReturned, required this.pairDiscard});
  final _Pull pull;
  final bool pairDiscard;
  final VoidCallback onReturned;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final pair = pull.kitty;
    final width = pair == null ? pull.source.width * .95 : pull.source.width * .42;
    final face = Row(mainAxisSize: MainAxisSize.min, children: [
      if (pair == null) CardModel(_card(pull.action['card']), width:width, tilt:0)
      else for (int i=0; i<2; i++)
        Transform.rotate(angle:i==0?-.065:.065, child:pair.length==2
          ? CardModel(_card(pair[i]), width:width, tilt:0)
          : CardModel(_card(0), width:width, flip:math.pi)),
    ]);
    final rect = pull.target.shift(-pull.origin);
    final prompt = switch(pull.phase){
      'kitty' => msgText('card_pull_001'),
      'discard' => pairDiscard ? msgText('card_pull_002') : msgText('card_pull_003'),
      _ => msgText('card_pull_004'),
    };
    Widget target(bool hot) => AnimatedContainer(
      key:const Key('pull-target'),
      duration:reduced?Duration.zero:const Duration(milliseconds:100),
      decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(20),
        border:Border.all(width:hot?2:1, color:hot?brass:const Color(0xbbf0d7a2)),
        color:hot?const Color(0x44f1ca77):const Color(0x33002118)),
      alignment:Alignment.topCenter,
      child:Container(margin:const EdgeInsets.only(top:4),
        decoration:BoxDecoration(color:hot?brass:green,borderRadius:BorderRadius.circular(15)),
        padding:const EdgeInsets.symmetric(horizontal:10,vertical:3),
        child:Text(hot ? msgText('card_pull_005') : prompt,style:_gold.copyWith(color:hot?green:ivory))));
    late final outside = target(false);
    late final inside = target(true);
    return IgnorePointer(child: ExcludeSemantics(child: RepaintBoundary(
      child:Stack(children:[
        if(!pull.returning) Positioned.fromRect(rect:rect,child:RepaintBoundary(
          child:ListenableBuilder(listenable:pull,
            builder:(context,_)=>pull.inside ? inside : outside))),
        Positioned(left:0,top:0,child:TweenAnimationBuilder<double>(
          key:ValueKey(pull.returning),
          tween:Tween(begin:pull.returning?1:0,end:pull.returning?0:1),
          duration:reduced?Duration.zero:Duration(milliseconds:pull.returning?165:78),
          curve:Curves.easeOutCubic,
          onEnd:pull.returning?onReturned:null,
          child:DecoratedBox(key:const Key('pull-floating'),
            decoration:BoxDecoration(borderRadius:BorderRadius.circular(7),
              boxShadow:const [BoxShadow(color:Color(0x6600110c),
                offset:Offset(0,9),blurRadius:12)]),
            child:face),
          builder:(context,lift,card)=>ValueListenableBuilder<Offset>(
            valueListenable:pull,child:card,
            builder:(context,point,child){
              final position=Offset.lerp(pull.source.center,pull.center,
                  pull.returning?lift:1)!-pull.origin;
              final tilt=reduced?0.0:((point.dx-pull.down.dx)/700).clamp(-.14,.14)*lift;
              final scale=reduced?1.0:1+.16*lift;
              return FractionalTranslation(translation:const Offset(-.5,-.5),
                child:Transform(alignment:Alignment.center,
                  transform:Matrix4.translationValues(position.dx,position.dy,0)
                    ..rotateZ(tilt)..scaleByDouble(scale,scale,1,1),
                  child:child));
            }))),
      ]),
    )));
  }
}
