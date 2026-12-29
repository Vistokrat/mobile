import 'l10n/catalog.dart';
import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'platform/nearby_radio.dart';
import 'deck.dart';
import 'engine.dart';
import 'live_table.dart';
import 'table_preferences.dart';
import 'table_audio.dart';
import 'reference.dart';
import 'scores.dart';
import 'setup.dart';
import 'trick_total.dart';
import 'decision_clock.dart';
import 'nearby_watch.dart';

part 'nearby_wire.dart';
part 'nearby_club.dart';
part 'nearby_completion.dart';

// Version 3 binds consent to the complete convention, dealer and seat limit.
const _clubVersion=3;
enum _Role { choose, host, guest }

// Clock checkpoints can be retried after a lost acknowledgement. The engine
// must see the same request ID on every attempt, including the first one.
Data prepareClockSave(Data action) {
  if (action['op'] != 'clock_save' || action.containsKey('token')) return action;
  final id = uniqueId();
  return {...action, 'token': id};
}

bool _acceptsId(Data turn,String id){
  final actions=turn['actions'] as List;
  if(!id.startsWith('discard:'))return actions.any((a)=>a['id']==id);
  if(turn['phase']!='discard'||turn['hand'] is! List||turn['hand'].length!=12)return false;
  final pair=RegExp(r'^discard:(0|[1-9]|[12][0-9]|3[01]):(0|[1-9]|[12][0-9]|3[01])$').firstMatch(id);
  return pair!=null && pair[1]!=pair[2] &&
    [pair[1],pair[2]].every((s)=>actions.any((a)=>a['card']==int.parse(s!)));
}

// Only an action ID is accepted from a guest. Seat, game and revision are host-owned.
bool acceptsMove(Data frame, int seat, int revision, Data? turn) =>
    frame['type']=='move' && frame['rev'] is int && frame['rev']==revision &&
    turn!=null && turn['actor']==seat && frame['id'] is String &&
    _acceptsId(turn,frame['id']);

bool validGuestMove(Data frame, String? room, int seat, int revision, Data? turn) =>
    room!=null && frame['room']==room && frame.length==4 &&
    acceptsMove(frame,seat,revision,turn);

// A nearby game cannot edit finished deals or add a new player after dealing.
// Each connection is ordered and play pauses if it drops. Keep the last deal
// for a recovering guest; never replace the guest's earlier accepted results.
Data nearbySnapshot(Data view, int seat,{int? accepted}) {
  final frame=peerView(view,seat);
  final history=frame['history'] as List;
  if(history.length>1){
    final last=history.length-1;
    final start=accepted==null?last:accepted.clamp(0,last);
    frame['historyFrom']=start;
    frame['history']=history.sublist(start);
  }
  return frame;
}

void restoreNearbyHistory(Data view, Data? previous) {
  final start=view.remove('historyFrom')??0;
  final rows=view['history'];
  final prior=previous?['history'] as List? ?? const [];
  if(start is! int || start<0 || start>prior.length || rows is! List ||
      start+rows.length<prior.length){
    throw const FormatException();
  }
  for(int i=start;i<prior.length;i++){
    if(jsonEncode(rows[i-start])!=jsonEncode(prior[i]))throw const FormatException();
  }
  if(start>0)view['history']=[...prior.take(start),...rows];
}

// Match Rust Ledger::new. Never seed the audit with a ledger from the wire.
Data _initialCheckpoint(({int dealer,int seats}) approved){
  final n=approved.seats;
  if(n<2 || n>6 || approved.dealer<0 || approved.dealer>=n){
    throw const FormatException();
  }
  return {
    'dealer':approved.dealer,
    'ledger':{
      'stage':0,'pool':List.filled(n,0),'mountain':List.filled(n,0),
      'whists':List.generate(n,(_)=>List.filled(n,0)),'bombs':List.filled(n,1),
    },
  };
}

Future<void> auditTable(Engine engine, Data view,{Data? previous,
    ({int dealer,int seats})? approved}) async {
  // A zero balance alone cannot authenticate the direction of a posting.
  // Keep the bridge's 64 KiB limit even for long games. Only a response
  // from our own engine can supply the next checkpoint.
  final history=view['history'] as List;
  final accepted=previous?['history'].length as int? ?? 0;
  Data? checkpoint;
  if(previous!=null){
    checkpoint={'ledger':previous['ledger'],'dealer':previous['dealer'],'deals':accepted};
  }else if(approved!=null){
    checkpoint=_initialCheckpoint(approved);
  }
  for(int start=accepted;;start+=64){
    final more=start+64<history.length;
    final result=await engine.call({'op':'audit_table','rules':view['rules'],
      if (!more && view.containsKey('close_agreement')) ...{
        'close_agreement':view['close_agreement'],'humans':view['humans'],
        'deal':view['deal'],'game':view['game'],
      },
      'ledger':view['ledger'],'balances':view['balances'],'dealer':view['dealer'],'closed':view['closed'],
      'rounds':[for(final entry in history.skip(start).take(64))
        {'dealer':entry['dealer'],'result':entry['result']}],
      'more':more, 'checkpoint':?checkpoint});
    final size=more?64:history.length-start;
    if(size>0){
      final notes=result['notes'];
      if(notes is! List || notes.length!=size)throw const FormatException();
      for(int i=0;i<size;i++){
        if(jsonEncode(notes[i])!=jsonEncode(history[start+i]['notes'])){
          throw const FormatException();
        }
      }
    }
    if(!more){
      if(result['audited']!=true)throw const FormatException();
      return;
    }
    if(result['checkpoint'] is! Data)throw const FormatException();
    checkpoint=result['checkpoint'] as Data;
  }
}

