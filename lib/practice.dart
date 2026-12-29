import 'l10n/catalog.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'deck.dart' show ivory, brass;
import 'engine.dart';
import 'live_table.dart';
import 'scores.dart' show whists, contractName;
import 'setup.dart' show header, muted;
import 'table_preferences.dart';

String _signed(int value) => '${value>0?"+":""}${whists(value)}';

class Practice extends StatefulWidget {
 const Practice({super.key,required this.engine,required this.source,required this.preferences});
 final Engine engine;
 final Data source;
 final TablePreferences preferences;
 @override
 State<Practice> createState()=>_PracticeState();
}

class _PracticeState extends State<Practice>{
 late final Data identity={'branch':uniqueId(),'game':widget.source['game'],'rev':widget.source['rev']};
 Data? lesson,turn;
 String? error;
 bool busy=false;
 int step=0;
 @override void initState(){super.initState();load();}
 Future<void> endBranch()async{
   try{await widget.engine.call({...identity,'op':'practice_end'});}
   catch(e){widget.engine.log.write('practice.close',error:e);}
 }
 @override void dispose(){
   if(lesson!=null)unawaited(endBranch());
   super.dispose();
 }
 Future<void> load()async{
   if(busy)return;
   setState((){busy=true;error=null;});
   try{
     final data=await widget.engine.call({...identity,'op':'study'});
     if(!mounted){await endBranch();return;}
     lesson=data;
   }catch(e){error=e is EngineFailure?e.message:msgText('practice_001');}
   finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> advance({int? from,Data? action})async{
   if(busy || (from==null && action?['op']!='act')) return;
   setState(()=>busy=true);
   try{
     final result=await widget.engine.call({...identity,'op':'practice','step':step,
       if(from!=null)'from':from else 'id':action!['id']});
     if(!mounted)return;
     step=result['rev'];
     turn=result;
   }catch(e){
     if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
       e is EngineFailure?e.message:msgText('practice_002'))));}
   }finally{if(mounted)setState(()=>busy=false);}
 }
 void back(){
   if(busy)return;
   if(turn==null){Navigator.pop(context);return;}
   setState(()=>turn=null);
 }
 @override Widget build(BuildContext context){
   final current=turn;
   return PopScope(canPop:current==null,onPopInvokedWithResult:(didPop,_){if(!didPop)back();},
     child:Scaffold(
       appBar:AppBar(title:Text(current==null?msgText('practice_003'):current['result']==null?msgText('main_004'):msgText('practice_004')),
         leading:BackButton(onPressed:back),
         actions:[if(current!=null)IconButton(tooltip:msgText('practice_005'),icon:const Icon(Icons.close),
           onPressed:busy?null:()=>Navigator.pop(context))]),
       body:SafeArea(child:lesson==null?
         Center(child:error==null?const CircularProgressIndicator():Padding(
           padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text(error!,style:muted),TextButton(onPressed:load,child:Text(msgText('practice_006')))]))):
         current!=null && current['result']==null?
           LiveTable(state:current['state'],send:(action)=>advance(action:action),busy:busy,
             preferences:widget.preferences):
           Align(alignment:Alignment.topCenter,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
             child:ListView(key:PageStorageKey(current==null?'decisions':'compare-$step'),
               padding:const EdgeInsets.fromLTRB(18,6,18,28),children:[
               if(busy)const LinearProgressIndicator(),
               if(current==null)...decisions(lesson!) else ...comparison(lesson!,current)
             ]))))));
 }
 List<Widget> decisions(Data data){
   final List points=data['points'];
   final first=points.indexWhere((p)=>p['alternative']!=null);
   return [
     _Outcome(title:msgText('practice_007', [data["deal"]]),entry:data['original']),
     const SizedBox(height:14),
     FilledButton.icon(key:const Key('practice-start'),icon:const Icon(Icons.replay),
       onPressed:busy?null:()=>advance(from:-1),label:Text(msgText('practice_008'))),
     const SizedBox(height:10),
     Text(msgText('practice_009'),style:muted),
     const SizedBox(height:22),
     if(first>=0)...[
       Text(msgText('practice_010'),style:header),
       const SizedBox(height:6),
       Text(msgText('practice_011'),style:muted),
       decision(first,points[first],focus:true),
     ] else Text(points.isEmpty?msgText('practice_012'):msgText('practice_013'),style:muted),
     if(points.length>(first>=0?1:0))...[
       const SizedBox(height:18),
       Text(first>=0?msgText('practice_014'):msgText('practice_015'),style:header),
       Text(msgText('practice_016'),style:muted),
       for(final (i,p) in points.indexed)if(i!=first)decision(i,p),
     ],
   ];
 }
 Widget decision(int i,Data p,{bool focus=false}){
   final Data? tip=p['alternative'];
   return Padding(padding:const EdgeInsets.only(top:10),child:Material(
     color:focus?const Color(0xff17483b):const Color(0xff0e3631),
     borderRadius:BorderRadius.circular(16),child:InkWell(
       key:Key('decision-$i'),borderRadius:BorderRadius.circular(16),
       onTap:busy?null:()=>advance(from:i),child:Padding(padding:const EdgeInsets.all(14),
         child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
           Row(children:[Expanded(child:Text('${gameTerm(p["stage"])}  ·  ${p["auto"]?msgText('practice_017'):msgText('first_lesson_128')} — ${gameTerm(p["label"])}',
             style:const TextStyle(color:ivory,fontWeight:FontWeight.w700))),const Icon(Icons.chevron_right,color:brass)]),
           if(tip!=null)...[const SizedBox(height:6),Text(msgText('practice_018', [gameTerm(tip["label"])]),style:const TextStyle(color:brass)),
             const SizedBox(height:4),Text(gameTerm(tip['reason']),style:muted)],
           if(focus)...[const SizedBox(height:10),Text(msgText('practice_019'),key:Key('practice-tip'),style:TextStyle(color:brass,fontWeight:FontWeight.bold))],
         ])))));
 }
 List<Widget> comparison(Data data,Data result){
   final Data? diff=result['difference'];
   final Data actual=result['result'];
   final int delta=actual['gain']-data['original']['gain'];
   final int? saved=result['saved'];
   return [
    _Outcome(title:msgText('practice_020'),entry:data['original']),const SizedBox(height:12),
    _Outcome(title:msgText('practice_021'),entry:actual),
    const SizedBox(height:20),Text(delta==0?msgText('practice_022'):msgText('practice_023', [_signed(delta)]),style:header),
    if(saved!=null && saved!=0)Text(msgText('practice_024', [saved>0?msgText('practice_025'):msgText('practice_026'), saved.abs()]),style:muted),
    const SizedBox(height:12),
    Text(diff==null?msgText('practice_027'):
     msgText('practice_028', [gameTerm(diff["stage"]), gameTerm(diff["before"]), gameTerm(diff["after"])]),style:muted),
    if(diff!=null)Text(msgText('practice_029'),style:muted),
    const SizedBox(height:20),
    FilledButton(onPressed:back,child:Text(msgText('practice_030'))),
    TextButton(onPressed:()=>Navigator.pop(context),child:Text(msgText('practice_005'))),
   ];
 }
}
class _Outcome extends StatelessWidget{
 const _Outcome({required this.entry,required this.title});
 final Data entry;
 final String title;
 @override Widget build(BuildContext context){
   final Data row=entry['row'];
   const metric=TextStyle(color:brass,fontSize:16,fontWeight:FontWeight.w700);
   return DecoratedBox(decoration:BoxDecoration(color:const Color(0xff103f36),borderRadius:BorderRadius.circular(16)),
     child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text(title,style:muted),const SizedBox(height:6),
       Text(contractName(row),style:header),
       if(row['finish']=='agreed')Text(msgText('practice_031'),style:muted),
       Wrap(spacing:16,runSpacing:4,children:[
         Text({'played','agreed'}.contains(row['finish'])
           ?msgText('practice_032', [row["tricks"][0]]):msgText('practice_033'),style:metric),
         Text(msgText('practice_034', [_signed(entry["gain"]).replaceAll(" ","\u00a0")]),style:metric),
       ]),
     ])));
 }
}
