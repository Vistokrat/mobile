import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'deck.dart';
import 'clay.dart';
import 'clay_plate.dart';
import 'language_menu.dart';
import 'lesson_score.dart';
import 'quiz_score.dart';
import 'setup.dart' show header, muted;
import 'table_art.dart' show Felt;

part 'practice_tasks.dart';
part 'first_lesson.dart';

class Guide extends StatelessWidget {
  const Guide({
    super.key,
    required this.exercise,
    required this.onFinish,
    this.solved = const {},
    this.onSolved,
    this.onCourse,
    this.resumeCourse = false,
  });
  final Widget exercise;
  final VoidCallback onFinish;
  final Set<String> solved;
  final ValueChanged<String>? onSolved;
  final VoidCallback? onCourse;
  final bool resumeCourse;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(msgText('guide_001'), style: header)),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(18), children: [
      if (onCourse != null) ...[
        _Panel(children: [
          Text(msgText('guide_002'), style: header),
          Text(msgText('guide_003'), style: muted),
          FilledButton.icon(key: const Key('open-course'), onPressed: onCourse,
            icon: const Icon(Icons.school_outlined),
            label: Text(resumeCourse ? msgText('guide_004') : msgText('guide_005'))),
        ]),
        const SizedBox(height:12),
      ],
      _Panel(children: [
        Text(msgText('guide_006'), style: header),
        Text(msgText('guide_007'), style: _gold),
        const _Cards(['Т♠','Д♥','10♣']),
        Text(msgText('guide_008'), style: muted),
        FilledButton.icon(icon:const Icon(Icons.play_arrow_rounded),
          style:FilledButton.styleFrom(minimumSize:const Size(0,52),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15))),
          onPressed:()async{
          final finished=await Navigator.push<bool>(context,MaterialPageRoute<bool>(builder:(_)=>const Lesson()));
          if(context.mounted && finished==true)onFinish();
        },label:Text(onCourse==null?msgText('guide_009'):msgText('guide_010'))),
      ]),
      const SizedBox(height:12),
      _ChallengeMenu(solved:solved, onSolved:onSolved),
      const SizedBox(height:12),
      ClayPlate(radius:18,child:ListTile(shape:RoundedRectangleBorder(
        borderRadius:BorderRadius.circular(16)),leading: const Icon(Icons.style_outlined, color:brass),
        title: Text(msgText('guide_011')), subtitle: Text(msgText('guide_012')),
        trailing:const Icon(Icons.chevron_right),
        onTap:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>exercise)))),
      const SizedBox(height:24),
      Text(msgText('guide_013'),style:header),
      const _Conventions(),
      for(final entry in _glossary.entries)
        ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(entry.key),
          expandedAlignment:Alignment.centerLeft,childrenPadding:const EdgeInsets.only(bottom:16),
          children:[Text(entry.value,style:muted)]),
    ])),
  );
}

Map<String,String> get _glossary => {
  msgText('guide_014'):msgText('guide_015'),
  msgText('guide_016'):msgText('guide_017'),
  msgText('guide_018'):msgText('guide_019'),
  msgText('guide_020'):msgText('guide_021'),
  msgText('guide_022'):msgText('guide_023'),
  msgText('guide_024'):msgText('guide_025'),
};

const _gold=TextStyle(color:brass,fontWeight:FontWeight.w700);
const _body=TextStyle(color:ivory,fontSize:16,height:1.42);

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context)=>DecoratedBox(
    decoration: claySurface(radius:22),
    child: Padding(padding:const EdgeInsets.all(16),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,spacing:12,children:children)));
}

// Original scripted deal. Each row is in play order, starting with the leader.
// The teaching line is one possible play, not a legality or strategy engine.
typedef Trick = ({int lead,List<String> cards,int winner,String hint});
List<Trick> get lessonTricks =><Trick>[
  (lead:1,cards:['К♠','10♠','Т♠'],winner:0,hint:msgText('guide_026')),
  (lead:0,cards:['Д♠','9♠','8♠'],winner:0,hint:msgText('guide_027')),
  (lead:0,cards:['Т♥','В♥','10♥'],winner:0,hint:msgText('guide_028')),
  (lead:0,cards:['К♥','9♥','8♥'],winner:0,hint:msgText('guide_029')),
  (lead:0,cards:['Д♥','7♥','В♣'],winner:0,hint:msgText('guide_030')),
  (lead:0,cards:['В♠','7♠','В♦'],winner:0,hint:msgText('guide_033')),
  (lead:0,cards:['9♣','Т♣','К♣'],winner:1,hint:msgText('guide_035')),
  (lead:1,cards:['8♣','Д♣','10♣'],winner:2,hint:msgText('guide_037')),
  (lead:2,cards:['Т♦','8♦','9♦'],winner:2,hint:msgText('guide_038')),
  (lead:2,cards:['Д♦','10♦','К♦'],winner:1,hint:msgText('guide_040')),
];
List<String> get _seats =>[msgText('first_lesson_128'),msgText('first_lesson_126'),msgText('first_lesson_127')];
const _kitty=['Д♥','10♣'];
const _discard=['7♣','7♦'];
const _suits={'♠':Suit.spade,'♣':Suit.club,'♦':Suit.diamond,'♥':Suit.heart};

