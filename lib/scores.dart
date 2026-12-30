import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'clay.dart';
import 'clay_switch.dart';
import 'deck.dart';
import 'engine.dart';
import 'setup.dart';
import 'pool_board.dart';

// This is an observation of two consecutive Rust balances. A load, edit or
// a missing Bluetooth update must never invent a change from the ledger text.
List<int>? dealChange(Data? previous,Data current,List<int>? retained,{bool reset=false}){
  if(reset||previous==null)return null;
  final old=previous['balances'],now=current['balances'];
  final history=previous['history'],next=current['history'];
  if(old is! List || now is! List || old.length!=now.length ||
      history is! List || next is! List ||
      previous['rules']?['profile']!=current['rules']?['profile'] ||
      previous['segments']?.length!=current['segments']?.length){return null;}
  if(history.length==next.length){
    for(var i=0;i<old.length;i++){if(old[i]!=now[i])return null;}
    return retained;
  }
  if(history.length+1!=next.length || old.any((v)=>v is! int) || now.any((v)=>v is! int))return null;
  return [for(var i=0;i<old.length;i++)(now[i] as int)-(old[i] as int)];
}

Future<void> showGameScore(BuildContext context, Data state,{List<int>? delta}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x7000100e),
      elevation: 0,
      useSafeArea: true,
      showDragHandle: false,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 500),
      builder: (_) => _GameScore(data: state, delta: delta),
    );

// A display preference only. The ledger, the table and other players are unaffected.
final _showLabels = ValueNotifier<bool>(true);

class _Labels extends StatelessWidget {
  const _Labels(this.value);
  final bool value;

  @override
  Widget build(BuildContext context) => ClaySwitchTile(
    key: const Key('pool-labels'),
    title: Text(msgText('scoreLabels')),
    dense: true,
    value: value,
    onChanged: (value) => _showLabels.value = value,
  );
}

class _GameScore extends StatefulWidget {
  const _GameScore({required this.data, this.delta});
  final Data data;
  final List<int>? delta;

  @override
  State<_GameScore> createState() => _GameScoreState();
}

class _GameScoreState extends State<_GameScore> {
  bool _simple = true;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final deal = data['deal'] as int? ?? 1;
    final between = data['game'] == null && deal > 1;
    final short = MediaQuery.sizeOf(context).height < 640;
    final compact = MediaQuery.sizeOf(context).height < 420 ||
        MediaQuery.textScalerOf(context).scale(16) > 30;
    final heading = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10, children: [
          Text(msgText('scores_001'), style: TextStyle(fontSize: short ? 19 : 22,
            fontWeight: FontWeight.w800, color: Color(0xfffaf5e8))),
          Text(msgText('application_036', [between ? deal - 1 : deal]), style: muted.copyWith(fontSize: 13)),
        ]),
      SizedBox(height: short ? 8 : 14),
      DecoratedBox(
        decoration: claySurface(radius: 30, inset: true),
        child: Padding(padding: const EdgeInsets.all(4), child: Row(children: [
          _tab(msgText('scores_002'), true), _tab(msgText('config_library_036'), false),
        ])),
      ),
      SizedBox(height: short ? 6 : 12),
    ]);

    return SafeArea(top: false, child: Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      padding: short ? const EdgeInsets.fromLTRB(14, 8, 14, 10)
          : const EdgeInsets.fromLTRB(18, 10, 18, 16),
      decoration: claySurface(radius: 30).copyWith(
        gradient: const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xff1a5145), Color(0xff0f382f), Color(0xff082b25)],
        ),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: Container(width: 38, height: 4, decoration: const BoxDecoration(
            color: Color(0xff679d8c), borderRadius: BorderRadius.all(Radius.circular(4)),
            boxShadow: [
              BoxShadow(color: Color(0x55ccffe5), offset: Offset(0, -1)),
              BoxShadow(color: Color(0x90051e18), offset: Offset(0, 1), blurRadius: 2),
            ]))),
          SizedBox(height: short ? 8 : 14),
          if (!compact) heading,
          Flexible(child: SingleChildScrollView(
            key: ValueKey(_simple),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (compact) heading,
              ValueListenableBuilder<bool>(
                valueListenable: _showLabels,
                builder: (_, labels, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!_simple) _Labels(labels),
                  Sheet._game(data: data, delta: widget.delta, simple: _simple, labels: labels),
                ]),
              ),
            ]),
          )),
          SizedBox(height: short ? 8 : 14),
          DecoratedBox(decoration: claySurface(radius: 32, gold: true), child: TextButton(
            style: TextButton.styleFrom(foregroundColor: green, minimumSize: const Size(0, 50),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            onPressed: () => Navigator.pop(context),
            child: Text(msgText('scores_003')),
          )),
        ],
      ),
    ));
  }

  Widget _tab(String label, bool simple) {
    final selected = simple == _simple;
    return Expanded(child: Semantics(selected: selected, child: DecoratedBox(
      decoration: selected ? clayPearl(radius: 30) : const BoxDecoration(),
      child: TextButton(
        key: Key(simple ? 'score-simple' : 'score-pool'),
        onPressed: () {
          if (!selected) setState(() => _simple = simple);
        },
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          backgroundColor: Colors.transparent,
          foregroundColor: selected ? green : const Color(0xffc7e0d5),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        child: Text(label),
      ),
    )));
  }
}

