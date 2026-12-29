part of 'nearby.dart';

// Rust omits false no_dummy. Keep the same shape on the phone and ignore
// map insertion order when comparing an offer to a seat projection.
String _rulesKey(Data rules)=>jsonEncode({
  for(final key in rules.keys.toList()..sort())key:rules[key],
});

bool validNearbyRules(Data rules,Data standard,int count){
  final profile=standard['profile'];
  bool steps(String key,int min,int max){
    final list=rules[key];
    return list is List && list.isNotEmpty && list.length<=12 &&
      list.every((v)=>v is int && v>=min && v<=max);
  }
  if(count<2 || count>6 || !profiles.containsKey(profile) || rules['profile']!=profile ||
      rules['target'] is! int || rules['target']<1 || rules['target']>100 ||
      rules['escape'] is! int || !const [0,2,3].contains(rules['escape']) ||
      !const ['mountain','pool','none'].contains(rules['zero']) ||
      !steps('progress',1,100) || !steps('starts',6,10) ||
      !standard.keys.every(rules.containsKey) ||
      rules.keys.any((k)=>k!='no_dummy' && !standard.containsKey(k)) ||
      rules.containsKey('no_dummy') && (count!=2 || rules['no_dummy']!=true) ||
      ![...ruleOptions.keys,'hard'].every((k)=>rules[k] is bool)){
    return false;
  }
  for(final key in standard.keys){
    if(const ['progress','starts','escape','zero'].contains(key))continue;
    if(key=='target' && profile!='gdansk' && profile!='nk')continue;
    if(key=='hard' && profile=='peter')continue;
    if(ruleOptions.containsKey(key) && key!='penalties' &&
        !(key=='reveal_pass' && profile=='rostov') &&
        !(key=='whist_ten' && profile=='gdansk')){
      continue;
    }
    if(rules[key]!=standard[key])return false;
  }
  return true;
}

extension _SideGame on _NearbyState {
  Object get _stamp=>(server,room,_rulesId,_rulesKey(_rules),_dealer,_count,_place,timed,_fun,noDummy);
  void _consent(Object shown,String? challenge){
    if(!connected || server==null || _stamp!=shown || _challenge!=challenge || _agreed || state!=null)return;
    _consentTo=shown;
    _confirmOffer();
  }
  void _confirmOffer(){
    final challenge=_challenge;
    unawaited(send(server!,{
      'type':challenge==null?'consent':'resume','key':_rulesId,'room':room,
      if(challenge!=null)...{'challenge':challenge,'seat':_place},
    }));
  }
  void _finishTouch(){
    if(_touching)_request('release');
    _target=null; _touching=false; _opening=false; _privateCard=null; _choosing=false;
    refresh();
  }
  void _announce(String text){
    if(!mounted)return;
    final bar=ScaffoldMessenger.of(context);
    bar.clearSnackBars();
    bar.showSnackBar(SnackBar(content:Text(text),duration:const Duration(seconds:2)));
  }

  void _cancelCorner(){
    _watchTimer?.cancel();
    _watch.clearAttempt();
    _target=null;
    _privateCard=null;
    _touching=false;
    _choosing=false;
    _opening=false;
    _movement=null;
    _settling=false;
  }

  Future<void> _offer(String peer,{String? challenge})=>send(peer,{
    'type':'rules','room':room,'key':_rulesId,'count':_count,
    'seat':seats[peer]??joined.toList().indexOf(peer)+1,
    'rules':_rules,'dealer':_dealer,'timed':timed,'peek':_fun,
    'accepted':_agreements.contains(peer),'challenge':?challenge,
  });
  void _updateRules({bool reset=true}){
    if(!host || gameId!=null)return;
    status=joined.length+1==_count?msgText('nearby_wire_001'):msgText('nearby_008');
    if(reset){
      _rulesId=uniqueId();
      _agreements.clear();
      _agreed=false;
    }
    for(final peer in joined){
      unawaited(_offer(peer));
    }
    refresh();
  }

