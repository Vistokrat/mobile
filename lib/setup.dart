import 'l10n/catalog.dart';
import 'bot_names.dart';
import 'package:material_ui/material_ui.dart';
import 'clay_switch.dart';
import 'deck.dart';
import 'engine.dart';
import 'perf_probe.dart';
import 'decision_clock.dart';
import 'config/config_library.dart';
import 'config/config_store.dart';
import 'config/game_config.dart';

export 'config/game_config.dart' show ruleOptions, botLevels;

const header=TextStyle(fontFamily:'Lora',fontSize:24,color:ivory);
const muted=TextStyle(color:Color(0xffb7d0c6),height:1.45);
typedef NearbySetup = ({int seats, int dealer, Data rules, bool timed, bool peek,
  bool editing, int minimum});
class Setup extends StatefulWidget {
  const Setup({super.key,required this.presets,required this.variants,required this.manual,this.current,this.nearby,this.playerName});
  final NearbySetup? nearby;
  final String? playerName;
  final Data variants;
  final List presets;
  final bool manual;
  final Data? current;
  @override
  State<Setup> createState()=>_SetupState();
}
class _SetupState extends State<Setup>{
  late int humans, dealer;
  bool hussar=true;
  bool noDummy=true;
  bool submitted=false;
  bool _openingConfigs=false;
  bool timed=false;
  bool allowPeek=false;
  final levels=[1,1];
  final _draw=BotDraw();
  List<String> get _opponents=>_draw.forTable(
    names.take(humans).map((field)=>field.text), count-humans);
  late Data rules;
  final names=List.generate(6,(i)=>TextEditingController(text:msgText('nearby_021', [i+1])));
  final prices=TextEditingController(),starts=TextEditingController(),target=TextEditingController();
  String? error;
  int get count=>humans==1||humans==2&&!hussar?3:humans;
  bool get club=>['gdansk','nk'].contains(rules['profile']);
  bool get switching=>widget.current!=null;
  bool get nearby=>widget.nearby!=null;
  @override
  void initState(){
    super.initState();
    perfMark('setup');
    names[0].text=widget.playerName??msgText('player_hub_001');
    final link=widget.nearby;
    humans=link?.seats??widget.current?['humans']??(widget.manual?3:1);
    dealer=link?.dealer??widget.current?['dealer']??0;
    timed=link?.timed??false;
    allowPeek=link?.peek??false;
    hussar=widget.current==null||(widget.current!['names'] as List).length==2;
    noDummy=link!=null ? humans!=2 || link.rules['no_dummy']==true :
      widget.current==null || widget.current?['rules']['no_dummy']==true;
    load(link?.rules??widget.current?['rules']??widget.presets.first);
  }
  Data get standard=>widget.presets.firstWhere((p)=>p['profile']==rules['profile']);
  List get usualPrices=>club && count==4 ? widget.variants['clubFourProgress'] : standard['progress'];
  void load(Data preset){
    rules={...preset};
    if(nearby)rules.remove('no_dummy');
    final useDefaults = club && preset != widget.current?['rules'] && preset != widget.nearby?.rules;
    prices.text=(useDefaults ? usualPrices : rules['progress']).join(', ');
    starts.text=rules['starts'].join(', ');
    target.text=rules['target'].toString();
  }
  void _selectProfile(Data preset){
    if(rules['profile']==preset['profile'])return;
    final old=rules;
    final defaults=standard;
    final customPrices=prices.text!=usualPrices.join(', ') ? prices.text : null;
    final customStarts=starts.text!=defaults['starts'].join(', ') ? starts.text : null;
    final previousTarget=target.text;
    setState((){
      load(preset);
      // Clubs use their preset target even while a numeric goal is kept for later.
      target.text=previousTarget;
      if(customPrices!=null)prices.text=customPrices;
      if(customStarts!=null)starts.text=customStarts;
      for(final key in ['escape','zero',...ruleOptions.keys]){
        if(old[key]!=defaults[key] && (key=='escape'||key=='zero'||
            editableRule(key,old['profile'],_mode)&&editableRule(key,preset['profile'],_mode))){
          rules[key]=old[key];
        }
      }
    });
  }
  @override
  void dispose(){
    for(final c in [...names,prices,starts,target]){c.dispose();}
    super.dispose();
  }
  ConfigMode get _mode=>nearby?ConfigMode.nearby:widget.manual?ConfigMode.live:ConfigMode.local;

  Data _draft(){
    List<int> parse(TextEditingController c)=>c.text.trim().split(RegExp(r'[,\s]+')).map(int.parse).toList();
    return {...rules,'progress':parse(prices),'starts':parse(starts),
      if(!club)'target':int.parse(target.text)};
  }