String half(int v)=>v.isEven?'${v~/2}':displayDecimal('${v/2}');
String whists(int v){
  if(v%120==0)return '${v~/120}';
  final a=v.abs(),d=a.gcd(120);
  return '${v<0?"−":""}${a>=120?"${a~/120} ":""}${a%120~/d}/${120~/d}';
}

String _balance(int value) => '${value>0?"+":""}${whists(value)}';
Color _balanceColor(int value) => value>0?const Color(0xff9be3bc):value<0?const Color(0xffffb3a5):ivory;

String contractName(Data r)=>switch(r['kind']){
  'redeal'=>msgText('scores_004'),
  'pass'=>msgText('first_lesson_060'),
  'misere'=>msgText('bid_picker_008'),
  _=>'${r['level']} ${[msgText('bid_picker_001'),msgText('bid_picker_002'),msgText('bid_picker_003'),msgText('bid_picker_004'),msgText('bid_picker_005')][r['suit']]}',
};

class LastDealExplanation extends StatelessWidget {
  const LastDealExplanation({super.key,required this.data});
  final Data data;
  @override Widget build(BuildContext context){
    final Data entry=(data['history'] as List).last;
    final Data r=entry['result'];
    final int t=r['tricks'][r['declarer']];
    final String who=r['declarer']==0?msgText('first_lesson_128'):data['names'][r['declarer']];
    final String reason=switch(r['finish']){
      'conceded'=>msgText('scores_005'),
      'half'=>msgText('scores_006'),
      'escape'=>msgText('scores_007'),
      _=>switch(r['kind']){
        'pass'=>msgText('scores_008', [r["tricks"][0]]),
        'misere'=>'$who · ${t==0?msgText('scores_009'):msgText('scores_010', [t])}.',
        _=>msgText('scores_011', [who, t, r["level"], t>=r["level"]?msgText('guide_069'):msgText('guide_070', [r["level"]-t])]),
      }
    };
    return Padding(padding:const EdgeInsets.only(top:12), child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(contractName(r),style:const TextStyle(color:brass,fontSize:18,fontWeight:FontWeight.w700)),
        Text(reason,style:muted),
      ]));
  }
}