  bool get _readyToDeal=>gameId==null && revision==0 && !needsPublish &&
      !listenerDown && joined.isNotEmpty && joined.length+1==_count &&
      _agreements.containsAll(joined);
  void _remoteRules(Data f) {
    final rules=f['rules'];
    final challenge=f['challenge'];
    if(gameId!=null||!welcomed||room==null||f['room']!=room||
      (challenge!=null && (f['accepted']!=true || challenge is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(challenge))) ||
      !_smallText(f['key'],40)||f['key'].isEmpty||rules is! Data ||
      f['count'] is! int || f['count']<2 || f['count']>6 ||
      f['dealer'] is! int || f['dealer']<0 || f['dealer']>=f['count'] ||
      f['seat'] is! int || f['seat']<1 || f['seat']>=f['count'] ||
      !['peek','timed','accepted'].every((k)=> f[k] is bool) ||
      !widget.presets.any((p)=>validNearbyRules(rules,p,f['count']))){
      throw const FormatException();
    }
    final dummy=rules['no_dummy']==true;
    final stamp=(server,room,f['key'],_rulesKey(rules),f['dealer'],f['count'],f['seat'],f['timed'],f['peek'],dummy);
    _challenge=challenge;
    if(state!=null){
      if(stamp!=_consentTo || !f['accepted'])throw const FormatException();
      if(challenge!=null)_confirmOffer();
      return;
    }
    final changed=_consentTo!=null && _consentTo!=stamp;
    _rulesId=f['key'];
    timeout?.cancel();
    connected=true;
    working=false;
    error=null;
    _fun=f['peek'];
    timed=f['timed'];
    noDummy=dummy;
    _count=f['count'];
    _place=f['seat'];
    _dealer=f['dealer'];
    _rules=rules;
    if(_stamp!=_consentTo)_consentTo=null;
    _agreed=_consentTo==_stamp && f['accepted']==true;
    if(_agreed && challenge!=null)_confirmOffer();
    final changedNotice=msgText('nearby_wire_002');
    status=changed || (!_agreed && status==changedNotice)?changedNotice:
      challenge!=null && !_agreed?msgText('nearby_wire_003'):'';
  }

  bool _enabled(Data view)=>_fun && view['game']?['phase']=='play' &&
      !paused && !_remoteHold && !working && !background && !needsPublish && retryClock==null;
  void _readSnapshot(Data data,{String? event,int? caught}){
    if(data['serial']<_serial)return;
    _serial=data['serial'];
    _used=data['used'];
    _banned=data['banned'];
    _reported=data['reported'];
    _settling=data['settling'];
    _movement=data['moving'];
    if(_banned || (_used && _movement==null)){
      _target=null;
      _privateCard=null;
      _touching=false;
      _opening=false;
    }
    if(event=='caught' && caught!=null){
      _announce(caught==state?['viewer']?msgText('nearby_wire_004'):
        msgText('nearby_wire_005', [caught+1]));
    }
    if(event=='miss')_announce(msgText('nearby_wire_006'));
    if(event=='denied'){
      _target=null; _opening=false; _privateCard=null; _touching=false;
      _announce(msgText('nearby_wire_007'));
    }
  }

  void _sendPresence(){
    if(!host || state==null)return;
    for(final peer in joined.where(seats.containsKey)){
      unawaited(send(peer,{'type':'presence','room':room,'rev':revision,'hold':paused||background}));
    }
  }

  void _notifySeats({int? only,String? event,int? caught}){
    if(!host||!_fun||state==null)return;
    for(final entry in {null:0,...seats}.entries){
      final peer=entry.key;
      if(only!=null && only!=entry.value)continue;
      final data=_watch.forSeat(entry.value);
      if(peer==null){
        _readSnapshot(data,event:event,caught:caught);
      }else if(joined.contains(peer)){
        unawaited(send(peer,{'type':'watch','rev':revision,'room':room,'data':data,'hold':paused||background,
          'event':?event,'caught':?caught}));
      }
    }
    refresh();
  }

  void _abortGesture(){
    if(host){
      _cancelCorner();
      if(_fun && state!=null)_notifySeats();
    }else{
      if(_touching && connected)_request('release');
      _cancelCorner();
    }
  }

