import 'l10n/strings.dart';
import 'app_updates.dart';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'deck.dart';
import 'table_art.dart';
import 'application.dart';
import 'brand.dart';
import 'clay.dart';
import 'engine.dart';
import 'perf_probe.dart';
import 'online_contract.dart' show OnlineTransport;

void main() {
  if (measurePerformance) installProbe();
  runApp(const PreferansApp());
}

class PreferansApp extends StatelessWidget {
  const PreferansApp({super.key,this.training=false,this.engine,this.onlineTransport,this.updates});
  final AppUpdates? updates;
  final OnlineTransport Function()? onlineTransport;
  final bool training;
  final Engine? engine;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable:appLanguage,
    builder:(_,language,_)=>MaterialApp(
    locale:Locale(language),
    localizationsDelegates:GlobalMaterialLocalizations.delegates,
    supportedLocales:languageNames.keys.map((code)=>Locale(code)),
    debugShowCheckedModeBanner:false,
    title:appTitle,
    theme:clayTheme(),
    builder:(_,child)=>AnnotatedRegion<SystemUiOverlayStyle>(
      value:tableSystemBars,child:child ?? const SizedBox.shrink()),
    home:training?const TableScreen():Lobby(exercise:const TableScreen(),engine:engine,
        onlineTransport:onlineTransport,updates:updates),
  ));
}

const first=(rank:Rank.king,suit:Suit.spade);
const second=(rank:Rank.ten,suit:Suit.spade);
const hand=<PlayingCard>[
  (rank:Rank.seven,suit:Suit.club),(rank:Rank.jack,suit:Suit.club),
  (rank:Rank.ace,suit:Suit.club),(rank:Rank.nine,suit:Suit.diamond),
  (rank:Rank.queen,suit:Suit.diamond),(rank:Rank.eight,suit:Suit.spade),
  (rank:Rank.ace,suit:Suit.spade),(rank:Rank.seven,suit:Suit.heart),
  (rank:Rank.queen,suit:Suit.heart),(rank:Rank.king,suit:Suit.heart),
];
const serif=TextStyle(fontFamily:'Lora',color:ivory,fontSize:23,fontVariations:[FontVariation('wght',580)]);
const caption=TextStyle(fontSize:12,color:brass,fontWeight:FontWeight.w700,letterSpacing:1.3);