class Sheet extends StatelessWidget{
  const Sheet({super.key,required this.data,this.entry,this.delta}) : _live=false, simple=false, labels=true;
  const Sheet._game({required this.data,this.delta,required this.simple,required this.labels}) : entry=null, _live=true;
  final bool simple, labels;
  final Data data;
  final List<int>? delta;
  final int? entry;
  final bool _live;
  @override
  Widget build(BuildContext context){
    final Data l=data['ledger'];
    final List n=data['names'];
    final List h=data['history'];
    final firstDeal=data['deal'] is int&&data['deal']>h.length?(data['deal'] as int)-h.length:1;
    final idx=entry??h.length-1;
    final List<int> ids=List.generate(n.length,(i)=>i);
    final int? viewer=data['viewer']??(data['humans']==1?0:null);
    final change=delta;
    final mine=viewer!=null && change!=null && change.length==n.length && h.isNotEmpty
        ? change[viewer] : null;
    final profile=profiles[data['rules']['profile']];
    final club=['nk','gdansk'].contains(data['rules']['profile']);
    final target=club?'∞':'${data['rules']['target']}';
    final sharedGoal=data['rules']['profile']=='peter';
    final goalLabel=club?msgText('scores_012'):
      sharedGoal?msgText('scores_013', [data["rules"]["target"]*n.length]):
      msgText('scores_014', [target]);
    Widget line(int i) => _ResultLine(
      name:simple?n[i]:_live?'${i+1} · ${n[i]}':n[i],mine:_live&&i==viewer,
      balanceLabel:_live?msgText('online_069'):msgText('scores_015'),
      pool:half(l['pool'][i]),mountain:half(l['mountain'][i]),
      value:data['balances'][i],goal:club?null:
        l['pool'][i]/(2*data['rules']['target']),
      summary:simple, target:club||sharedGoal?null:target);
    if(simple){
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
        Text(msgText('online_066'),style:muted),
        if(club||sharedGoal) Text(goalLabel,style:muted),
        for(final i in ids) line(i),
      ]);
    }
    final paper=n.length==3||n.length==4;
    Widget board(bool showLabels)=>PoolBoard(showLabels:showLabels,names:n.cast<String>(),
      pool:[for(int i in ids)half(l['pool'][i])],
      mountain:[for(int i in ids)half(l['mountain'][i])],
      whists:[for(int i in ids)[for(int j in ids)half(l['whists'][i][j])]],
      target:target,felt:_live,viewer:_live?viewer:null);
    if(_live && !labels){
      // Use the same cell values as the annotated sheet. Seat numbers and
      // identical positions preserve directions when the words are hidden.
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(paper) board(false),
        const SizedBox(height:10),
        Container(
          decoration:claySurface(radius:18,inset:true),
          padding:const EdgeInsets.symmetric(vertical:6,horizontal:12),
          child:Column(children:[
            for(final i in ids)Semantics(
              container:true,
              label:msgText('scoreRead', [n[i], half(l["pool"][i]), half(l["mountain"][i]), _balance(data["balances"][i])]),
              excludeSemantics:true,
              child:Padding(padding:const EdgeInsets.symmetric(vertical:6),
                child:Row(children:[
                  SizedBox(width:32,child:Text('${i+1}',style:TextStyle(
                    color:i==viewer?brass:ivory,fontWeight:FontWeight.w700))),
                  if(!paper)...[
                    Expanded(child:Text(half(l['pool'][i]),style:const TextStyle(color:ivory))),
                    Expanded(child:Text(half(l['mountain'][i]),style:const TextStyle(color:Color(0xffffb3a5)))),
                  ],
                  Expanded(flex:2,child:Align(alignment:Alignment.centerRight,child:FittedBox(
                    fit:BoxFit.scaleDown,child:Text(_balance(data['balances'][i]),
                    key:i==viewer?const Key('viewer-balance'):null,
                    style:TextStyle(color:_balanceColor(data['balances'][i]),fontWeight:FontWeight.w800,fontSize:19))))),
                ])),
            ),
          ]),
        ),
        if(!paper)SingleChildScrollView(scrollDirection:Axis.horizontal,
          child:DataTable(columnSpacing:18,horizontalMargin:8,columns:[
            const DataColumn(label:Text('→')),
            for(final i in ids)DataColumn(numeric:true,label:Text('${i+1}')),
          ],rows:[
            for(final i in ids)DataRow(cells:[
              DataCell(Text('${i+1}',style:const TextStyle(color:brass))),
              for(final j in ids)DataCell(i==j?const Text('—'):Text(half(l['whists'][i][j]),
                semanticsLabel:'${n[i]} → ${n[j]} · ${half(l["whists"][i][j])}')),
            ]),
          ])),
      ]);
    }
    Widget amounts(List amounts)=>Column(children:[
      for(int i in ids)Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[
        Expanded(child:Text(n[i])),Text(whists(amounts[i]),style:const TextStyle(color:brass)),
      ])),
    ]);
    Widget history(Data item,int number){
      final r=item['result'];
      return ExpansionTile(tilePadding:EdgeInsets.zero,title:Text('$number  ·  ${contractName(r)}'),
        subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(msgText('scores_016', [n[item['dealer']]])),
          if(r['finish']=='conceded')Text(n.length==2?msgText('first_lesson_051'):msgText('scores_017'))
          else if(r['finish']=='half')Text(msgText('scores_018'))
          else if(r['finish']=='escape')Text(msgText('config_library_051'))
          else if(r['kind']!='redeal')Wrap(spacing:14,children:[
            for(final i in ids)Text('${n[i]} · ${r["tricks"][i]}',style:muted),
          ]),
        ]),
        childrenPadding:const EdgeInsets.only(bottom:12),expandedCrossAxisAlignment:CrossAxisAlignment.start,
        children:[
          if(r['kind']!='pass'&&r['kind']!='redeal')Text(msgText('scores_019', [n[r['declarer']]])),
          if((r['whist'] as List).isNotEmpty)Text(msgText('scores_020', [[for(final i in r['whist'])n[i]].join(", ")])),
          for(final line in item['notes'])Text(line,style:muted),
          for(final a in item['actions'])
            Text('${n[a['seat']]} · ${a['label']??(a['type']=='winner'?msgText('scores_021'):'${['7','8','9','10',msgText('deck_001'),msgText('deck_002'),msgText('deck_003'),msgText('deck_004')][a['card']%8]} ${[msgText('bid_picker_001'),msgText('bid_picker_002'),msgText('bid_picker_003'),msgText('bid_picker_004')][a['card']~/8]}')}',style:muted),
        ]);
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!_live)Text('$profile  ·  ${data['closed']?msgText('first_lesson_123'):msgText('config_library_036')}',style:header),
      if(_live || mine!=null)Container(
        padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),
        decoration:claySurface(radius:16,inset:true),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Wrap(alignment:WrapAlignment.spaceBetween,spacing:12,runSpacing:4,children:[
          Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('$profile · ${club?msgText('scores_022'):msgText('scores_023', [target])}',style:muted),
            if(viewer!=null)
              Text('№${viewer+1} · ${n[viewer]}',
                style:const TextStyle(color:ivory,fontSize:17,fontWeight:FontWeight.w700)),
          ]),
          if(viewer!=null)Wrap(alignment:WrapAlignment.spaceBetween,
              crossAxisAlignment:WrapCrossAlignment.center,spacing:10,children:[
            Text(msgText('scores_024'),style:muted),
            FittedBox(fit:BoxFit.scaleDown,child:Text(_balance(data['balances'][viewer]),
              key:const Key('viewer-balance'),style:header.copyWith(
                fontWeight:FontWeight.bold,color:_balanceColor(data['balances'][viewer])))),
          ]),
        ]),
        if(mine!=null)...[
          const Divider(height:18,color:Color(0x44e6c286)),
          Wrap(alignment:WrapAlignment.spaceBetween,spacing:12,children:[
            Text(msgText('scores_025', [firstDeal+h.length-1]),style:muted),
            Text(msgText('scores_026', [_balance(mine)]),key:const Key('deal-change'),style:TextStyle(
              color:_balanceColor(mine),fontWeight:FontWeight.bold,fontSize:16)),
          ]),
        ],
      ])),
      if(_live)...[
        if(paper)...[
          const SizedBox(height:10),board(true),
        ],
      ],
      const SizedBox(height:8),
      Container(
        padding:const EdgeInsets.fromLTRB(13,10,13,4),
        decoration:claySurface(radius:20,inset:true),
        child:Column(children:[
          if(!_stackScores(context)) Row(children:[
            Expanded(child:Text(msgText('scores_028'),style:muted)),
            SizedBox(width:44,child:Text(msgText('config_library_036'),style:muted)),
            SizedBox(width:43,child:Text(msgText('online_068'),style:muted)),
            SizedBox(width:75,child:Text(_live?msgText('online_069'):msgText('scores_015'),textAlign:TextAlign.right,style:muted)),
          ]),
          for(final i in ids)...[
            if(!_stackScores(context) || club)
              const Divider(height:14,color:Color(0x33e6c286))
            else
              const SizedBox(height:12),
            line(i),
            if(_live && paper)
              Align(alignment:Alignment.centerLeft,child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                for(final j in sheetRecipients(n.length,i))
                  Text(msgText('scoreWhists',[n[j],half(l['whists'][i][j])]),style:muted),
              ])),
          ],
        ])),
      if(_live)...[
        const SizedBox(height:8),

        if(h.isEmpty && (data['deal'] ?? 1) == 1 && data['closed'] != true)
          Text(msgText('scores_030'),style:muted),
        ExpansionTile(tilePadding:EdgeInsets.zero,leading:const Icon(Icons.info_outline,color:brass),
          title:Text(msgText('scores_031')),expandedCrossAxisAlignment:CrossAxisAlignment.start,
          children:[
            Text(goalLabel),
            Text(msgText('scores_032')),
            Text(msgText('scores_033')),
            Text(msgText('scores_034')),
          ]),
        if(h.isNotEmpty)ExpansionTile(
          tilePadding:EdgeInsets.zero,leading:const Icon(Icons.history,color:brass),
          title:Text(msgText('scores_035')),
          children:[_Postings(history:h,names:n,firstDeal:firstDeal)]),
      ]else if(paper)
        ExpansionTile(key:const Key('paper-view'),tilePadding:EdgeInsets.zero,
          leading:const Icon(Icons.auto_stories_outlined,color:brass),title:Text(msgText('scores_036')),
          children:[ValueListenableBuilder<bool>(valueListenable:_showLabels,
            builder:(_,visible,_)=>Column(children:[_Labels(visible),board(visible),if(visible) Padding(padding:const EdgeInsets.only(top:8),child:Text(msgText('pool_board_003'),style:muted))]))]),
      ExpansionTile(tilePadding:EdgeInsets.zero,leading:const Icon(Icons.compare_arrows,color:brass),
        title:Text(msgText('scores_037')),children:[
          for(int i in ids)for(int j in ids)if(i<j)
            Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
              Expanded(child:Text(n[i])),
              Flexible(flex:2,child:FittedBox(fit:BoxFit.scaleDown,
                child:Text('${half(l['whists'][i][j])} →     ← ${half(l['whists'][j][i])}',
                  style:const TextStyle(color:brass)))),
              Expanded(child:Text(n[j],textAlign:TextAlign.end)),
            ])),
        ]),
      if(data['audited']==true)Padding(padding:EdgeInsets.only(top:10),
        child:Row(children:[Icon(Icons.check_circle_outline,size:18,color:brass),SizedBox(width:8),
          Expanded(child:Text(msgText('scores_038'),style:muted))])),
      if(!_live&&idx>=0 && idx<h.length)...[
        ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(msgText('scores_039')),
          expandedCrossAxisAlignment:CrossAxisAlignment.start,children:[
            for(final note in h[idx]['notes'])Text(_nameSeats(note,n)),
          ]),
      ],
      if((data['segments'] as List).isNotEmpty)...[
        const SizedBox(height:16),
        if(data['total'] case final List total when total.length==n.length)...[
          Text(msgText('scores_040'),style:header),amounts(total),
        ]else Text(msgText('scores_041'),style:header),
        for(final seg in data['segments'])
          ExpansionTile(title:Text(msgText('scores_042', [profiles[seg['rules']['profile']]])),children:[
            amounts(seg['balances']),
            for(final e in (seg['history'] as List).indexed)history(e.$2,e.$1+1),
          ]),
      ],
      if(h.isNotEmpty)...[
        const SizedBox(height:16),Text(msgText('scores_043'),style:header),
        for(final e in h.indexed.toList().reversed)history(e.$2,e.$1+firstDeal),
      ],
    ]);
  }
}