  void _request(String command,{int? target}){
    final frame=<String,dynamic>{'type':command,'rev':revision,'room':room,
      'target':?target};
    if(host){
      unawaited(_onGesture(null,0,frame));
    }else if(server!=null && connected){
      unawaited(send(server!,frame));
    }
  }

  void _releaseGesture(int seat){
    if(!_watch.release(seat,_ticks.elapsedMicroseconds))return;
    _notifySeats();
    _watchTimer?.cancel();
    // The host serialises moves with the grace window, even if a tap and
    // release arrive in the same frame.
    _watchTimer=Timer(const Duration(milliseconds:501),(){
      if(!mounted)return;
      _watch.clearAttempt();
      _notifySeats();
      _resumeExpiry();
    });
  }

  void _resumeExpiry(){
    if(_expiryAfterWatch!=revision || !mounted || working || paused || background || _watch.active)return;
    _expiryAfterWatch=null;
    unawaited(apply({'op':'timeout'}));
  }

  Future<void> _onGesture(String? peer,int seat,Data frame)async{
    final view=state;
    if(view==null||frame['rev'] is! int||frame['rev']!=revision||
        frame['room']!=room ||
        frame.length!=(frame['type']=='lift'?4:3)){return;}
    final closing=_watch.active && (frame['type']=='report'||frame['type']=='release');
    if(!_enabled(view) || (timed && !closing && (!clock.running||clock.expired))){
      if(frame['type']=='lift' && _watch.actor!=seat)_notifySeats(only:seat,event:'denied');
      return;
    }
    final now=_ticks.elapsedMicroseconds;
    switch(frame['type']){
      case 'report':
        final who=_watch.actor;
        final hit=_watch.accuse(view,seat,now);
        if(hit==true){
          _watchTimer?.cancel();
          _notifySeats(event:'caught',caught:who);
          _resumeExpiry();
        }else if(hit==false){
          _notifySeats(only:seat,event:'miss');
        }
      case 'lift':
        if(frame['target'] is! int || !_visibleHands.contains(frame['target']) ||
            !_watch.begin(view,seat,frame['target'])){
          if(_watch.actor!=seat)_notifySeats(only:seat,event:'denied');
          return;
        }
        _notifySeats();
        _watchTimer?.cancel();
        _watchTimer=Timer(const Duration(seconds:6),()=>_releaseGesture(seat));
      case 'release':
        _releaseGesture(seat);
      case 'unfold':
        if(!_watch.lifting||_watch.actor!=seat||_watch.revealed)return;
        final expected=revision;
        final target=_watch.target;
        try{
          final projection=await widget.engine.call({'op':'table','game':gameId,'seat':target});
          if(!mounted||revision!=expected||projection['rev']!=expected||working||paused||
              (timed && clock.expired)||_watch.target!=target||
              (peer!=null && (!joined.contains(peer)||seats[peer]!=seat))){return;}
          final id=_watch.draw(seat,projection['state']);
          if(id==null)return;
          if(peer==null){
            if(_touching && _target==target){_privateCard=id;refresh();}
          }else{
            await send(peer,{'type':'face','rev':expected,'room':room,'card':id,'target':target});
          }
        }catch(e){
          if(!mounted||expected!=revision)return;
          widget.engine.log.write('nearby.corner.error',error:e);
          _releaseGesture(seat);
          _notifySeats(only:seat,event:'denied');
        }
    }
  }

  void _remoteGesture(Data f){
    final view=state;
    if(view==null||!_fun||!connected||view['game']?['phase']!='play'||
        f['room']!=room||f['rev'] is! int||f['rev']!=revision){return;}
    if(f['type']=='face'){
      if(!background && _touching && _opening && !_banned && view['viewer']==view['game']['actor'] &&
          _target!=null && _target==f['target'] && _movement==_target &&
          f['card'] is int && f['card']>=0 && f['card']<32){_privateCard=f['card'];}
    }else if(validWatch(f['data'],view)){
      final caught=f['caught'];
      if(caught!=null && (caught is! int || caught!=view['game']['actor']))return;
      _remoteHold=f['hold']==true;
      if(_remoteHold)_cancelCorner();
      _readSnapshot(f['data'],event:f['event'] as String?,caught:caught);
    }
  }
}