  GameConfig _capture()=>GameConfig.capture(
    mode:_mode,presets:widget.presets,humans:humans,dealer:dealer,
    noDummy:count==2 && noDummy,timed:timed,peek:allowPeek,
    bots:levels.take(count-humans).toList(),rules:_draft());

  Future<void> _configs()async{
    if(_openingConfigs || submitted || switching)return;
    FocusScope.of(context).unfocus();
    _openingConfigs=true;
    try{
      final store=ConfigStore(_mode,widget.presets);
      final config=await Navigator.push<GameConfig>(context,MaterialPageRoute(
        builder:(_)=>ConfigLibrary(store:store,
          current:_capture,minimum:widget.nearby?.minimum??1)));
      if(!mounted || config==null)return;
      setState((){
        humans=config.humans;
        dealer=config.dealer;
        timed=config.timed;
        allowPeek=config.peek;
        hussar=humans!=2 || config.count==2;
        noDummy=config.count!=2 || config.noDummy;
        for(var i=0;i<levels.length;i++){
          levels[i]=i<config.bots.length?config.bots[i]:1;
        }
        // Applying an existing setup must retain custom club progress.
        rules={...config.rules};
        prices.text=rules['progress'].join(', ');
        starts.text=rules['starts'].join(', ');
        target.text=rules['target'].toString();
        error=null;
      });
    }finally{_openingConfigs=false;}
  }