PlayingCard _card(String id)=>(rank:Rank.values.firstWhere((r)=>r.mark==id.substring(0,id.length-1)),suit:_suits[id[id.length-1]]!);
String _mine(Trick trick)=>trick.cards[(3-trick.lead)%3];
List<String> _hand(int index)=>lessonTricks.skip(index).map(_mine).toList();

class _Cards extends StatelessWidget{
  const _Cards(this.cards,{this.choose,this.selected=const {},this.labels});
  final List<String> cards;
  final List<String>? labels;
  final ValueChanged<String>? choose;
  final Set<String> selected;
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final width=((box.maxWidth-16)/(cards.length<=3 ? 3 : 5)).clamp(38.0,cards.length<=3?68.0:58.0);
    return Wrap(alignment:WrapAlignment.center,spacing:4,runSpacing:6,children:[
      for(final (i,id) in cards.indexed)
        Semantics(label: '${gameTerm(_card(id).rank.mark)} ${gameTerm(_card(id).suit.label)}',button:choose!=null,
          selected:selected.contains(id),
          child:GestureDetector(key:ValueKey('lesson-$id'),behavior:HitTestBehavior.opaque,
            onTap:choose==null?null:()=>choose!(id),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              if(labels!=null)Text(labels![i],style:_gold),
              DecoratedBox(decoration:BoxDecoration(
                color:selected.contains(id)?brass:Colors.transparent,
                borderRadius:BorderRadius.circular(7)),
                child:Padding(padding:const EdgeInsets.all(3),child:CardModel(_card(id),width:width-6,tilt:0))),
              if(selected.contains(id))const Icon(Icons.check_circle,size:18,color:brass),
            ])))
    ]);
  });
}
class _LessonProgress extends StatelessWidget{
  const _LessonProgress(this.stage);
  final int stage;
  @override
  Widget build(BuildContext context){
    final labels=[msgText('guide_041'),msgText('first_lesson_031'),msgText('guide_042'),msgText('first_lesson_067')];
    final section=stage<2?0:stage<4?1:stage<14?2:3;
    final double progress=switch(section){
      0=>(stage+1)/2,1=>(stage-1)/2,2=>(stage-3)/10,_=>(stage-13)/2};
    final compact=MediaQuery.textScalerOf(context).scale(14)>17 || MediaQuery.sizeOf(context).width<360;
    if(compact){
      return Column(children:[
        Text(msgText('guide_043', [section+1, labels[section]]),style:_gold,textAlign:TextAlign.center),
        const SizedBox(height:8),
        LinearProgressIndicator(value:progress,
          color:brass,backgroundColor:const Color(0xff23534a)),
      ]);
    }
    return Semantics(label:msgText('guide_044', [section+1, labels[section]]),
      child:ExcludeSemantics(child:Row(children:[
        for(final (i,label) in labels.indexed)Expanded(flex:i==2?4:3,
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(children:[
            Text(label,style:TextStyle(fontSize:14,fontWeight:FontWeight.w700,
              color:i==section?brass:const Color(0xffb7d0c6)),textAlign:TextAlign.center),
            const SizedBox(height:6),
            LinearProgressIndicator(minHeight:3,
              value:i<section?1:i>section?0:progress,
              color:brass,backgroundColor:const Color(0xff23534a)),
          ]))),
      ])));
  }
}

class Lesson extends StatefulWidget {
  const Lesson({super.key});
  @override
  State<Lesson> createState()=>_LessonState();
}

