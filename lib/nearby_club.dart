part of 'nearby.dart';

extension _Club on _NearbyState {
  String get _discoveryHint {
    if(_services.isNotEmpty)return msgText('nearby_club_001');
    if(_freshPhones.isNotEmpty)return msgText('nearby_club_002');
    if(scanning)return msgText('nearby_005');
    return devices.isEmpty?msgText('nearby_club_003'):
      msgText('nearby_club_004');
  }

  List<Widget> _candidates(){
    final other=devices.keys.where((p)=>!_services.contains(p) && !_freshPhones.contains(p));
    return [
      for(final peer in _services)_candidate(peer),
      for(final peer in _freshPhones)if(!_services.contains(peer))_candidate(peer),
      if(other.isNotEmpty)
        ExpansionTile(key:const Key('other-phones'),tilePadding:EdgeInsets.zero,
          title:Text(msgText('nearby_club_005')),
          subtitle:Text(msgText('nearby_club_006'),style:muted),
          children:[for(final peer in other)_candidate(peer)]),
    ];
  }

  Widget _candidate(String peer){
    final service=_services.contains(peer);
    return ListTile(
      key:ValueKey(peer),contentPadding:const EdgeInsets.symmetric(horizontal:6),
      leading:Icon(service?Icons.style_outlined:Icons.smartphone,color:service?brass:ivory),
      title:Text(devices[peer]!,maxLines:2,overflow:TextOverflow.ellipsis),
      subtitle:service?Text(msgText('nearby_club_007'),style:muted):
        _freshPhones.contains(peer)?Text(msgText('nearby_club_008'),style:muted):null,
      trailing:const Icon(Icons.chevron_right),onTap:()=>connect(peer));
  }

