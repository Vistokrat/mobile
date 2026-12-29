import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'deck.dart';
import 'engine.dart';
import 'setup.dart';

Future<void> showReference(BuildContext context,Data state) {
  final Data rules=state['rules'];
  final phase=state['game']?['phase'];
  final manual=state['mode']=='manual';
  final (title,hint)=switch(phase){
    'bid'=>(msgText('first_lesson_024'),msgText('reference_001')),
    'kitty'||'invite'||'share'=>(msgText('first_lesson_031'),msgText('reference_002')),
    'discard'=>(msgText('first_lesson_040'),state['game']['hand'].length==11
      ? msgText('reference_003')
      : msgText('reference_004')),
    'order'=>(msgText('reference_005'),msgText('reference_006')),
    'whist'||'half'||'dealer'||'style'=>(msgText('player_stats_012'),msgText('reference_007')),
    'ten'=>(msgText('reference_008'),msgText('reference_009')),
    'play'=>(msgText('reference_010'),msgText('reference_011')),
    'vote'||'claim'=>(msgText('reference_012'),msgText('reference_013')),
    _=>manual?(msgText('reference_014'),msgText('reference_015')):
      (msgText('reference_016'),msgText('reference_017')),
  };
  final stage=state['ledger']['stage'] as int;
  int step(String key){
    final list=rules[key] as List;
    return list[stage.clamp(0,list.length-1)];
  }
  return showModalBottomSheet<void>(context:context,showDragHandle:true,isScrollControlled:true,
    useSafeArea:true,builder:(_)=>SafeArea(child:SingleChildScrollView(
      padding:const EdgeInsets.fromLTRB(22,0,22,24),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(profiles[rules['profile']]??msgText('live_table_005'),style:muted),
        const SizedBox(height:4),
        Text(title,style:header),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.all(14),
          decoration:BoxDecoration(color:const Color(0xff103f36),borderRadius:BorderRadius.circular(16)),
          child:Text(hint,style:const TextStyle(color:ivory,fontSize:16,height:1.42))),
        const SizedBox(height:20),
        Text(msgText('reference_018'),style:header.copyWith(fontSize:19,color:brass)),
        const SizedBox(height:8),
        Text(rules['profile']=='rostov'?msgText('reference_019'):
          msgText('reference_020', [step("progress"), step("starts")])),
        Text(rules['gentle']?msgText('game_config_004'):msgText('reference_021')),
        Text(rules['half']?msgText('reference_022'):msgText('reference_023')),
        Text(rules['profile']=='gdansk' && rules['book_014']==true?msgText('reference_024'):rules['whist_ten']?msgText('reference_025'):msgText('reference_026')),
        if(rules['stalingrad'])Text(msgText('reference_027')),
        const Divider(height:28),
        Text(msgText('reference_028'),style:TextStyle(color:brass,fontWeight:FontWeight.w700)),
        Text(msgText('reference_029')),
      ]))));
}