// Only fields consumed by the public table and score sheet can cross the link.
Data peerView(Data view, int seat) {
  if(view['viewer']!=seat || view.containsKey('solo_hand') || seat<1){
    throw const FormatException();
  }
  final game=view['game'] as Data?;
  if(game!=null && game['actor']!=seat && game['actions'].isNotEmpty){
    throw const FormatException();
  }
  return {
    for(final key in const ['viewer','names','mode','humans','dealer','active','deal','rules',
      'closed','close_agreement','balances','ledger','audited','history','segments','final_trick','reserves','elapsed_ms'])
      if(view.containsKey(key))key:view[key],
    'game':game==null?null:{
      for(final key in const ['phase','title','actor','playing','actions','hand','tricks','table',
        'last','last_winner','open','kitty','trump','contract','declarer','bids','whist','lead'])
        key:game[key],
      if((game['phase']=='claim'||game['phase']=='vote') && game['proposed']!=null)
        'proposed':game['proposed'],
    },
  };
}

bool _smallText(dynamic value, int limit) =>
    value is String && value.length <= limit && !_unsafeText.hasMatch(value);

final _unsafeText=RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]');

String displayDeviceName(String? raw) {
  final name=(raw??'').replaceAll(_unsafeText,' ').trim();
  return name.isEmpty?msgText('nearby_001'):String.fromCharCodes(name.runes.take(48));
}

bool validTable(Data view) {
  if(view['names'] is! List || view['ledger'] is! Data || view['rules'] is! Data ||
      view['mode']!='digital' || view['audited']!=true || view['closed'] is! bool ||
      view['humans'] is! int || view['deal'] is! int || view['deal']<1 ||
      view.containsKey('solo_hand') || view['segments'] is! List || view['segments'].isNotEmpty) {
    return false;
  }
  final names=view['names'] as List;
  final n=names.length;
  bool seat(dynamic i)=>i is int&&i>=0&&i<n;
  bool card(dynamic c)=>c is int&&c>=0&&c<32;
  bool cards(dynamic values)=>values is List&&values.length<=12&&values.every(card)&&
      values.toSet().length==values.length;
  bool vector(dynamic row)=>row is List&&row.length==n&&row.every((v)=>v is int);
  if(view.containsKey('reserves') || view.containsKey('elapsed_ms')){
    final budget=view['reserves'],spent=view['elapsed_ms'];
    if(!vector(budget) || !(budget as List).every((v)=>v>=0 && v<=initialReserveMs) ||
        spent is! int || spent<0 || spent>initialReserveMs+graceMs){return false;}
  }
  bool tricks(dynamic row)=>vector(row)&&row.every((v)=>v>=0&&v<=10)&&
      trickTotal((row as List).cast<int>())<=10;
  bool seats(dynamic values)=>values is List&&values.length<=n&&values.every(seat);
  bool tableSeat(dynamic i)=>seat(i)||i is int&&i==n;
  bool plays(dynamic values,{bool last=false}){
    if(values is! List||values.length>4)return false;
    final seenCards=<int>{}, seenSeats=<int>{};
    for(final p in values){
      if(p is! Data||!card(p['card'])||!tableSeat(p['seat'])||
          !seenCards.add(p['card'])||!seenSeats.add(p['seat'])){
        return false;
      }
    }
    // On all-pass, the indicator precedes the three player cards.
    return values.length<=3 || (last&&n>=3&&view['rules']['reveal_pass']==true&&
        values.first['seat']==(n==3?n:view['dealer'])&&seenSeats.containsAll(view['active'].cast<int>()));
  }
  bool notes(dynamic values)=>values is List&&values.length<=256&&
      values.every((p)=>p is Data&&seat(p['seat'])&&_smallText(p['label'],512));
  bool row(dynamic item){
    if(item is! Data||!seat(item['dealer'])||item['result'] is! Data||
        item['notes'] is! List||item['notes'].length>128||
        !(item['notes'] as List).every((s)=>_smallText(s,1024))||!notes(item['actions'])){
      return false;
    }
    final r=item['result'] as Data;
    return const {'play','misere','pass','redeal'}.contains(r['kind'])&&
        r['level'] is int&&r['suit'] is int&&r['suit']>=0&&r['suit']<=4&&
        (r['kind']=='redeal'||tricks(r['tricks']))&&seats(r['whist'])&&
        (r['kind']=='pass'||r['kind']=='redeal'||seat(r['declarer']));
  }
  final ledger=view['ledger'] as Data;
  final active=view['active'];
  final rules=view['rules'] as Data;
  if(n<2||n>6||!names.every((s)=>_smallText(s,48))||!seat(view['viewer'])||
      !profiles.containsKey(rules['profile'])||rules['target'] is! int||
      rules['target']<1||rules['target']>100||
      ledger['stage'] is! int||ledger['stage']<0||
      ['gentle','half','whist_ten','stalingrad'].any((k)=>rules[k] is! bool)||
      ['progress','starts'].any((k)=>rules[k] is! List||rules[k].isEmpty||
        rules[k].length>12||!(rules[k] as List).every((v)=>v is int))||
      view['history'] is! List||view['deal']!=view['history'].length+1||!(view['history'] as List).every(row)||
      !seat(view['dealer'])||active is! List||active.length!=(n==2?2:3)||
      active.toSet().length!=active.length||!active.every(seat)||view['humans']!=n||
      !vector(view['balances'])||!vector(ledger['pool'])||!vector(ledger['mountain'])||
      ledger['whists'] is! List||(ledger['whists'] as List).length!=n||!(ledger['whists'] as List).every(vector)){
    return false;
  }
  for(int i=0;i<active.length;i++){
    if(active[i]!=(view['dealer']+1+i)%n)return false;
  }
  final turn=view['game'];
  final end = view['final_trick'];
  if (end != null) {
    if (turn != null || end is! Data || !seat(end['winner'])) {
      return false;
    }
    final plays=end['cards'];
    if (plays is! List || plays.length < (n == 2 ? 2 : 3) || plays.length > 3) {
      return false;
    }
    final seenCards=<int>{}, seenSeats=<int>{};
    for (final p in plays) {
      if (p is! Data || !card(p['card']) || p['seat'] is! int ||
          !(seat(p['seat']) || n == 2 && p['seat'] == 2) ||
          !seenCards.add(p['card']) || !seenSeats.add(p['seat'])) {
        return false;
      }
    }
  }
  if(turn==null)return true;
  if(turn is! Data||!seat(turn['actor'])||!cards(turn['hand'])||!cards(turn['kitty'])||
      turn['kitty'].length>2||!tricks(turn['tricks'])||
      !const {'bid','kitty','discard','order','ten','whist','half','dealer','style','invite',
        'share','play','claim','vote'}.contains(turn['phase'])||
      !_smallText(turn['title'],256)||!_smallText(turn['contract'],128)||
      !seats(turn['whist'])||!notes(turn['bids'])||
      !plays(turn['table'])||!plays(turn['last'],last:true)||
      !tableSeat(turn['playing'])||(turn['declarer']!=null&&!seat(turn['declarer']))||
      (turn['trump']!=null && (turn['trump'] is! int || turn['trump']<0 || turn['trump']>3))||
      turn['open'] is! List||turn['open'].length>3||
      turn['actions'] is! List||turn['actions'].length>128||
      (turn['actor']!=view['viewer']&&turn['actions'].isNotEmpty)||
      (turn['last_winner']!=null && !seat(turn['last_winner']))||
      (turn['lead']!=null && (turn['lead'] is! int||!const [0,1,2,3].contains(turn['lead'])))){
    return false;
  }
  // Older hosts send the proposal only as a text title.
  final proposal=turn['proposed'];
  if(proposal!=null){
    if(turn['phase']!='claim'&&turn['phase']!='vote'){
      if(proposal is! List || proposal.isNotEmpty)return false;
    }else{
      if(!tricks(proposal))return false;
      final total=trickTotal((proposal as List).cast<int>());
      if((turn['phase']=='vote')!=(total==10))return false;
      for(int i=0;i<n;i++){
        // A sitting dealer can already have an indicator trick on all-pass.
        if(proposal[i]<turn['tricks'][i]||(!active.contains(i)&&proposal[i]!=turn['tricks'][i]))return false;
      }
    }
  }
  final ids=<String>{};
  for(final a in turn['actions']){
    if(a is! Data||!_smallText(a['id'],128)||!ids.add(a['id'])||
        !_smallText(a['label'],256)||(a['card']!=null&&!card(a['card']))){
      return false;
    }
  }
  for(final reveal in turn['open']){
    if(reveal is! Data||!cards(reveal['cards'])||reveal['seat'] is! int||
        (!seat(reveal['seat'])&&!(n==2&&reveal['seat']==2))){
      return false;
    }
  }
  return true;
}

