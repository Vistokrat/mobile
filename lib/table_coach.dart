part of 'live_table.dart';

// The first decisions demonstrate the controls. Later help is on demand.
bool _introduce(_Turn t) => t.deal == 1 &&
    (t.phase != 'play' || t.hand.length >= 8);

String _discardHint(int count) => switch (count) {
  0 => msgText('table_coach_001'),
  1 => msgText('table_coach_002'),
  _ => msgText('table_coach_003'),
};

String _explainTurn(_Turn t, Map<int, _Json> playable, int? selected, bool illegal, int discardCount) {
  final ids=t.rows('actions').map((a)=>a['id']).toSet();
  if (selected!=null && playable.containsKey(selected) && !illegal) {
    final verb=t.phase=='discard'?msgText('live_table_049'):msgText('live_table_050');
    return msgText('table_coach_004', [_label(selected), verb, playable.length>1?msgText('table_coach_005'):'']);
  }
  switch (t.phase) {
    case 'bid':
      if (ids.contains('look')) return msgText('table_coach_006');
      if (!ids.any((id)=>id.toString().startsWith('bid:'))) {
        return ids.contains('hold')?msgText('table_coach_007'):msgText('table_coach_008');
      }
      if (t.contract.isEmpty) {
        return msgText('table_coach_009');
      }
      return msgText('table_coach_010', [gameTerm(t.contract)]);
    case 'kitty':
      return msgText('table_coach_011');
    case 'discard':
      if (t.pairDiscard) {
        if (discardCount != 0) return _discardHint(discardCount);
        final tip = t.contract.startsWith('Мизер')
            ? msgText('table_coach_012')
            : msgText('table_coach_013');
        return '$tip ${_discardHint(0)}';
      }
      return t.contract.startsWith('Мизер')
        ? msgText('table_coach_014')
        : msgText('table_coach_015');
    case 'order':
      return msgText('table_coach_016', [gameTerm(t.contract)]);
    case 'whist':
      return ids.contains('pass') ? msgText('table_coach_017', [t.whistHint])
          : msgText('table_coach_018', [t.whistHint]);
    case 'style':
      return msgText('table_coach_019');
    case 'half':
      return msgText('table_coach_020');
    case 'vote':
      return msgText('table_coach_021');
    case 'claim':
      return msgText('table_coach_022');
    case 'play':
      String instruction(String rule) => t.playing!=t.actor?msgText('table_coach_023', [t.name(t.playing), rule]):rule;
      final lead=t.game['lead'];
      final trump=t.game['trump'];
      if (lead is int && lead>=0 && lead<_suits.length) {
        final suit=gameTerm(_suits[lead].label);
        final suits=playable.keys.map((id)=>_card(id).suit).toSet();
        if (suits.contains(_suits[lead])) {
          return instruction(msgText('table_coach_024', [suit]));
        }
        if (trump is int && trump>=0 && trump<_suits.length && suits.contains(_suits[trump])) {
          return instruction(msgText('table_coach_025', [gameTerm(_suits[trump].label)]));
        }
        return instruction(msgText('table_coach_026'));
      }
      return instruction(msgText('table_coach_027'));
    default:
      return t.title;
  }
}

class _CoachLine extends StatelessWidget {
  const _CoachLine({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    key: const Key('coach-line'),liveRegion:true,
    child:Container(
      margin:const EdgeInsets.fromLTRB(14,5,14,9),
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
      decoration:BoxDecoration(
        color:const Color(0xbb092e28),borderRadius:BorderRadius.circular(13),
        border:Border.all(color:const Color(0x60efc87d))),
      child:Row(children:[
        const Icon(Icons.lightbulb_outline_rounded,color:brass,size:19),
        const SizedBox(width:8),
        Expanded(child:Text(text,style:const TextStyle(color:ivory,fontSize:14,height:1.32))),
      ])));
}