class TableScreen extends StatefulWidget {
  const TableScreen({super.key});
  @override
  State<TableScreen> createState()=>_TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  PlayingCard? choice, played;
  bool wrong=false;
  void choose(PlayingCard card) {
    if(played!=null) return;
    setState((){
      wrong=card.suit!=first.suit;
      choice= wrong || choice==card ? null : card;
    });
  }
  void play(){
    setState((){
      played=choice;
      choice=null;
      wrong=false;
    });
  }
  void score(){
    final won=played?.rank==Rank.ace;
    showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(context)=>
      SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(24,0,24,28),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(msgText('main_001'),style:serif),
          const SizedBox(height:8),
          Text(msgText('main_002'),style:caption),
          const SizedBox(height:18),
          for(final player in [
            (name:msgText('first_lesson_126'),count:played!=null&&!won?1:0),
            (name:msgText('first_lesson_127'),count:0),
            (name:msgText('first_lesson_128'),count:won?1:0),
          ]) ...[
            const Divider(color:Color(0x33e6c286)),
            Row(children:[
              Text(player.name,style:const TextStyle(fontSize:17)),
              if(player.name==msgText('first_lesson_128')) const Padding(padding:EdgeInsets.only(left:8),child:SemanticsDealer()),
              const Spacer(),
              Text('${player.count}',style:serif.copyWith(color:brass)),
            ]),
          ],
          const SizedBox(height:20),
          Text(msgText('main_003'),style:TextStyle(height:1.55)),
        ]))));
  }
  void help(){
    showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(context)=>
      SafeArea(child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(24,0,24,28),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(msgText('main_004'),style:serif),SizedBox(height:14),
          Text(msgText('main_005'),style:caption),SizedBox(height:16),
          Text(msgText('main_006'),style:TextStyle(height:1.6,fontSize:16)),
      ]))));
  }

  @override
  Widget build(BuildContext context){
    final done=played!=null;
    final won=played?.rank==Rank.ace;
    final title=done ? (won?msgText('guide_083'):msgText('main_007')) : msgText('first_lesson_074');
    final hint=done ? (won?msgText('main_008'):msgText('main_009'))
      : wrong?msgText('main_010')
      : choice==null?msgText('main_011'):msgText('main_012', [choice!.rank==Rank.ace?msgText('first_lesson_146'):msgText('live_table_002')]);
    return Scaffold(body:SafeArea(child:LayoutBuilder(builder:(context,box){
      final w=math.min(box.maxWidth,500.0);
      final h=math.max(box.maxHeight,620.0);
      final card=math.min(w*.276,h*.135);
      return SingleChildScrollView(child:SizedBox(width:box.maxWidth,height:h,
        child:Stack(alignment:Alignment.topCenter,children:[
          Positioned.fill(child:RepaintBoundary(child:CustomPaint(painter:const Felt()))),
          SizedBox(width:w,child:Stack(alignment:Alignment.topCenter,children:[
            Positioned(top:8,left:18,right:10,child:Row(children:[
              if(Navigator.canPop(context))const BackButton()
              else const CustomPaint(painter:Crest(),size:Size.square(25)),
              const SizedBox(width:5),
              Expanded(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
                child:Text(msgText('main_004'),style:serif.copyWith(fontSize:22)))),
              IconButton(tooltip:msgText('first_lesson_067'),onPressed:score,icon:const Icon(Icons.leaderboard_outlined,color:ivory)),
              IconButton(tooltip:msgText('main_013'),onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(
                builder:(_)=>const DeckScreen())),icon:const Icon(Icons.style_outlined,color:ivory)),
              IconButton(tooltip:msgText('guide_001'),onPressed:help,icon:const Icon(Icons.help_outline_rounded,color:ivory)),
            ])),
            Positioned(top:62,left:20,right:20,child:Container(height:1,color:brass.withValues(alpha:.21))),
            Positioned(top:h*.127,left:w*.066,child:Opponent(name:msgText('first_lesson_126'),tricks:done&&!won?1:0)),
            Positioned(top:h*.127,right:w*.066,child:Opponent(name:msgText('first_lesson_127'))),
            Positioned(top:h*.123,child:Column(children:[
              Text(msgText('main_014'),style:caption.copyWith(fontSize:11,letterSpacing:2)),
              const SizedBox(height:6),
              Container(padding:const EdgeInsets.symmetric(horizontal:13,vertical:3),
                decoration:BoxDecoration(color:const Color(0xff072923),borderRadius:BorderRadius.circular(20),
                  border:Border.all(color:brass.withValues(alpha:.44))),
                child:Row(children:[Text('6',style:serif.copyWith(fontSize:17)),const SizedBox(width:4),
                 const CustomPaint(size:Size.square(15),painter:Trump())])),
            ])),
            _onTable(first,-.21,-.43,h*.425,card),
            _onTable(second,.19,.43,h*.436,card),
            if(played case final p?) _onTable(p,.04,0,h*.50,card),
            Positioned(top:h*.625,child:Column(children:[
              Row(children:[
                const SemanticsDealer(),
                Text(title,style:serif.copyWith(fontSize:h<700?22:26)),
              ]),
              const SizedBox(height:3),
              Text(hint,style:TextStyle(color:wrong?const Color(0xffffb29d):const Color(0xffc2dbcf),fontSize:14)),
            ])),
            Positioned(top:h*.748-26,width:w,height:h*.175+26,child:Hand(
              choice:choice,played:played,onChoose:choose)),
            Positioned(bottom:h<740?7:14,width:w*.75,height:48,
              child:FilledButton(key:const Key('play'),onPressed:done||choice!=null?play:null,
                style:FilledButton.styleFrom(backgroundColor:brass,foregroundColor:green,
                  shape:const StadiumBorder(),elevation:0,textStyle:Theme.of(context).textTheme.labelLarge,
                  disabledBackgroundColor:const Color(0xff164438),disabledForegroundColor:const Color(0xffafc6bb),
                  side:BorderSide(color:brass.withValues(alpha:choice==null&&!done ? 0.28 : 0.9))),
                child:Text(done?msgText('main_015'):msgText('live_table_050'),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)))),
          ])),
        ])));
    })));
  }

  Widget _onTable(PlayingCard c,double angle,double dx,double y,double size)=>
    Positioned(top:y-size*.73,child:Transform.translate(offset:Offset(dx*size,0),
      child:Transform.rotate(angle:angle,child:CardModel(c,width:size,tilt:-.26))));
}

class Trump extends CustomPainter {
  const Trump();
  @override
  void paint(Canvas c,Size s)=>pip(c,Suit.heart,s.center(Offset.zero),s.width,const Color(0xffff7068));
  @override
  bool shouldRepaint(Trump oldDelegate)=>false;
}

