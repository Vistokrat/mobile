part of 'live_table.dart';

const _flipMs=205, _staggerMs=15;
const revealDuration=Duration(milliseconds:_flipMs+9*_staggerMs);
const dealDuration = Duration(milliseconds: 1320);
const trickDuration = Duration(milliseconds: 850);

// Keep the sound attached to the animation frame, even when the tempo changes.
// The key only changes when another batch leaves the deck.
class _SoundMark extends StatefulWidget {
  const _SoundMark(this.cue,this.sound,{super.key});
  final Cue cue;
  final SoundOptions sound;
  @override
  State<_SoundMark> createState()=>_SoundMarkState();
}

class _SoundMarkState extends State<_SoundMark> {
  @override
  void initState(){
    super.initState();
    TableAudio.play(widget.cue,widget.sound);
  }
  @override
  Widget build(BuildContext context)=>const SizedBox.shrink();
}

// A new all-pass indicator can already be on the table during collection.
bool collectingTrick(Map<String,dynamic> state) {
  final turn = _Turn(state);
  if (turn.phase != 'play' || turn.game['last_winner'] == null ||
      turn.rows('last').isEmpty) {
    return false;
  }
  final table = turn.rows('table');
  return table.isEmpty ||
      table.length == 1 && !turn.seats.contains(table.first['seat']);
}

class FinalTrick extends StatelessWidget {
  const FinalTrick({super.key, required this.state, required this.result,
    this.preferences = const TablePreferences()});
  final Map<String,dynamic> state, result;
  final TablePreferences preferences;

  @override
  Widget build(BuildContext context) {
    final turn = _Turn({...state, 'game': <String,dynamic>{
      ...state['game'] as _Json, 'last':result['cards'],
      'table':const [], 'last_winner':result['winner'],
    }}, preferences);
    return Stack(fit:StackFit.expand,children:[
      _SoundMark(Cue.play,preferences.sound),
      const CustomPaint(painter:Felt()),
      Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
        child:_TrickPanel(turn:turn,compact:false))),
    ]);
  }
}

double _window(double t, double begin, double end) =>
    ((t - begin) / (end - begin)).clamp(0.0, 1.0);

class _DealIntro extends StatelessWidget {
  const _DealIntro({super.key, required this.turn, required this.done});
  final _Turn turn;
  final VoidCallback done;