Data nearbyRules(Data preset,Data variants,int count,bool noDummy) => {
  for(final entry in preset.entries)if(entry.key!='no_dummy')entry.key:entry.value,
  if(count==2 && noDummy)'no_dummy':true,
  if(count==4 && const ['nk','gdansk'].contains(preset['profile']))
    'progress':variants['clubFourProgress'],
};

class _PairOfCards extends StatelessWidget{
  const _PairOfCards();
  @override
  Widget build(BuildContext context)=>ExcludeSemantics(child:Row(
    mainAxisSize:MainAxisSize.min,children:[
      Transform.rotate(angle:-.18,child:const CardModel((rank:Rank.ace,suit:Suit.spade),width:63,tilt:0)),
      const SizedBox(width:8),
      Transform.rotate(angle:.18,child:const CardModel((rank:Rank.king,suit:Suit.heart),width:63,tilt:0)),
    ]));
}

class Nearby extends StatefulWidget {
  const Nearby({super.key,required this.engine,required this.presets,required this.variants,this.owner='main',this.preferences=const TablePreferences(),this.radio});
  final NearbyRadio? radio;
  final String owner;
  final TablePreferences preferences;
  final Data variants;
  final Engine engine;
  final List presets;
  @override
  State<Nearby> createState()=>_NearbyState();
}