  Widget _section(String title, List<Widget> children)=>Container(
    width:double.infinity,
    margin:const EdgeInsets.only(top:14),
    padding:const EdgeInsets.fromLTRB(14,14,14,8),
    decoration:BoxDecoration(
      color:const Color(0xff103f36),
      borderRadius:BorderRadius.circular(20),
      border:Border.all(color:const Color(0x45438e7e))),
    child:Material(type:MaterialType.transparency,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(color:brass,fontSize:15,fontWeight:FontWeight.w700)),
      const SizedBox(height:6), ...children,
    ])));

  Future<void> _configure()async{
    if(working || gameId!=null || ModalRoute.of(context)?.isCurrent!=true)return;
    final editing=host;
    final result=await Navigator.push<Data>(context,MaterialPageRoute(
      builder:(_)=>Setup(presets:widget.presets,variants:widget.variants,manual:false,
        nearby:(seats:editing?_count:3,dealer:editing?_dealer:0,
          rules:editing?_rules:widget.presets.first as Data,
          timed:editing && timed,peek:editing && _fun,editing:editing,minimum:editing?joined.length+1:2))));
    if(!mounted || result==null || gameId!=null || working)return;
    if(editing && result['humans']<=joined.length){
      problem(msgText('nearby_club_009'));
      return;
    }
    final previous=editing?_stamp:null;
    _rules=result['rules'];
    _count=result['humans'];
    _dealer=result['dealer'];
    noDummy=_rules['no_dummy']==true;
    timed=result['timed'];
    _fun=result['peek'];
    if(!editing){
      start(_Role.host);
    }else if(previous!=_stamp){
      _updateRules();
    }
  }

  List<Widget> _summary(){
    final profile=_rules['profile'];
    final club=profile=='gdansk' || profile=='nk';
    final lead=[for(int i=1;i<=(_count==2?2:3);i++)(_dealer+i)%_count+1];
    final bonus=switch(_rules['zero']){
      'mountain'=>msgText('nearby_club_010'),'pool'=>msgText('nearby_club_011'),_=>msgText('nearby_club_012'),
    };
    return [
      Text(msgText('nearby_club_013', [profiles[profile], _count]),style:header),
      Text(club?msgText('nearby_club_014'):profile=='peter'
        ?msgText('nearby_club_015', [_rules['target']]):msgText('nearby_club_016', [_rules['target']]),style:muted),
      Text(msgText('nearby_club_017', [_dealer+1, lead.join(', ')]),style:muted),
      if(_count>3)Text(msgText('nearby_club_018'),style:muted),
      if(_count==2)Text(noDummy?msgText('config_library_045'):msgText('nearby_club_019'),style:muted),
      Text(timed?msgText('nearby_club_020'):msgText('nearby_club_021'),style:muted),
      Text(_fun?msgText('nearby_club_022'):msgText('nearby_club_023'),
        style:TextStyle(fontSize:16,fontWeight:FontWeight.bold,color:_fun?brass:ivory)),
      if(_fun)Text(msgText('nearby_club_024'),style:muted),
      ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(msgText('nearby_club_025')),
        expandedCrossAxisAlignment:CrossAxisAlignment.start,children:[
          if(profile=='peter')Text(_rules['hard']?msgText('config_library_047'):msgText('nearby_club_026')),
          Text(msgText('nearby_club_027', [_rules['progress'].join(', ')])),
          Text(msgText('nearby_club_028', [_rules['starts'].join(', ')])),
          Text(msgText('nearby_club_029', [_rules['escape']==0?msgText('nearby_club_030'):msgText('nearby_club_031', [_rules['escape']])])),
          Text(msgText('nearby_club_032', [bonus])),
          for(final option in ruleOptions.entries)
            if(option.key!='penalties' &&
                !(option.key=='whist_ten' && profile=='gdansk') &&
                !(option.key=='reveal_pass' && profile=='rostov'))
              Text('${option.value} · ${_rules[option.key]?msgText('nearby_club_033'):msgText('nearby_club_030')}',style:muted),
        ]),
    ];
  }

  List<Widget> _hostLobby(){
    if(gameId!=null){
      return [
        if(needsPublish)button(msgText('nearby_038'),Icons.refresh,working?null:retryPublish),
        if(listenerDown)button(msgText('nearby_039'),Icons.refresh,working?null:()=>start(role)),
      ];
    }
    final count=joined.length+1;
    return [
      _section(msgText('nearby_club_034'),[
        ..._summary(),
        TextButton.icon(onPressed:working?null:_configure,icon:const Icon(Icons.tune),
          label:Text(msgText('nearby_club_035'))),
      ]),
      if(joined.isNotEmpty)...[
        if(!_readyToDeal)Padding(padding:const EdgeInsets.only(top:12),child:Text(
          count<_count?msgText('nearby_club_036', [count, _count]):
          msgText('nearby_club_037'),style:muted)),
        button(msgText('nearby_club_038'),Icons.style_outlined,working||!_readyToDeal?null:startGame),
      ],
      _section(msgText('nearby_club_039', [count, _count]),[
        ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.star_rounded,color:brass),
          title:Text(msgText('nearby_club_040'))),
        for(final (i,peer) in joined.indexed)
          ListTile(contentPadding:EdgeInsets.zero,
            leading:Icon(_agreements.contains(peer)?Icons.check_circle_outline:Icons.phone_android,
                color:_agreements.contains(peer)?const Color(0xff97efd4):ivory),
            title:Text(msgText('nearby_club_041', [i+2, devices[peer]??msgText('nearby_001')]),maxLines:1,overflow:TextOverflow.ellipsis),
            subtitle:Text(_agreements.contains(peer)?msgText('nearby_club_042'):msgText('nearby_club_043')),
            trailing:IconButton(tooltip:msgText('nearby_club_044'),icon:const Icon(Icons.close),
              onPressed:working?null:()=>command('drop',{'peer':peer}))),
        if(count==1)Padding(padding:EdgeInsets.only(bottom:10),child:Text(
          msgText('nearby_club_045'),style:muted)),
      ]),
      if(count<_count && !working)
        TextButton.icon(icon:const Icon(Icons.visibility_outlined),
          label:Text(error==null?msgText('nearby_club_046'):msgText('nearby_club_047')),
          onPressed:joined.isEmpty?()=>start(role):()=>command('visible')),
    ];
  }
  Widget _guestRules(){
    final shown=_stamp;
    final challenge=_challenge;
    return _section(msgText('nearby_club_034'),[
    Text(msgText('nearby_club_048', [_place+1]),style:const TextStyle(color:ivory,fontWeight:FontWeight.w700)),
    ..._summary(),
    if(_agreed)
      ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.check_circle_outline,color:brass),
        title:Text(msgText('nearby_club_049')),subtitle:Text(msgText('nearby_club_050')))
    else SizedBox(width:double.infinity,child:button(msgText('nearby_club_051'),Icons.check_rounded,
      working||server==null?null:()=>_consent(shown,challenge))),
  ]);
  }

  Widget _sideActions(Data view){
    final game=view['game'];
    final mine=view['viewer']==game['actor'];
    final choices=coveredSeats(view);
    final ready=_enabled(view)&&(!mine || !timed || clock.running);
    if(_remoteHold)return const SizedBox.shrink();
    if(_target!=null)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(10,0,10,5),child:Center(
      child:mine? _choosing ? Wrap(alignment:WrapAlignment.center,children:[
        for(final s in choices) TextButton.icon(key:Key('look-$s'),
          onPressed:!ready?null:(){_choosing=false;_target=s;refresh();},
          icon:const Icon(Icons.style_outlined),label:Text(view['names'][s])),
        IconButton(tooltip:msgText('application_046'),onPressed:(){_choosing=false;refresh();},icon:const Icon(Icons.close)),
      ]):_banned||_used||choices.isEmpty
        ? Text(_banned?msgText('nearby_club_052'):_used?msgText('nearby_club_053'):msgText('nearby_club_054'),style:muted)
        : TextButton.icon(key:const Key('club-look'),onPressed:ready?(){
            if(choices.length==1){_target=choices.single;}else{_choosing=true;}
            refresh();
          }:null, icon:const Icon(Icons.visibility_outlined),label:Text(msgText('nearby_club_055')))
      : _reported ? Text(msgText('nearby_club_056'),style:muted)
      : OutlinedButton.icon(key:const Key('club-report'),
          style:OutlinedButton.styleFrom(foregroundColor:ivory,
            minimumSize:const Size(158,48),side:const BorderSide(color:brass)),
          onPressed:ready?()=>_request('report'):null,
          icon:const Icon(Icons.pan_tool_outlined,size:19),label:Text(msgText('nearby_club_057')))));
  }

  Widget _playing(Data view){
    final see=_fun && view['game']['phase']=='play';
    final live=LiveTable(state:see && _movement!=null?{...view,'_stir':_movement}:view,
      busy:working||paused||_remoteHold||needsPublish,send:move,dealIn:true,preferences:widget.preferences,
      clock:clock,mirror:!host,paused:paused || background || awaitingGuest || retryClock!=null,
      onDecisionReady:host || view['reserves']==null?null:signalReady);
    return Stack(fit:StackFit.expand,children:[
      Column(children:[
        Expanded(child:IgnorePointer(ignoring:_target!=null||_settling||_choosing,child:live)),
        if(see&&!paused&&!background)ValueListenableBuilder<int>(
          valueListenable:clock.tick,builder:(_,_,_)=>_sideActions(view)),
      ]),
      if(see && !paused && !background && _target!=null) NetworkCorner(
        key:ValueKey((revision,_target)), name:view['names'][_target],card:_privateCard,
        onLift:(){
          _touching=true;
          _request('lift',target:_target);
        },
        onReveal:(){
          if(!_touching || _opening)return;
          _opening=true;
          _request('unfold');
        },
        onClose:_finishTouch),
    ]);
  }
}