// The engine supplies the current totals and the original postings per deal.
// Keep their order and wording, including half-points and corrections.
String _nameSeats(String note,List names)=>note.replaceAllMapped(RegExp(r'№([1-6])\b'),(match){
  final seat=int.parse(match[1]!)-1;
  return seat<names.length?names[seat]:match[0]!;
});
class _Postings extends StatelessWidget {
  const _Postings({required this.history,required this.names,required this.firstDeal});
  final List history,names;
  final int firstDeal;

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,
    children:[
      for(final (i,row) in history.indexed)...[
        Padding(padding:const EdgeInsets.only(top:10,bottom:4),
          child:Text(msgText('live_table_026', [i+firstDeal, contractName(row['result'])]),
            style:const TextStyle(color:brass,fontWeight:FontWeight.bold))),
        if((row['notes'] as List).isEmpty)Text(msgText('scores_044'),style:muted),
        for(final note in row['notes'])Text(_nameSeats(note,names)),
      ],
      const SizedBox(height:12),
    ],
  );
}

bool _stackScores(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 360 ||
    MediaQuery.textScalerOf(context).scale(14) > 17;

class _ResultLine extends StatelessWidget{
  const _ResultLine({required this.name,required this.pool,required this.mountain,required this.value,required this.balanceLabel,this.goal,this.mine=false,required this.summary,this.target});
  final bool summary;
  final String? target;
  final String balanceLabel;
  final String name,pool,mountain;
  final int value;
  final double? goal;
  final bool mine;
  @override
  Widget build(BuildContext context){
    final tint=_balanceColor(value);
    Widget number(String s,double width,{bool strong=false})=>SizedBox(width:width,child:
      Align(alignment:strong?Alignment.centerRight:Alignment.centerLeft,child:
        FittedBox(fit:BoxFit.scaleDown,child:Text(s,style:TextStyle(
          fontSize:strong?18:15,color:strong?tint:ivory,fontWeight:FontWeight.w700)))));
    final player=Text(name,style:TextStyle(color:mine?brass:ivory,fontWeight:FontWeight.w600));
    final progress=goal==null?null:Padding(padding:const EdgeInsets.only(top:6),
      child:DecoratedBox(
        decoration:const BoxDecoration(
          borderRadius:BorderRadius.all(Radius.circular(3)),
          gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
            colors:[Color(0xff051c18),Color(0xff234e43)]),
          boxShadow:[BoxShadow(color:Color(0x3867b295),offset:Offset(0,1))],
        ),
        child:LinearProgressIndicator(minHeight:summary?5:3,value:goal!.clamp(0,1),color:summary?tint:brass,
          semanticsLabel:msgText('game_config_025', [name]),backgroundColor:Colors.transparent,
          borderRadius:BorderRadius.circular(3))));
    if(summary){
      final short=MediaQuery.sizeOf(context).height<640;
      final label=Text(mine && name!=msgText('first_lesson_128') ? msgText('scores_045', [name]):name,
        style:TextStyle(color:mine?brass:ivory,fontSize:short?15:16,fontWeight:FontWeight.w700));
      final result=Text(_balance(value),key:mine?const Key('viewer-balance'):null,
        semanticsLabel:msgText('scores_046', [_balance(value)]),
        style:TextStyle(color:tint,fontSize:short?18:21,fontWeight:FontWeight.w800,
          fontFeatures:const [FontFeature.tabularFigures()]));
      return Padding(padding:EdgeInsets.symmetric(vertical:short?5:10),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          // Short names and scores share the line even at large text sizes.
          // Long names or large balances wrap without cutting off digits.
          Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,
            spacing:10,children:[label,result]),
          Text(target==null?msgText('scores_047', [pool]):msgText('scores_048', [pool, target]),style:muted.copyWith(fontSize:13)),
          if(target!=null) ?progress,
        ]));
    }
    if(_stackScores(context)){
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        player,
        Wrap(spacing:16,children:[Text(msgText('scores_047', [pool]),style:muted),Text(msgText('scores_049', [mountain]),style:muted)]),
        Wrap(spacing:12,children:[Text(balanceLabel,style:muted),
          Text(_balance(value),style:TextStyle(color:tint,fontWeight:FontWeight.w700))]),
        ?progress,
      ]);
    }
    return Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[
      Expanded(child:Padding(padding:const EdgeInsets.only(right:12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[player,?progress]))),
      number(pool,44),number(mountain,43),number(_balance(value),75,strong:true),
    ]));
  }
}