  @override
  Widget build(BuildContext context) {
    final seats = turn.seats;
    final bottom = seats.contains(turn.bottom) ? turn.bottom : seats.last;
    final others = seats.where((s) => s != bottom).toList();
    return Stack(fit: StackFit.expand, children: [
      const RepaintBoundary(child: CustomPaint(painter: Felt())),
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 840),
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          final size = math.min(56.0, math.min(w * .132, h * .12));
          final center = Offset(w / 2, h * .48);
          final anchors = {
            bottom: Offset(w / 2, h * .79),
            for (final (i,seat) in others.indexed)
              seat: Offset(w * (i + .5) / others.length, h * .21),
          };
          final source = Offset.lerp(anchors[turn.dealer] ?? Offset(w*.5,h*.1), center, .42)!;
          final back = CardModel(_card(0), width: size, flip: math.pi, isolate:false);
          final origin = Offset(size/2, size*.73);
          Widget place(int slot, Offset point, double angle, double scale) {
            final offset = point - origin;
            return Positioned(key: ValueKey(slot), left: 0, top: 0,
              child: Transform(alignment: Alignment.center,
                transform: Matrix4.translationValues(offset.dx, offset.dy, 0)
                  ..rotateZ(angle)..scaleByDouble(scale, scale, 1, 1),
                child: back));
          }

          // Keep the original paint order, including the kitty above the fans.
          // Only the cards in flight need new transforms on the next frame.
          final flights = <({int slot, Offset target, double angle, Widget landed})>[];
          void addFlight(int slot, Offset target, double angle) {
            flights.add((slot: slot, target: target, angle: angle,
              landed: place(slot, target, angle, .92)));
          }
          for (final (hand,seat) in seats.indexed) {
            for (int i=0; i<10; i++) {
              final x = i - 4.5;
              final spread = seat == bottom ? .39 : .16;
              addFlight(dealSlot(i ~/ 2, hand, i % 2),
                anchors[seat]! + Offset(size*x*spread, x*x*size*.006), x*.055);
            }
          }
          addFlight(12, center - Offset(size*.44,0), -.12);
          addFlight(13, center + Offset(size*.44,0), .12);
          final labels = [
            for (final seat in seats)
              Positioned(left: anchors[seat]!.dx-w*.225,
                top: seat == bottom ? h*.79+size*.94 : h*.21-size*.91-24, width:w*.45,
                child:Text(turn.name(seat), textAlign:TextAlign.center,
                  maxLines:1, overflow:TextOverflow.ellipsis, style:_gold)),
          ];
          final deck = Positioned(left:source.dx-size/2,top:source.dy-size*.73,
            child:Transform.rotate(angle:-.23,child:back));
          Widget caption(String text) => Positioned(top:center.dy+size*.9, left:0, right:0,
            child:Text(text, textAlign:TextAlign.center, style:_gold));
          final dealer = caption(msgText('live_table_061', [turn.name(turn.dealer)]));
          final kitty = caption(msgText('first_lesson_031'));
          return RepaintBoundary(child:TweenAnimationBuilder<double>(
            key: const Key('deal-flight'),
            tween: Tween(begin: 0, end: 1), duration: turn.preferences.duration(dealDuration),
            onEnd: done,
            builder: (context, t, _) {
              // Reserve slots 12 and 13 for the kitty, after two rounds of pairs.
              final clock = t * 39 - 1;
              final cards = <Widget>[];
              for (final flight in flights) {
                final slot = flight.slot;
                if (clock < slot) continue;
                if (clock >= slot + 6) {
                  cards.add(flight.landed);
                  continue;
                }
                final u = Curves.easeOutCubic.transform(_window(clock, slot.toDouble(), slot + 6.0));
                final arc = math.sin(math.pi*u);
                final p = Offset.lerp(source, flight.target, u)! - Offset(0, arc*h*.04);
                cards.add(place(slot, p, -.23*(1-u)+flight.angle*u, .92+.16*arc));
              }
              return Stack(clipBehavior: Clip.hardEdge, children: [
                if(clock>=0 && clock<32)
                  _SoundMark(Cue.deal,turn.preferences.sound,key:ValueKey(('deal-sound',clock~/4))),
                ...labels,
                if (clock < 31) deck,
                ...cards,
                clock < 16 ? dealer : kitty,
              ]);
            },
          ));
        }),
      )),
    ]);
  }
}

class _RevealCard extends StatelessWidget {
  const _RevealCard({required this.id, required this.index, required this.width,
    required this.preferences});
  final TablePreferences preferences;
  final int id, index;
  final double width;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return CardModel(_card(id), width:width);
    final delay = index * _staggerMs;
    return TweenAnimationBuilder<double>(
      key: ValueKey(id), tween: Tween(begin:0, end:1),
      duration:preferences.duration(Duration(milliseconds:_flipMs+delay)),
      builder:(context,t,_) {
        final u=Curves.easeInOut.transform(_window(t,delay/(_flipMs+delay),1));
        return CardModel(_card(id), width:width, flip: math.pi*(1-u));
      });
  }
}