class _LessonState extends State<Lesson>{
  int stage=0;
  bool revealed=false;
  String? feedback;
  final picks=<String>{};
  final scroll=ScrollController();
  @override
  void dispose(){scroll.dispose();super.dispose();}
  void next([int? to]){
    setState((){
      stage=to??stage+1;
      revealed=false;
      picks.clear();
      feedback=null;
    });
    if(scroll.hasClients)scroll.jumpTo(0);
  }
  void explain(String reason)=>setState(()=>feedback=reason);
  void selectDiscard(String id){
    setState((){
      feedback=null;
      if(picks.remove(id))return;
      if(picks.length==2){
        feedback=msgText('guide_045');
      }else{
        picks.add(id);
      }
    });
  }
  void play(Trick trick,String id){
    final suit=_card(trick.cards.first).suit;
    if(id!=_mine(trick)){
      if(trick.lead!=0 && _card(id).suit!=suit){
        explain(msgText('guide_046', [gameTerm(suit.label)]));
      }else{
        explain(msgText('guide_047', [cardMark(_mine(trick))]));
      }
      return;
    }
    setState((){revealed=true;feedback=null;});
    if(scroll.hasClients)scroll.jumpTo(0);
  }
  Widget answer(String label,VoidCallback onTap)=>OutlinedButton(onPressed:onTap,child:Text(label));
  Widget proceed(String label)=>FilledButton(onPressed:()=>next(),child:Text(label));
  Widget message()=>Semantics(liveRegion:true,child:Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
    decoration:BoxDecoration(color:const Color(0xff493821),borderRadius:BorderRadius.circular(12)),
    child:Text(feedback!,style:const TextStyle(color:Color(0xffffe6af),height:1.4,fontWeight:FontWeight.w600))));
  List<Widget> lesson(){
    switch(stage){
      case 0:
        return [
          Text(msgText('guide_048'),style:header),
          Text(msgText('guide_049'),style:_body),
          _Cards([..._hand(0).where((c)=>!_kitty.contains(c)),..._discard]),
          Text(msgText('guide_050'),style:muted),
          Text(msgText('guide_051'),style:_gold),
          if(feedback!=null)message(),
          Row(children:[for(final n in [3,10,12])Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),
            child:answer('$n',()=>n==10?next():explain(msgText('guide_052')))))]),
        ];
      case 1:return [
        Text(msgText('first_lesson_024'),style:header),
        Text(msgText('guide_053'),style:_body),
        _Cards([..._hand(0).where((c)=>!_kitty.contains(c)),..._discard]),
        Text(msgText('guide_054'),style:muted),
        if(feedback!=null)message(),
        answer(msgText('guide_055'),()=>explain(msgText('guide_056'))),
        answer(msgText('first_lesson_027'),()=>next()),
        answer(msgText('first_lesson_051'),()=>explain(msgText('guide_057'))),
      ];
      case 2:return [
        Text(msgText('guide_058'),style:header),
        Text(msgText('guide_059'),style:_body),
        Text(msgText('guide_060'),style:_gold),
        _Cards([..._hand(0),..._discard],choose:selectDiscard,selected:picks),
        if(feedback!=null)message(),
        FilledButton(onPressed:picks.length==2?(){
          if(picks.containsAll(_discard)){next();}else{explain(msgText('guide_061'));}
        }:null,child:Text(msgText('guide_062', [picks.length]))),
      ];
      case 3:return [
        Text(msgText('guide_063'),style:header),
        Text(msgText('guide_064'),style:_body),
        _Cards(_hand(0)),
        Text(msgText('guide_065'),style:muted),
        proceed(msgText('guide_066')),
      ];
      case 14:
        final wins=lessonTricks.where((t)=>t.winner==0).length;
        final short=missingTricks(6,wins);
        return [
          Text(msgText('guide_067'),style:header),
          Text(msgText('guide_068', [wins, short==0?msgText('guide_069'):msgText('guide_070', [short])]),style:_body),
          for(final (i,name) in _seats.indexed)
            Row(children:[Expanded(child:Text(name,style:_body)),
              Text(msgText('guide_071', [lessonTricks.where((t)=>t.winner==i).length]),style:_gold)]),
          const Divider(),
          Text(msgText('guide_072'),style:_body),
          Text(msgText('guide_073'),style:_gold),
          if(feedback!=null)message(),
          answer(msgText('guide_074'),()=>explain(msgText('guide_075'))),
          answer(msgText('guide_076'),()=>next()),
        ];
      case 15:return [
        const Icon(Icons.check_circle_outline,color:brass,size:50),
        Text(msgText('guide_077'),style:header),
        Text(msgText('guide_078', [missingTricks(6,5)]),style:_body),
        Text(msgText('guide_079'),style:muted),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(msgText('application_080'))),
        answer(msgText('guide_080'),()=>next(0)),
      ];
      default:
        final i=stage-4;
        final trick=lessonTricks[i];
        final count=revealed?3:(3-trick.lead)%3;
        final won=lessonTricks.take(i+(revealed?1:0)).where((t)=>t.winner==0).length;
        return [
          Text(msgText('guide_081', [i+1]),style:header),
          Text(msgText('guide_082', [won]),style:_gold),
          if(count!=0)_Cards(trick.cards.take(count).toList(),
            labels:List.generate(count,(j)=>_seats[(j+trick.lead)%3])),
          if(revealed)...[
            Text(trick.winner==0?msgText('guide_083'):msgText('guide_084', [_seats[trick.winner]]),style:header),
            Text(msgText('guide_085', [cardMark(trick.cards[(trick.winner-trick.lead)%3]), i==9?msgText('guide_086'):msgText('guide_087')]),style:muted),
            proceed(i==9?msgText('guide_088'):msgText('guide_089')),
          ]else...[
            Text(trick.hint,style:_body),
            if(feedback!=null)message(),
            _Cards(_hand(i),choose:(id)=>play(trick,id)),
          ]
        ];
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(msgText('guide_006'))),
    body:SafeArea(child:ListView(controller:scroll,padding:const EdgeInsets.fromLTRB(14,6,14,24),children:[
      _LessonProgress(stage),
      const SizedBox(height:14),
      _Panel(children:lesson()),
    ])));
}