class Opponent extends StatelessWidget {
  const Opponent({super.key,required this.name,this.tricks=0});
  final String name;
  final int tricks;
  @override
  Widget build(BuildContext context)=>Column(children:[
    Row(children:[
      Text(name,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:16,color:ivory)),
      const SizedBox(width:7),Text('$tricks',style:caption),
    ]),
    const SizedBox(height:9),
    SizedBox(width:88,height:56,child:Stack(alignment:Alignment.center,clipBehavior:Clip.none,children:[
      for(int i=-4;i<=4;i++) Transform.translate(offset:Offset(i*5.0,i.abs()*1.1),
        child:Transform.rotate(angle:i*.076,child:CardModel(first,width:31,flip:math.pi,tilt:.35))),
    ])),
  ]);
}

class SemanticsDealer extends StatelessWidget {
  const SemanticsDealer({super.key});
  @override
  Widget build(BuildContext context)=>Semantics(label:msgText('live_table_099'),child:Padding(
    padding:const EdgeInsets.only(right:6),
    child:CustomPaint(painter:const Dealer(),child:SizedBox.square(dimension:24,child:Center(
      child:Text(msgText('live_table_100'),style:serif.copyWith(fontSize:12,color:green,fontWeight:FontWeight.bold)))))));
}

class Hand extends StatelessWidget {
  const Hand({super.key,required this.choice,required this.played,required this.onChoose});
  final PlayingCard? choice,played;
  final ValueChanged<PlayingCard> onChoose;
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,b){
    final cards=hand.where((c)=>c!=played).toList();
    final height=b.maxHeight-26;
    final compact=height<130;
    final width=math.min(b.maxWidth*.195,height*(compact ? .47 : .54));
    final gap=(b.maxWidth-width-32)/(cards.length-1);
    return Stack(clipBehavior:Clip.none,children:[
      for(final (i,card) in cards.indexed)
        AnimatedPositioned(
          key:ValueKey(card),duration:const Duration(milliseconds:170),curve:Curves.easeOutCubic,
          left:16+i*gap,top:26+math.pow(i-(cards.length-1)/2,2)*(compact ? .43 : .86)-(choice==card?(compact?12:21):0),
          child:Transform.rotate(angle:(i-(cards.length-1)/2)*.064,
            child:GestureDetector(
              excludeFromSemantics:true, behavior:HitTestBehavior.opaque,
              onTap:played==null?()=>onChoose(card):null,
              child:Stack(children:[
                ExcludeSemantics(child:CardModel(card,width:width,tilt:choice==card?0:-.19)),
                // Align the navigation target to the visible strip of the fan.
                Positioned(left:0,top:0,bottom:0,width:i==cards.length-1?width:math.min(gap,width),
                  child:Semantics(key:Key('${card.rank.name}-${card.suit.name}'),
                    button:true, selected:choice==card, enabled:played==null,
                    label:'${gameTerm(card.rank.mark)} ${gameTerm(card.suit.label)}',
                    onTap:played==null?()=>onChoose(card):null)),
              ]))),
        )
    ]);
  });
}

class DeckScreen extends StatelessWidget {
  const DeckScreen({super.key});
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(msgText('main_013'),style:serif)),
    body:SafeArea(child:GridView.count(padding:const EdgeInsets.all(14),
      crossAxisCount:4,childAspectRatio:.68,mainAxisSpacing:10,crossAxisSpacing:8,
      children:[for(final rank in Rank.values.reversed) for(final suit in Suit.values)
        FlipCard((rank:rank,suit:suit))])));
}

class FlipCard extends StatefulWidget {
  const FlipCard(this.card,{super.key});
  final PlayingCard card;
  @override
  State<FlipCard> createState()=>_FlipCardState();
}
class _FlipCardState extends State<FlipCard> {
  bool back=false;
  @override
  Widget build(BuildContext context)=>Semantics(
    button:true,label:back?msgText('main_016'):'${gameTerm(widget.card.rank.mark)} ${gameTerm(widget.card.suit.label)}',
    child:GestureDetector(onTap:()=>setState(()=>back=!back),
      child:LayoutBuilder(builder:(_,box)=>Center(child:TweenAnimationBuilder<double>(
        duration:const Duration(milliseconds:440),curve:Curves.easeInOut,
        tween:Tween(end:back?math.pi:0.0),
        builder:(_,angle,_)=>CardModel(widget.card,width:box.maxWidth*.93,flip:angle,tilt:-.12),
      )))));
}