class _TrickPanel extends StatelessWidget {
  const _TrickPanel({required this.turn, required this.compact,
    this.collecting = true, this.onCollected,this.landing});
  final ({int card, Offset from})? landing;
  final bool collecting;
  final VoidCallback? onCollected;
  final _Turn turn;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final last = turn.rows('last');
    final table = turn.rows('table');
    final winner = turn.game['last_winner'] as int?;
    final collect = winner != null && collectingTrick(turn.state);
    final current = collect ? last : table;
    final reduced = MediaQuery.disableAnimationsOf(context) || (collect && !collecting);
    final others = turn.seats.where((s) => s != turn.bottom).toList();
    return LayoutBuilder(builder:(context,box) {
      final w=box.maxWidth;
      final size=math.min(compact?48.0:78.0,(w-28)/math.max(3,current.length));
      final captionHeight=math.max(compact?26.0:22.0,MediaQuery.textScalerOf(context).scale(13)*1.5);
      final height=size*1.46+captionHeight+(compact?8:34);
      final step=compact ? math.min(size*1.38,(w-12)/math.max(3,current.length)) : size;
      Offset place(int seat) {
        if (seat==turn.bottom) return Offset(w*.5,height*1.55);
        final i=others.indexOf(seat);
        return Offset(i<0?w*.5:w*(i+.5)/others.length, -height*.44);
      }
      if (current.isEmpty) {
        return SizedBox(height:compact?52:height,
          child:const Center(child:CustomPaint(painter:Crest(),size:Size.square(36))));
      }
      final faces = <int, Widget>{
        for (final play in [...current, if (collect) ...table])
          play['card'] as int: CardModel(_card(play['card']), width:size*.94, tilt:-.18),
      };
      final names = {
        for (final play in table)
          play['seat']: Text(turn.name(play['seat']),style:_light,textAlign:TextAlign.center,
            overflow:TextOverflow.ellipsis,maxLines:1),
      };
      Widget? held;
      return SizedBox(height:height, child:TweenAnimationBuilder<double>(
        key:ValueKey(('trick',turn.deal,current.last['card'],collect)),
        duration:reduced ? Duration.zero :
            turn.preferences.duration(collect ? trickDuration : const Duration(milliseconds:225)),
        tween:Tween(begin:reduced?1:0,end:1),
        onEnd:collect && collecting ? onCollected : null,
        builder:(context,t,_) {
          if (reduced) t = 1;
          final holding = collect && t >= .28 && t <= .64;
          if (holding && held != null) return held!;
          final enter=Curves.easeOutCubic.transform(_window(t,0,collect ? .28 : 1));
          final take=collect ? Curves.easeInCubic.transform(_window(t,.64,1)) : 0.0;
          final cards=take==1?table:current;
          final children=<Widget>[];
          for(final (i,play) in cards.indexed) {
            final seat=play['seat'] as int;
            // Slide earlier cards sideways to make room for the incoming card.
            final moving = i < cards.length - 1 && take < 1;
            final angle=i-(cards.length-1)/2 + (moving ? (1-enter)*.5 : 0);
            // While the trick is held, the caption sits above the cards.
            // During play each seat has its own caption below its card.
            final centerY=collect && take<1
                ? (height+captionHeight)/2
                : (height-captionHeight)/2 + angle.abs()*2;
            final target=Offset(w*.5+angle*step,centerY);
            final u=i==cards.length-1 ? enter : 1.0;
            final pulled=landing!=null && landing!.card==play['card'] && !moving;
            final start=pulled ? Offset(w/2,height/2)+landing!.from : place(seat);
            final from=Offset.lerp(start,target,u)! - Offset(0,(pulled?4:22)*math.sin(math.pi*u));
            final pos=collect && take<1 ? Offset.lerp(from,place(winner),take)! : from;
            final card=play['card'] as int;
            final scale = take==1 ? 1.0 : 1-.49*take-.18*(1-u);
            children.add(Positioned(left:0,top:0,
              child:Transform.translate(offset:Offset(pos.dx-size*.47,pos.dy-size*.69),
                child:Semantics(label:_label(card),child:Transform(
                  alignment:Alignment.center,
                  transform:Matrix4.rotationZ(angle*.12*(1-take) + (1-u)*.3)
                    ..scaleByDouble(scale,scale,1,1),
                  child:faces[card]!)))));
            if(!collect || take==1) {
              children.add(Positioned(top:height-captionHeight,left:0,width:step,
                child:Transform.translate(offset:Offset(target.dx-step/2,0),child:names[seat]!)));
            }
          }
          if(collect && (holding || cards.isEmpty)) {
            children.add(Positioned(left:0,right:0,top:cards.isEmpty?height*.43:0,
              child:Text(msgText('table_motion_001', [turn.name(winner)]),
                textAlign:TextAlign.center,style:_gold,maxLines:1,overflow:TextOverflow.ellipsis)));
          }
          if(collect && collecting && take>0 && !reduced) {
            children.add(_SoundMark(Cue.collect,turn.preferences.sound,key:const ValueKey('gather')));
          }
          final frame = Stack(clipBehavior:Clip.none,children:children);
          if (holding) held = frame;
          return frame;
        },
      ));
    });
  }
}