class _NearbyState extends State<Nearby> with WidgetsBindingObserver {
  late final NearbyRadio _radio=widget.radio??defaultNearbyRadio;
  final _watch=TableWatch();
  final _visibleHands=<int>{};
  final _endVote=ClubBallot();
  String? _acceptedEnd;
  String? _finalBallot;
  final _ticks=Stopwatch()..start();
  final _agreements=<String>{};
  final _resumeFrom=<String,int>{};
  // Remember which seats negotiated the rejoin handshake before the deal.
  final _rejoinPeers=<String>{};
  final _challenges=<String,String>{};
  String? _challenge;
  String _rulesId=uniqueId();
  Object? _consentTo;
  int _guestLink=0;
  final _pendingAudits=<(int,int)>{};
  int _count=0,_serial=0,_place=0,_dealer=0;
  bool _fun=false,_agreed=false;
  bool _used=false,_banned=false,_reported=false,_choosing=false;
  bool _touching=false,_opening=false,_settling=false;
  int? _target,_movement,_privateCard;
  Timer? _watchTimer;
  bool _remoteHold=false;
  int? _expiryAfterWatch;
  _Role role=_Role.choose;
  final devices=<String,String>{};
  final _services=<String>{};
  final _freshPhones=<String>{};
  final joined=<String>{};
  final seats=<String,int>{};
  String? server,gameId,error,room;
  bool listenerDown=false, resync=false;
  String status='';
  bool scanning=false,working=false,connected=false;
  bool welcomed=false;
  bool timed=false;
  bool noDummy=true;
  bool background=false;
  int? readyRevision;
  Data? retryClock;
  Timer? readyRetry;
  bool needsPublish=false;
  bool get managing=>host && timed && state?['game']!=null;
  bool get awaitingGuest=>managing && state!['game']['actor']!=0 && readyRevision!=revision;
  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle){
    if(!managing && !background && !(_fun && state!=null))return;
    background=lifecycle!=AppLifecycleState.resumed;
    if(background){
      if(_fun)_abortGesture();
      if(host)_sendPresence();
      clock.pause();
      if(managing && lifecycle==AppLifecycleState.paused)unawaited(checkpoint());
    }else if(host){
      _sendPresence();
      if(_fun)_notifySeats();
      _resumeExpiry();
    }
    refresh();
  }

  Future<void> checkpoint({bool leave=false})async{
    if(working || !mounted)return;
    clock.pause();
    if(retryClock!=null){
      await apply(retryClock!);
    }else if(clock.boundTo(revision) && clock.expired){
      await apply({'op':'timeout'});
    }else if(clock.boundTo(revision) && clock.elapsed>(state?['elapsed_ms']??0)){
      await apply({'op':'clock_save','elapsed_ms':clock.elapsed});
    }
    if(leave && mounted && retryClock==null)Navigator.pop(context);
  }
  final clockPeers=<String>{};
  late final clock=DecisionClock(onExpire:(rev){
    if(host && mounted && !working && !paused && rev==revision){
      if(_watch.active){
        _expiryAfterWatch=rev;
        _releaseGesture(_watch.actor!);
      }else{
        unawaited(apply({'op':'timeout'}));
      }
    }
  },onSample:(rev,elapsed,running){
    if(!mounted || !host || revision!=rev || gameId==null)return;
    for(final peer in joined){
      if(seats.containsKey(peer) && clockPeers.contains(peer)){
        unawaited(send(peer,{'type':'clock','room':room,'rev':rev,
          'elapsed':elapsed,'running':running}));
      }
    }
  });
  int revision=0;
  late Data _rules=widget.presets.first;
  Data? state,authority;
  Timer? timeout;
  Timer? finishTimer;
  Data? previousTable;

  List<int>? _delta;
  void receiveView(Data next) {
    _endVote.clear();
    if(state?['game']!=null && next['game']==null &&
        (next['final_trick']==null || MediaQuery.disableAnimationsOf(context))){
      TableAudio.play(Cue.finish,widget.preferences.sound);
    }
    _delta=dealChange(state,next,_delta);
    if(next['game']==null)clock.reset();
    if (next['game'] != null) {
      finishTimer?.cancel();
      previousTable=null;
    } else if (next['final_trick'] != null && state?['game'] != null &&
        state?['game']['phase']=='play' && !MediaQuery.disableAnimationsOf(context)) {
      previousTable=state;
      finishTimer=Timer(widget.preferences.duration(trickDuration + const Duration(milliseconds:220)), () {
        if (mounted) {
          TableAudio.play(Cue.finish,widget.preferences.sound);
          setState(() => previousTable=null);
        }
      });
    }
    state=next;
  }

  bool get host=>role==_Role.host;
  bool get paused=>host ? listenerDown || seats.keys.any((id)=>!joined.contains(id)) : !connected;
  void refresh(){if(mounted)setState((){});}
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _radio.setListener(onRadio);
  }
  @override
  void dispose(){
    _watchTimer?.cancel();
    _ticks.stop();
    WidgetsBinding.instance.removeObserver(this);
    readyRetry?.cancel();
    clock.dispose();
    timeout?.cancel();
    finishTimer?.cancel();
    _radio.setListener(null);
    unawaited(command('stop'));
    super.dispose();
  }

  Future<void> command(String name,[Data? args])async{
    try{
      await _radio.command(name,args);
    }on NearbyRadioFailure catch(failure){
      problem(switch(failure){
        NearbyRadioFailure.failed=>msgText('nearby_002'),
        NearbyRadioFailure.unavailable=>msgText('nearby_003'),
      });
    }
  }
  void problem(String text){
    if(!mounted)return;
    timeout?.cancel();
    error=text;
    scanning=false;
    working=false;
    status='';
    refresh();
  }
  void start(_Role r){
    final rescan=role==_Role.guest && r==_Role.guest;
    _challenges.clear();
    _resumeFrom.clear();
    _challenge=null;
    role=r;
    if(gameId==null && state==null){
      _rejoinPeers.clear();
      _agreements.clear();_agreed=false;
      // The host may have committed the deal before the first view arrived.
      // Only a matching, acknowledged offer can reactivate the saved consent.
      if(!rescan)_consentTo=null;
      _place=0; _rulesId=uniqueId();
      if(!host){_fun=false;_count=0;}
    }
    if(gameId==null)room=host?uniqueId():null;
    scanning=!host;
    connected=false;
    server=null;
    error=null;
    joined.clear();
    devices.clear();
    _services.clear();
    _freshPhones.clear();
    status=host?msgText('nearby_004'):msgText('nearby_005');
    refresh();
    command(host?'host':'scan');
  }
  void connect(String peer){
    if(working)return;
    _guestLink++;
    if(state==null){
      _agreed=false;
      // A phone can host a new room before a deal. Only an active game
      // pins the handshake to the previous room; consent still pins both.
      room=null;
    }
    welcomed=false;
    scanning=false;
    working=true;
    error=null;
    server=peer;
    status=msgText('nearby_006');
    refresh();
    command('connect',{'peer':peer});
  }
  void _revokeGuestLink(){
    _endVote.clear();
    // Both successful and failed audits from this link are now stale.
    _guestLink++;
    _challenge=null;
    welcomed=false;
    connected=false;
    _services.remove(server);
    _cancelCorner();
    clock.reset();
    readyRetry?.cancel();
  }
  Future<void> send(String peer,Data frame) => command('send',{'peer':peer,'data':jsonEncode(frame)});
  void signalReady(int rev){
    readyRetry?.cancel();
    if(!mounted || !connected || server==null || rev!=revision || !clock.boundTo(rev) ||
        clock.running || working || state?['game']?['actor']!=state?['viewer']){
      return;
    }
    unawaited(send(server!,{'type':'ready','room':room,'rev':revision}));
    readyRetry=Timer(const Duration(seconds:2),()=>signalReady(rev));
  }
  Future<void> onRadio(Data event) async {
    if(!mounted)return;
    final peer=event['peer'] as String?;
    final name=displayDeviceName(event['name'] as String?);
    switch(event['kind']){
      case 'visibilityDenied':
        status=msgText('nearby_007');
      case 'hosting':
        listenerDown=false;
        error=null;
        status=msgText('nearby_008');
      case 'device':
        if(scanning && peer!=null){
          devices[peer]=name;
          if(event['fresh']=='phone'){
            _freshPhones.add(peer);
          }else{
            _freshPhones.remove(peer);
          }
          status=_discoveryHint;
        }
      case 'service':
        if(!host && !working && !connected && peer!=null && devices.containsKey(peer)){
          _services.add(peer);
          status=_discoveryHint;
        }
      case 'discoveryBusy':
        if(!working && _services.isEmpty && _freshPhones.isEmpty){
          status=msgText('nearby_009');
        }
      case 'noService':
        if(_services.remove(peer) && _services.isEmpty && !working && !connected){
          status=_discoveryHint;
        }
      case 'checking':
        if(!host && peer==server)status=msgText('nearby_010');
      case 'unverified':
        if(host){
          if(state==null)status=msgText('nearby_011');
        }else if(peer==server){
          _revokeGuestLink();
          problem(msgText('nearby_012'));
        }
      case 'scanDone':
        scanning=false;
        if(!host && !working && !connected)status=_discoveryHint;
      case 'connected':
        if(peer==null)return;
        if(host){
          if((gameId!=null||working)&&!seats.containsKey(peer)){
            await command('drop',{'peer':peer});
            return;
          }
          devices[peer]=name;
        }else if(server==peer){
          final link=_guestLink;
          status=msgText('nearby_013');
          await send(peer,{'type':'hello','version':1,'room':room,'clock':true,'club':_clubVersion,'rejoin':true,
            if(state!=null)'accepted':state!['history'].length});
          if(!mounted || link!=_guestLink)return;
          timeout?.cancel();
          timeout=Timer(const Duration(seconds:12),(){
            if(!connected && mounted && link==_guestLink){
              _revokeGuestLink();
              command('drop',{'peer':peer});
              problem(msgText('nearby_014'));
            }
          });
        }
      case 'lost':
        if(peer==null)return;
        if(host){
          final wasJoined=joined.remove(peer);
          if(wasJoined && _endVote.active)_cancelEnd();
          _resumeFrom.remove(peer);
          _challenges.remove(peer);
          if(gameId==null)_rejoinPeers.remove(peer);
          clockPeers.remove(peer);
          if(gameId==null && wasJoined){_agreements.remove(peer);_updateRules();}
          if(paused && wasJoined){
            if(_fun)_abortGesture();
            _sendPresence();
          }
          if(paused){
            clock.pause();
            if(seats[peer]==state?['game']?['actor'])readyRevision=null;
          }
          devices.remove(peer);
        }else if(peer==server){
          _revokeGuestLink();
          problem(msgText('nearby_015'));
        }
      case 'error':
        if(host){
          _endVote.clear();
          _cancelCorner();
          listenerDown=true;
          readyRevision=null;
          clock.pause();
          joined.clear();
          _challenges.clear();
          _resumeFrom.clear();
          devices.clear();
          error=gameTerm(event['message'] as String);
          status='';
        }else{
          _revokeGuestLink();
          problem(gameTerm(event['message'] as String));
        }
      case 'data':
        if(peer==null||(!host&&peer!=server))return;
        final link=_guestLink;
        try{
          final data=jsonDecode(event['data'] as String);
          if(data is! Data)throw const FormatException();
          if(host){
            await fromGuest(peer,data);
          }else if(peer==server){
            await fromHost(data);
            if(data['type']=='clock')return;
          }
        }catch(e){
          widget.engine.log.write('nearby.invalid',error:e);
          if(!host && link!=_guestLink)return;
          if(host && joined.contains(peer)){
            await send(peer,{'type':'wait'});
            return;
          }
          if(!host)_revokeGuestLink();
          await command('drop',{'peer':peer});
          if(!host)problem(msgText('nearby_016'));
        }
    }
    refresh();
  }

  Future<void> fromGuest(String peer,Data frame)async{
    if(!devices.containsKey(peer))return;
    if(frame['type']=='hello' && (joined.contains(peer)||_challenges.containsKey(peer)))return;
    if(frame['type']=='hello'&&frame['version'] is int&&frame['version']==1){
      final modern=frame['club'] is int && frame['club']==_clubVersion;
      if(!modern || joined.length+1>=_count || (gameId!=null && !_agreements.contains(peer))){
        if(!modern && gameId==null)status=msgText('nearby_017');
        await command('drop',{'peer':peer});
        return;
      }
      if((frame['room']!=null && frame['room']!=room) ||
          (_rejoinPeers.contains(peer) && frame['rejoin']!=true) ||
          ((gameId!=null||working)&&!seats.containsKey(peer))){
        await command('drop',{'peer':peer});
        return;
      }
      if(frame['clock']==true){
        clockPeers.add(peer);
      }else if(gameId!=null && timed){
        await command('drop',{'peer':peer});
        return;
      }else{
        clockPeers.remove(peer);
      }
      if(frame['rejoin']==true)_rejoinPeers.add(peer);
      if(gameId!=null){
        final count=frame['accepted']??0;
        if(count is! int || count<0 || count>(authority?['history']?.length??0)){
          await command('drop',{'peer':peer});
          return;
        }
        _resumeFrom[peer]=count;
        if(_rejoinPeers.contains(peer)){
          // Keep the seat paused and out of every publication until the guest
          // confirms this particular link, seat and rules.
          final challenge=uniqueId();
          _challenges[peer]=challenge;
          await send(peer,{'type':'welcome','version':1,'room':room,'club':_clubVersion});
          if(mounted && _challenges[peer]==challenge)await _offer(peer,challenge:challenge);
          return;
        }
      }
      joined.add(peer);
      await send(peer,{'type':'welcome','version':1,'room':room,'club':_clubVersion});
      if(gameId==null)_updateRules(reset:false);
      if(gameId!=null){
        await _resumeGuest(peer);
      }
      return;
    }
    final seat=seats[peer];
    if(_challenges.containsKey(peer)){
      final challenge=_challenges.remove(peer);
      if(gameId==null || seat==null || !_agreements.contains(peer) ||
          frame['type']!='resume' || frame.length!=5 || frame['challenge']!=challenge ||
          frame['room']!=room || frame['key']!=_rulesId ||
          frame['seat'] is! int || frame['seat']!=seat){
        await command('drop',{'peer':peer});
        return;
      }
      joined.add(peer);
      await _resumeGuest(peer);
      return;
    }
    if(!joined.contains(peer)){
      await command('drop',{'peer':peer});
      return;
    }
    if(gameId==null && frame['type']=='consent' && !working &&
       frame.length==3 && frame['room']==room && frame['key']==_rulesId){
      if(_agreements.add(peer))_updateRules(reset:false);
      return;
    }
    if(seat==null||gameId==null)return;
    if(frame['type']=='end_vote'){
      if(!working && !paused && !needsPublish && _canEnd){
        await _guestVote(frame,seat);
      }
      return;
    }
    if(const {'lift','unfold','release','report'}.contains(frame['type'])){
      if(_fun && _agreements.contains(peer))await _onGesture(peer,seat,frame);
      return;
    }
    if(frame['type']=='ready'){
      if(timed && frame.length==3 && frame['room']==room &&
        frame['rev'] is int && frame['rev']==revision &&
        authority?['game']?['actor']==seat && clockPeers.contains(peer)){
        readyRevision=revision;
      }
      return;
    }
    final g=authority?['game'];
    if(working||paused||background||needsPublish||_watch.active||(timed && !clock.running)||
      !validGuestMove(frame,room,seat,revision,g) ||
      (g['phase']=='discard'&&g['hand'].length==12&&!(frame['id'] as String).startsWith('discard:'))){
      await send(peer,{'type':'wait'});
      return;
    }
    await apply({'op':'act','id':frame['id']});
  }

  Future<void> _resumeGuest(String peer)async{
    await _offer(peer);
    if(working){resync=true;}else{
      await publish();
      _sendPresence();
      if(_fun){_notifySeats();_resumeExpiry();}
    }
  }

  Future<void> fromHost(Data frame)async{
    if(frame['type']!='welcome'&&!welcomed)throw const FormatException();
    switch(frame['type']){
      case 'end_proposal':
      case 'end_cancel':
      case 'end_ack':
        _receiveProposal(frame);
      case 'rules':
        _remoteRules(frame);
      case 'presence':
        if(connected && state!=null && frame['room']==room && frame['rev'] is int &&
            frame['rev']==revision && frame['hold'] is bool){
          _remoteHold=frame['hold'];
          if(_remoteHold)_cancelCorner();
        }
      case 'watch':
      case 'face':
        _remoteGesture(frame);
      case 'clock':
        if(!connected || frame['room']!=room || frame['rev'] is! int || frame['rev']!=revision ||
            frame['elapsed'] is! int || frame['running'] is! bool || state?['reserves']==null){return;}
        clock.receive(revision,frame['elapsed'],frame['running']);
        if(clock.running)readyRetry?.cancel();
        return;
      case 'welcome':
        if(welcomed||frame['club'] is! int||frame['club']!=_clubVersion||frame['version'] is! int||frame['version']!=1 || frame['room'] is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(frame['room']) || (room!=null&&room!=frame['room'])){
          throw const FormatException();
        }
        welcomed=true;
        room=frame['room'];
        if(state==null)status=msgText('nearby_018');
      case 'wait':
        problem(msgText('nearby_019'));
      case 'state':
        if(room==null||frame['room']!=room||frame['rev'] is! int||frame['rev']<=0||
            frame['rev']<revision||(frame['rev']==revision&&connected)){
          return;
        }
        final view=frame['state'] as Data;
        restoreNearbyHistory(view,state);
        _checkClosure(frame,view);
        final seat=view['viewer'] as int;
        if(seat<1||(state!=null && seat!=state!['viewer'])||!validTable(view)){
          throw const FormatException();
        }
        final history=view['history'] as List;
        if(_challenge!=null || !_agreed || _consentTo!=_stamp || _place!=seat ||
           _dealer!=(history.isEmpty?view['dealer']:history.first['dealer']) ||
           _rulesKey(_rules)!=_rulesKey(view['rules']) ||
           _count!=view['humans'] || timed!=(view['reserves']!=null) ||
           (_count==2 && noDummy!=(view['rules']['no_dummy']==true)) ||
           (_fun ? !validWatch(frame['watch'],view) : frame.containsKey('watch')) ||
           (state!=null && view['deal']<state!['deal'])) {
          throw const FormatException();
        }
        final approved=_consentTo;
        final request=(_guestLink,frame['rev'] as int);
        if(!_pendingAudits.add(request))return;
        try{
          await auditTable(widget.engine,view,previous:state,approved:(dealer:_dealer,seats:_count));
        }finally{
          _pendingAudits.remove(request);
        }
        if(!mounted||!welcomed||request.$1!=_guestLink||frame['room']!=room||frame['rev']<revision ||
            (frame['rev']==revision && connected) ||
            _challenge!=null || !_agreed || approved!=_consentTo || approved!=_stamp){
          return;
        }
        _cancelCorner();
        _remoteHold=frame['hold']==true;
        if(_fun)_readSnapshot(frame['watch']);
        if(frame['rev']==revision&&state!=null){
          // A reconnect may confirm the last revision, but cannot rewrite it.
          timeout?.cancel();
          clock.reset();
          connected=true;
          error=null;
          working=false;
          return;
        }
        timeout?.cancel();
        connected=true;
        view['_rev']=frame['rev'];
        if(view['close_agreement']==null)_acceptedEnd=null;
        receiveView(view);
        revision=frame['rev'];
        error=null;
        working=false;
      default:
        throw const FormatException();
    }
  }
  Future<void> startGame()async{
    if(working||!_readyToDeal)return;
    if(timed && !clockPeers.containsAll(joined)){
      problem(msgText('nearby_020'));
      return;
    }
    seats.clear();
    for(final peer in joined){seats[peer]=seats.length+1;}
    final count=seats.length+1;
    gameId=uniqueId();
    await apply({'op':'new','owner':widget.owner,'rules':_rules,'manual':false,'dealer':_dealer,'humans':count,if(timed)'timed':true,
      'names':[for(int i=1;i<=count;i++)msgText('nearby_021', [i])]});
    if(revision==0){gameId=null;seats.clear();}
  }

  Future<void> publish()async{
    final id=gameId;
    if(id==null||!mounted)return;
    final expected=revision;
    for(final link in {null:0,...seats}.entries){
      final peer=link.key;
      if(peer!=null&&!joined.contains(peer))continue;
      final data=await widget.engine.call({'op':'table','game':id,'seat':link.value});
      if(!mounted||revision!=expected)return;
      if(data['rev']!=expected)throw const FormatException();
      // Only the public, completed trick is copied from the commit response.
      // All seat-specific information still comes from that seat's projection.
      final view=data['state'] as Data;
      view['_rev']=expected;
      if(view['viewer']!=link.value || view.containsKey('solo_hand')){
        throw const FormatException();
      }
      if (_fun) {
        final hand=view['game']?['hand'];
        if(hand is List && hand.isNotEmpty){
          _visibleHands.add(link.value);
        }else{
          _visibleHands.remove(link.value);
        }
      }
      if (view['game']==null && authority?['final_trick']!=null) {
        view['final_trick']=authority!['final_trick'];
      }
      if(peer==null){
        receiveView(view);
      }else if(joined.contains(peer)){
        await send(peer,{'type':'state','state':nearbySnapshot(view,link.value,accepted:_resumeFrom.remove(peer)),
          if(view['close_agreement']!=null)'ballot':_finalBallot,
          'rev':expected,'room':room,'hold':paused||background,
          if(_fun)'watch':_watch.forSeat(link.value)});
      }
    }
    needsPublish=false;
    refresh();
  }

  // A returning guest can arrive after its seat was skipped. Finish sending the
  // saved revision to that guest before accepting another move. Already synced
  // peers ignore duplicate revisions, so release their hold separately.
  Future<void> _publishPending()async{
    var resumed=resync;
    do{
      resync=false;
      needsPublish=true;
      await publish();
      resumed=resumed || resync;
    }while(resync && mounted);
    if(resumed && mounted){
      _sendPresence();
      if(_fun)_notifySeats();
    }
  }

  Future<void> retryPublish()async{
    if(working || !needsPublish)return;
    setState((){working=true;error=null;});
    try{
      await _publishPending();
    }catch(_){
      error=msgText('nearby_022');
    }finally{working=false;refresh();}
  }

  Future<void> apply(Data action)async{
    if(working||!mounted)return;
    if(_endVote.active && action['op']=='next')return;
    if(_watch.active && action['op']=='act')return;
    if(timed && (action['op']=='act'||action['op']=='timeout')){
      if(!clock.boundTo(revision) || state?['_rev']!=revision || needsPublish)return;
      clock.pause();
      action={...action,'elapsed_ms':clock.elapsed};
      if(clock.expired)action={'op':'timeout','elapsed_ms':clock.elapsed,'token':action['token']??uniqueId()};
    }
    action=prepareClockSave(action);
    final previous=revision;
    working=true;
    error=null;
    refresh();
    try{
      final result=await widget.engine.call({...action,'game':gameId,'rev':revision});
      revision=result['rev'];
      _expiryAfterWatch=null;
      clock.reset();
      needsPublish=true;
      retryClock=null;
      authority=result['state'];
      _cancelCorner();
      if(_fun){
        _watch.sync(authority!);
        _readSnapshot(_watch.forSeat(0));
      }
      await _publishPending();
    }catch(e){
      if(!mounted)return;
      if(revision==previous && (action['op']=='timeout' || action['op']=='clock_save'))retryClock=action;
      problem(needsPublish?msgText('nearby_023'):
        msgText('nearby_024'));
      for(final peer in joined){await send(peer,{'type':'wait'});}
    }finally{working=false;refresh();}
  }
  void move(Data action){
    if(working||paused||_remoteHold||_settling||_target!=null||_choosing||(host && timed && !clock.running)||!acceptsMove({'type':'move','rev':revision,'id':action['id']},
        state!['viewer'],revision,state!['game'])){
      return;
    }
    if(host){
      apply({'op':'act','id':action['id']});
    }else{
      working=true;
      refresh();
      timeout?.cancel();
      timeout=Timer(const Duration(seconds:15),(){
        if(mounted&&working){
          // An unanswered move may have committed. Rejoin using the last
          // accepted revision instead of giving the guest another move.
          _revokeGuestLink();
          unawaited(command('drop',{'peer':server}));
          problem(msgText('nearby_025'));
        }
      });
      send(server!,{'type':'move','id':action['id'],'rev':revision,'room':room});
    }
  }

  Widget button(String title,IconData icon,VoidCallback? action)=>Padding(
    padding:const EdgeInsets.only(top:12),
    child:FilledButton.icon(onPressed:action,icon:Icon(icon),label:Text(title),
      style:FilledButton.styleFrom(minimumSize:const Size(0,52),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15)))));
  Widget lobby()=>Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:510),
    child:ListView(padding:const EdgeInsets.fromLTRB(20,16,20,24),children:[
    if(role==_Role.choose)...[
      const SizedBox(height:18),
      const SizedBox(height:112,child:Stack(alignment:Alignment.center,children:[
        _PairOfCards(),
        CircleAvatar(backgroundColor:brass,foregroundColor:green,radius:21,
          child:Icon(Icons.bluetooth,size:28)),
      ])),
    ]else const Icon(Icons.bluetooth_connected,size:32,color:brass),
    const SizedBox(height:18),
    Text(switch(role){_Role.choose=>msgText('nearby_026'),_Role.host=>msgText('nearby_027'),_Role.guest=>msgText('nearby_028')},
      textAlign:TextAlign.center,style:header),
    const SizedBox(height:12),
    if(role==_Role.choose)...[
      Text(msgText('nearby_029'),style:muted,textAlign:TextAlign.center),
      const SizedBox(height:22),
      button(msgText('nearby_030'),Icons.add,_configure),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:()=>start(_Role.guest),icon:const Icon(Icons.search),
        label:Text(msgText('nearby_031')),style:OutlinedButton.styleFrom(
          minimumSize:const Size(0,52),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15)))),
      const SizedBox(height:16),
      Text(msgText('nearby_032'),
        textAlign:TextAlign.center,style:muted),
    ]else ...[
      if(status.isNotEmpty)Text(status,style:muted,textAlign:TextAlign.center),
      if(scanning || working)const Padding(padding:EdgeInsets.symmetric(vertical:20),child:LinearProgressIndicator()),
      if(error!=null)Text(error!,textAlign:TextAlign.center,style:const TextStyle(color:Color(0xffffb3ac))),
      if(host)..._hostLobby()
      else if(connected && _count>0)_guestRules()
      else if(!connected && !working)...[
        ..._candidates(),
        if(!scanning)button(msgText('nearby_033'),Icons.refresh,()=>start(role)),
      ],
      if(!working && gameId==null)TextButton(onPressed:()async{
        await command('stop');
        if(mounted)setState((){role=_Role.choose;error=null;scanning=false;connected=false;welcomed=false;_fun=false;timed=false;noDummy=true;});
      },child:Text(msgText('application_001'))),
    ],
  ])));

  @override
  Widget build(BuildContext context){
    final view=state;
    final title=view==null?msgText('game_config_022'):view['game']==null
      ? msgText('application_063', [view['deal']-1]) : msgText('application_036', [view['deal']]);
    return PopScope(canPop:!managing && _target==null && !_choosing,onPopInvokedWithResult:(popped,_){
      if(!popped && (_target!=null || _choosing)){_finishTouch();return;}
      if(!popped && managing)unawaited(checkpoint(leave:true));
    },child:Scaffold(appBar:AppBar(title:Text(title,style:const TextStyle(fontSize:18)),
      actions:ifPlaying(view)),body:SafeArea(child:view==null?lobby():Column(children:[
        if(paused || _remoteHold || error!=null || needsPublish && !working)Padding(padding:const EdgeInsets.all(12),child:Column(children:[
          Text(error??(_remoteHold?msgText('nearby_034'):paused?(host?msgText('nearby_035'):msgText('nearby_036')):msgText('nearby_037')),style:muted),
          if(host&&needsPublish)button(msgText('nearby_038'),Icons.refresh,working?null:retryPublish),
          if(host&&listenerDown)button(msgText('nearby_039'),Icons.refresh,working?null:()=>start(role)),
          if(!host&&paused)button(msgText('nearby_040'),Icons.refresh,working?null:()=>connect(server!)),
          if(host&&retryClock!=null)button(msgText('nearby_041'),Icons.refresh,working?null:()=>apply(retryClock!)),
        ])),
        Expanded(child:previousTable!=null && view['final_trick']!=null
          ?FinalTrick(state:previousTable!,result:view['final_trick'],preferences:widget.preferences)
          :view['game']!=null?_playing(view):
          ListView(padding:const EdgeInsets.all(16),children:[
            if(view['closed'])Text(msgText('application_081'),style:header)
            else if(_endVote.active)..._voteControls()
            else ...[
              if(host)button(msgText('application_078'),Icons.style_outlined,working||paused||needsPublish?null:()=>apply({'op':'next'}))
              else Text(msgText('nearby_042'),style:muted),
              if(host && _canEnd)button(msgText('club_end'),Icons.flag_outlined,
                working||paused||needsPublish?null:_proposeEnd),
            ],
            const SizedBox(height:16),Sheet(data:view,delta:_delta),
          ])),
      ]))));
  }
  List<Widget> ifPlaying(Data? view)=>view==null?[]:[
    Center(child:Text(msgText('nearby_043', [view['viewer']+1]),style:const TextStyle(color:brass))),
    IconButton(tooltip:msgText('application_066'),icon:const Icon(Icons.help_outline),onPressed:()=>showReference(context,view)),
    IconButton(tooltip:msgText('application_067'),icon:const Icon(Icons.table_chart_outlined),onPressed:()=>showGameScore(context,view,delta:_delta)),
  ];
}