  void finish(){
    if(ModalRoute.of(context)?.isCurrent!=true)return;
    if(submitted)return;
    FocusScope.of(context).unfocus();
    try{
      rules=_draft();
      final seats=[for(final field in names.take(humans))field.text.trim(),..._opponents];
      if(!switching&&(seats.any((s)=>s.isEmpty)||seats.toSet().length!=seats.length)){
        setState(()=>error=msgText('setup_001'));return;
      }
      if(rules['target']<1||rules['target']>100||
        [rules['progress'],rules['starts']].any((a)=>a.length>12)||
        (rules['progress'] as List<int>).any((x)=>x<1||x>100)||
        (rules['starts'] as List<int>).any((x)=>x<6||x>10)){
        throw const FormatException();
      }
      submitted=true;
      if(nearby){
        Navigator.pop(context,<String,dynamic>{
          'humans':humans,'dealer':dealer,'timed':timed,'peek':allowPeek,
          'rules':{...rules,if(count==2 && noDummy)'no_dummy':true},
        });
        return;
      }
      Navigator.pop(context,<String,dynamic>{
        'op':switching?'switch':'new','rules':{...rules,if(count==2)'no_dummy':noDummy},
        if(!switching && !widget.manual && timed)'timed':true,
        if(!switching && !widget.manual && count>humans)'ai_v1':levels.take(count-humans).toList(),
        if(!switching && !widget.manual && humans==1 && allowPeek)'allow_peek':true,
        if(!switching)...{'humans':humans,'names':seats,'manual':widget.manual,'dealer':dealer},
      });
    } on FormatException{
      setState(()=>error=msgText('setup_002'));
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(nearby?msgText('setup_003'):switching?msgText('application_073'):widget.manual?msgText('application_037'):msgText('application_021')),
      actions:[if(!switching)IconButton(key:const Key('config-library'),
        tooltip:msgText('config_library_019'),icon:const Icon(Icons.bookmarks_outlined,color:brass),onPressed:_configs)]),
    bottomNavigationBar:SafeArea(top:false,child:Padding(
      padding:const EdgeInsets.fromLTRB(20,8,20,12),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(error!=null)Semantics(liveRegion:true,child:Padding(padding:const EdgeInsets.only(bottom:8),
          child:Text(error!,style:const TextStyle(color:Color(0xffffb3a5))))),
        FilledButton.icon(key:const Key('setup-submit'),onPressed:finish,
          style:FilledButton.styleFrom(minimumSize:const Size(0,54),shape:RoundedRectangleBorder(
            borderRadius:BorderRadius.circular(16))),
          icon:Icon(nearby?Icons.bluetooth:switching?Icons.check:widget.manual?Icons.edit_note_rounded:Icons.style_rounded),
          label:Text(nearby?(widget.nearby!.editing?msgText('setup_004'):msgText('online_059')):
            switching?msgText('setup_005'):widget.manual?msgText('setup_006'):msgText('nearby_club_038'),
            style:const TextStyle(fontSize:17,fontWeight:FontWeight.w800))),
      ]))),
    body:SafeArea(child:ListView(keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      padding:const EdgeInsets.fromLTRB(20,8,20,24),children:[
      if(!switching)...[
        Text(nearby?msgText('setup_007'):widget.manual?msgText('setup_008'):msgText('online_050'),style:header),
        const SizedBox(height:12),
        Wrap(spacing:6,runSpacing:4,children:[
          for(int i=widget.manual||nearby?2:1;i<=6;i++)
            ChoiceChip(key:Key('people-$i'),showCheckmark:false,
              label:Text('$i',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
              labelPadding:const EdgeInsets.symmetric(horizontal:10),selected:humans==i,
              labelStyle:choiceStyle(humans==i),
              onSelected:i<(widget.nearby?.minimum??1)?null:(chosen){
                if(!chosen)return;
                setState((){
                final defaultPrices=club && prices.text==usualPrices.join(', ');
                humans=i;
                if(dealer>=count)dealer=0;
                if(i!=1 && !nearby)allowPeek=false;
                if(defaultPrices)prices.text=usualPrices.join(', ');
              });}),
        ]),
        if(nearby)...[
          const SizedBox(height:6),
          Text(count>3?msgText('setup_009'):
            msgText('setup_010'),style:muted),
          DropdownButtonFormField<int>(key:ValueKey('dealer-$humans'),initialValue:dealer,
            decoration:InputDecoration(labelText:msgText('config_library_034')),
            items:[for(int i=0;i<humans;i++)DropdownMenuItem(value:i,
              child:Text(i==0?msgText('setup_011'):msgText('nearby_021', [i+1])))],
            onChanged:(v){if(v!=null)setState(()=>dealer=v);}),
        ]else ...[
        if(humans==2&&!widget.manual)
          ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(msgText('setup_012')),
            subtitle:Text(msgText('setup_013')),value:hussar,
            onChanged:(v)=>setState((){hussar=v;if(dealer>=count)dealer=0;})),
        const SizedBox(height:6),
        Text(widget.manual?msgText('setup_014'):
          humans==1?msgText('setup_015'):count>=5?msgText('setup_009'):
          msgText('setup_016'),style:muted),
        const SizedBox(height:12),
        if(humans==1)ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(msgText('setup_017')),
          children:[for(int i=0;i<count;i++)seatRow(i)])
        else for(int i=0;i<count;i++)seatRow(i),
        if(!widget.manual && count>humans)
          ExpansionTile(key:const Key('opponents'),tilePadding:EdgeInsets.zero,
            title:Text(msgText('setup_018')),
            subtitle:Text(levels.take(count-humans).map((v)=>botLevels[v]).join('  ·  '),style:muted),
            children:[
              for(int i=0;i<count-humans;i++)
                Padding(padding:const EdgeInsets.only(bottom:12), child:DropdownButtonFormField<int>(
                  key:Key('bot-level-$i'),initialValue:levels[i],isExpanded:true,
                  decoration:InputDecoration(labelText:_opponents[i]),
                  items:[for(final (level,name) in botLevels.indexed)
                    DropdownMenuItem(value:level,child:Text(name))],
                  onChanged:(v){if(v!=null)setState(()=>levels[i]=v);})),
              Text(msgText('setup_019'),style:muted),
              const SizedBox(height:12),
            ]),
        if(!widget.manual)ClockOption(value:timed,onChanged:(value)=>setState(()=>timed=value)),
        if(!widget.manual && humans==1)ClaySwitchTile(
          key:const Key('allow-peek'),contentPadding:EdgeInsets.zero,
          title:Text(msgText('config_library_041')),
          subtitle:Text(allowPeek
            ? msgText('setup_020')
            : msgText('setup_021')),
          value:allowPeek,onChanged:(value)=>setState(()=>allowPeek=value)),
        ],
      ]else Text(msgText('setup_022'),style:muted),
      if(count==2) ClaySwitchTile(contentPadding:EdgeInsets.zero,
        title:Text(msgText('config_library_045')),subtitle:Text(noDummy
          ?msgText('setup_023')
          :msgText('nearby_club_019')),
        value:noDummy,onChanged:(v)=>setState(()=>noDummy=v)),
      if(widget.manual&&count>=5)Text(msgText('setup_024'),style:muted),
      const Divider(height:24,color:Color(0x44609983)),
      Text(msgText('config_library_030'),style:header),const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:4,children:[
        for(final Data p in widget.presets)
          ChoiceChip(showCheckmark:false,
            avatar:Icon(rules['profile']==p['profile']?Icons.check_rounded:Icons.circle_outlined,
              size:rules['profile']==p['profile']?18:12,
              color:rules['profile']==p['profile']?green:const Color(0xff9bc7b9)),
            label:Text(profiles[p['profile']]!),selected:rules['profile']==p['profile'],
            labelStyle:choiceStyle(rules['profile']==p['profile']),
            onSelected:(_)=>_selectProfile(p)),
      ]),
      Padding(padding:const EdgeInsets.only(top:6,bottom:10),child:Text(switch(rules['profile']){
        'sochi'=>msgText('setup_025'),
        'peter'=>msgText('setup_026'),
        'rostov'=>msgText('setup_027'),
        'gdansk'=>msgText('setup_028'),
        'nk'=>msgText('setup_029'),
        _=>'',
      },style:muted)),
      if(club)Text(msgText('nearby_club_014'),style:muted)
      else Row(children:[Expanded(child:TextField(controller:target,keyboardType:TextInputType.number,
        onTapOutside:(_)=>FocusScope.of(context).unfocus(),
        onTap:()=>target.selection=TextSelection(baseOffset:0,extentOffset:target.text.length),
        decoration:InputDecoration(
          prefixIcon:const Icon(Icons.flag_outlined,color:brass),
          labelText:rules['profile']=='peter'?msgText('setup_030'):msgText('online_052'),
          filled:true,fillColor:const Color(0xff103f36),
          enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none),
          focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(14),
            borderSide:const BorderSide(color:brass))))),
        if(nearby)...[
          const SizedBox(width:8),
          ActionChip(label:Text(msgText('setup_031')),onPressed:(){
            FocusScope.of(context).unfocus();
            target.text='1';
          }),
        ],
      ]),
      if(rules['profile']=='peter')ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(msgText('config_library_047')),
        value:rules['hard'],onChanged:(v)=>setState((){
          rules['hard']=v;
          final preset=v?widget.variants['peterHard']:standard;
          prices.text=preset['progress'].join(', ');
          starts.text=preset['starts'].join(', ');
        })),
      const SizedBox(height:12),
      ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(msgText('nearby_club_025')),
        children:[
          TextField(controller:prices,decoration:InputDecoration(labelText:msgText('setup_032'))),
          TextField(controller:starts,decoration:InputDecoration(labelText:msgText('config_library_050'))),
          DropdownButtonFormField<int>(key:ValueKey('out-${rules['profile']}'),
            initialValue:rules['escape'],decoration:InputDecoration(labelText:msgText('config_library_051')),
            items:[for(final v in [0,2,3])DropdownMenuItem(value:v,child:Text(v==0?msgText('config_library_033'):msgText('config_library_052', [v])))],
            onChanged:(v)=>rules['escape']=v),
          DropdownButtonFormField<String>(key:ValueKey('zero-${rules['profile']}'),
            isExpanded:true,initialValue:rules['zero'],decoration:InputDecoration(labelText:msgText('config_library_053')),
            items:[DropdownMenuItem(value:'mountain',child:Text(msgText('config_library_054'))),
              DropdownMenuItem(value:'pool',child:Text(msgText('config_library_055'))),
              DropdownMenuItem(value:'none',child:Text(msgText('config_library_056')))],
            onChanged:(v)=>rules['zero']=v),
          for(final option in ruleOptions.entries)
            if(editableRule(option.key,rules['profile'],_mode))
              ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(option.value),
                value:rules[option.key],onChanged:(v)=>setState(()=>rules[option.key]=v)),
        ]),
      if(nearby)...[
        ClockOption(value:timed,onChanged:(v)=>setState(()=>timed=v)),
        ClaySwitchTile(key:const Key('club-fun'),contentPadding:EdgeInsets.zero,
          title:Text(msgText('config_library_041')),
          subtitle:Text(msgText('setup_033')),
          value:allowPeek,onChanged:(v)=>setState(()=>allowPeek=v)),
        if(widget.nearby!.editing)Text(msgText('setup_034'),style:muted),
      ],

    ])));

  Widget seatRow(int i)=>Row(children:[
    Expanded(child:i<humans?TextField(controller:names[i],maxLength:24,
      onChanged:count>humans?(_)=>setState((){}):null,
      onTap:widget.manual?(){
        if(names[i].text==msgText('nearby_021', [i+1])){
          names[i].selection=TextSelection(baseOffset:0,extentOffset:names[i].text.length);
        }
      }:null,
      onTapOutside:(_)=>FocusScope.of(context).unfocus(),
      decoration:InputDecoration(labelText:humans==1?msgText('setup_035'):msgText('config_library_035', [i+1]),counterText:'')):
      Text(_opponents[i-humans])),
    TextButton(onPressed:()=>setState(()=>dealer=i),
      child:Text(i==dealer?msgText('live_table_027'):msgText('setup_036'),style:TextStyle(color:i==dealer?brass:const Color(0xffc7e0d5)))),
  ]);
}
