import 'l10n/strings.dart';
import 'app_updates.dart';
import 'bot_names.dart';
import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'deck.dart';
import 'engine.dart';
import 'live_table.dart';
import 'nearby.dart';
import 'online.dart';
import 'online_api.dart';
import 'online_player.dart';
import 'platform/android/android_room_invites.dart';
import 'platform/online_store.dart';
import 'reference.dart';
import 'scores.dart';
import 'secretary.dart';
import 'setup.dart';
import 'menu.dart';
import 'clay_plate.dart';
import 'table_art.dart' show Felt;
import 'perf_probe.dart';
import 'guide.dart';
import 'decision_clock.dart';
import 'player_hub.dart';
import 'practice.dart';
import 'table_preferences.dart';
import 'table_audio.dart';

const _developerTools = bool.fromEnvironment('PREFERANS_DIAGNOSTICS');

String _resumeLabel(Data game) {
  final deal=game['deal'];
  final title=game['between_deals']==true && deal is int && deal>1
      ? msgText('application_063',[deal-1]) : msgText('application_036',[deal]);
  return "${profiles[game['profile']]}  ·  $title";
}

Future<bool> _ask(BuildContext context, String title, String detail, String action) async {
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: header),
      content: Text(detail, style: muted),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(msgText('application_001'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  ) ?? false;
}

class _QuickRoute<T> extends MaterialPageRoute<T>{
  _QuickRoute({required super.builder});
  @override Duration get transitionDuration=>const Duration(milliseconds:170);
  @override Duration get reverseTransitionDuration=>const Duration(milliseconds:135);
  @override Widget buildTransitions(BuildContext context,Animation<double> animation,
      Animation<double> secondaryAnimation,Widget child){
    if(MediaQuery.disableAnimationsOf(context))return child;
    final progress=animation.drive(CurveTween(curve:Curves.easeOutCubic));
    return FadeTransition(opacity:progress,child:SlideTransition(position:progress.drive(
      Tween(begin:const Offset(.045,0),end:Offset.zero)),child:child));
  }
}

class Lobby extends StatefulWidget {
  const Lobby({super.key,required this.exercise,this.engine,this.onlineStore,this.onlineTransport,this.updates});
  final AppUpdates? updates;
  final OnlineTransport Function()? onlineTransport;
  final OnlineStore? onlineStore;
  final Widget exercise;
  final Engine? engine;
  @override
  State<Lobby> createState()=>_LobbyState();
}

class _LobbyState extends State<Lobby> with WidgetsBindingObserver {
  late final _updates = widget.updates ?? AppUpdates();
  bool get _inMenu => mounted && !opening && !loading && catalog != null &&
      failure == null && _course == false && _invites?.value == null;
  Engine? engine;
  OnlineApi? _online;
  OnlinePlayer? _player;
  RoomInvites? _invites;
  bool _onlineVisible = false;
  Future<void>? _seatReady;
  String? _onlineOwner;
  ScopedOnlineStore? _seatStore, _profileStore;
  OnlineError? _seatFault;
  Data? catalog;
  String? failure;
  bool loading=false, opening=false;
  bool waiting=false;
  bool? _course;
  bool _leavingCourse = false;
  bool get _pendingCreated => players.current['startingLesson'] is String &&
      (catalog?['games'] as List? ?? const []).any((g)=>g['id']==players.current['startingLesson']);
  static const _finishedCourse = <String,dynamic>{
    'learning':false,'lessons':null,'startingLesson':null,
  };
  Data get _progress => !_pendingCreated && players.current['lessons'] is Data
      ? players.current['lessons'] as Data : const {};

  Future<void> _saveLesson(Data snapshot) => savePlayers((p)=>p.update({
    'lessons':snapshot, 'learning':true, 'startingLesson':null,
  }));

  Future<void> _skipLesson() async {
    if (_leavingCourse || opening) return;
    _leavingCourse = true;
    try {
      await savePlayers((p)=>p.update({'learning':false}));
    } catch (e) {
      if (mounted) notice(context,EngineFailure(msgText('application_002')));
    } finally {
      _leavingCourse = false;
      if (mounted) {
        setState(()=>_course=false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_inMenu) unawaited(_updates.offer(context));
        });
      }
    }
  }

  Future<void> _startGuidedGame() async {
    if (opening || loading || _leavingCourse || catalog==null) return;
    opening=true;
    try {
      await _writing;
      if (!mounted) return;
      final sochi=(catalog!['profiles'] as List).firstWhere((p)=>p['profile']=='sochi');
      final names=[players.name,...BotDraw().forTable([players.name], 2)];
      await _open(manual:false,nearby:false,guided:true,template:{
        'rules':sochi,'humans':1,'manual':false,'dealer':2,
        'names':names,'ai_v1':[0,0],'timed':false,
      });
    } finally {
      opening=false;
    }
  }
  int section=1;
  PlayerBook players=const PlayerBook();
  Future<void> _writing=Future.value();
  Future<void> savePlayers(PlayerBook Function(PlayerBook) patch) {
    final write=_writing.then((_)async{
      final next=patch(players);
      await engine!.call({'op':'players','players':next.book});
      if (mounted) {
        setState(() {
          players = next;
          _bindOnline();
        });
      }
    });
    _writing=write.catchError((Object error){engine!.log.write('profile.error',error:error);});
    return write;
  }
  Future<void> hub()async{
    if(opening||loading||failure!=null||catalog==null)return;
    opening=true;
    Data? preset;
    try{
      await _writing;
      if(!mounted)return;
      preset=await Navigator.push<Data>(context,_QuickRoute(builder:(_)=>
        PlayerHub(engine:engine!,initial:players,updates:_updates,save:(next)=>savePlayers((_)=>next),
          onlineProfile: _player == null ? null : _openOnlineProfile)));
      if(mounted)await load();
    }finally{opening=false;}
    if(mounted&&preset!=null)await open(template:preset);
  }
  Future<void> solved(String key)async{
    if(players.solved.contains(key))return;
    try{await savePlayers((p)=>p.update({'solved':{...p.solved,key}.toList()}));}
    catch(e){if(mounted)notice(context,e);}
  }
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    perfMark('lobby');
    if (onlineEnabled && defaultProfileStore != null) {
      _invites = RoomInvites()
        ..onFailure = () { notice(context,EngineFailure(msgText('application_006'))); }
        ..addListener(_receiveInvite)
        ..listen();
    }
    load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_updates.start(context, () => _inMenu));
    });
  }
  // Only bind credentials once the catalog has supplied the actual owner.
  void _bindOnline() {
    if (!onlineEnabled || _onlineOwner == players.owner) return;
    _online?.close();
    _onlineOwner = players.owner;
    _invites?.bindOwner(players.owner);
    _seatFault = null;
    ScopedOnlineStore? scoped(OnlineStore? store) => store == null ? null :
        ScopedOnlineStore(store, players.owner, singleOwner: players.items.length == 1);
    _seatStore = scoped(widget.onlineStore ?? defaultOnlineStore);
    _profileStore = scoped(defaultProfileStore);
    final api = _online = OnlineApi(store: _seatStore, readBuild: defaultBuildReader,
        transport: widget.onlineTransport?.call());
    _player = _profileStore == null ? null : OnlinePlayer(api, _profileStore!);
    _seatReady = _restoreSeat(api);
  }

  Future<void> _restoreSeat(OnlineApi api) async {
    try {
      await api.restore();
      if (mounted && api == _online && api.connected) setState(() {});
    } on OnlineError catch (error) {
      if (mounted && api == _online) _seatFault = error;
    }
  }

  Future<bool> _readyOnline() async {
    if (!await _updates.allowOnline(context) || !mounted) return false;
    final api = _online!;
    await _seatReady;
    if (!mounted || api != _online) return false;
    try {
      if (_seatFault != null) await api.restore();
      await _player?.restore();
    } on OnlineError catch (error) {
      if (error.code != 'legacy_profile') rethrow;
      if (!mounted || api != _online || !await _ask(context, msgText('application_007'),
          msgText('application_008', [players.name]),
          msgText('application_009')) || !mounted || api != _online) {
        return false;
      }
      await _seatStore?.claimLegacy();
      await _profileStore?.claimLegacy();
      await api.restore();
      await _player?.restore();
    }
    if (!mounted || api != _online) return false;
    _seatFault = null;
    return true;
  }

  Future<void> _openOnlineProfile() async {
    try {
      if (await _readyOnline() && mounted) await showOnlineProfile(context, _player!);
    } on OnlineError catch (error) {
      if (mounted) notice(context, EngineFailure(gameTerm(error.message)));
    }
  }
  void _receiveInvite() {
    if (!mounted || _invites?.value == null || _onlineVisible || loading || catalog == null) return;
    if (opening || ModalRoute.of(context)?.isCurrent != true) {
      _invites?.value = null;
      notice(context,EngineFailure(msgText('application_010')));
      return;
    }
    unawaited(_openOnline());
  }
  @override
  void dispose(){
    _invites?.dispose();
    _online?.close();
    WidgetsBinding.instance.removeObserver(this);super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    engine?.log.write('lifecycle.${state.name}');
    if (state == AppLifecycleState.resumed && _inMenu) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_inMenu) unawaited(_updates.offer(context));
      });
    }
  }
  Future<void> load()async{
    if(loading)return;
    loading=true;
    try{
      engine??=widget.engine??await Engine.start();
      perfMark('engine');
      await _writing;
      final data=await engine!.call({'op':'catalog'});
      perfMark('catalog');
      if(mounted){setState((){
        catalog=data;failure=null;
        players=PlayerBook.onDevice(data['players'] as Data?,
          WidgetsBinding.instance.platformDispatcher.locale.languageCode);
        appLanguage.value=players.language;
        _bindOnline();
        // Existing players can start the course voluntarily from the guide.
        _course ??= (players.current['learning']==true && !_pendingCreated) ||
            (data['players']==null && (data['games'] as List).isEmpty);
      });}
      // Repair a profile write interrupted after the game was committed.
      // Do this while the catalog still contains the game, before it can be removed.
      if (mounted && _pendingCreated) {
        await savePlayers((p)=>p.update(_finishedCourse));
      }
    }catch(e){
      if(mounted)setState(()=>failure=msgText('application_011'));
    }finally{
      loading=false;
      if(mounted && _invites?.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_)=>_receiveInvite());
      } else if (_inMenu) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_inMenu) unawaited(_updates.offer(context));
        });
      }
    }
  }
  Future<void> open({bool manual=false,String? id,bool nearby=false,Data? template})async{
    if(opening||loading||failure!=null||catalog==null)return;
    opening=true;
    try{
      await _open(manual:manual,id:id,nearby:nearby,template:template);
    }finally{opening=false;}
  }
  Future<void> _openOnline() async {
    if (!onlineEnabled || opening || loading || catalog == null || failure != null) return;
    opening = true;
    _onlineVisible = true;
    try {
      if (!await _readyOnline() || !mounted) return;
      final api = _online!;
      await Navigator.push(context, _QuickRoute<void>(builder: (_) =>
          OnlineRoom(api: api, preferences: players.preferences, player: _player, invites: _invites)));
    } on OnlineError catch (error) {
      if (mounted) notice(context, EngineFailure(gameTerm(error.message)));
    } finally {
      _onlineVisible = false;
      _invites?.value = null;
      opening = false;
      if (mounted) setState(() {});
    }
  }
  Future<void> clearHistory(int count) async {
    if (opening || loading || count == 0) return;
    opening = true;
    final digest = catalog!['closed_digest'];
    try {
      if (!await _ask(context, msgText('application_012'),
          msgText('application_013', [count]),
          msgText('application_014')) || !mounted) { return; }
      setState(() => waiting = true);
      await engine!.call({'op':'clear_history','owner':players.owner, 'confirmed':true, 'closed_digest':digest});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msgText('application_015'))));
      }
    } catch (error) {
      if (mounted) notice(context, error);
    } finally {
      if (mounted && waiting) {
        await load();
        if (mounted) setState(() => waiting = false);
      }
      opening = false;
    }
  }
  Future<void> _open({required bool manual,String? id,required bool nearby,Data? template,bool guided=false})async{
    final e=engine!;
    final presets=catalog!['profiles'] as List;
    if(nearby){
      await Navigator.push(context,_QuickRoute<void>(builder:(_)=>Nearby(
        engine:e,owner:players.owner,preferences:players.preferences,presets:presets,variants:catalog!['variants'])));
      if(mounted)await load();
      return;
    }
    Data? request;
    if(id==null){
      request=template!=null?freshTable(template):await Navigator.push<Data>(context,_QuickRoute(
        builder:(_)=>Setup(presets:presets,variants:catalog!['variants'],manual:manual,playerName:players.name)));
      if(request==null||!mounted)return;
      request.addAll({'game':uniqueId(),'rev':0,'owner':players.owner});
      if(guided){
        // Reserve the id before creating the game. A restart can then distinguish
        // a finished quiz from a table already committed by the engine.
        final gameId=request['game'] as String;
        await savePlayers((p)=>p.update({
          'startingLesson':gameId,
          'coached':<String,dynamic>{
            for(final g in catalog!['games'])
              if(!g['closed'] && p.current['coached']?[g['id']] is bool)
                g['id']:p.current['coached'][g['id']],
            gameId:true,
          },
        }));
        if(!mounted)return;
      }
    }else{
      request={'op':'load','game':id};
    }
    try{
      final timer=Timer(const Duration(milliseconds:250),(){
        if(mounted)setState(()=>waiting=true);
      });
      late final Data initial;
      try{
        initial=await e.call(request);
      }finally{
        timer.cancel();
        if(mounted && waiting)setState(()=>waiting=false);
      }
      if(!mounted)return;
      if(id==null){
        final last=freshTable(request);
        try{await savePlayers((p)=>p.update({'last':last,
          if(guided)..._finishedCourse,
        }));}
        catch(e){if(mounted)notice(context,EngineFailure(msgText('application_016')));}
        if(!mounted)return;
        if(guided)setState((){_course=false;section=1;});
      }
      final hints=players.current['coached']?[initial['game']];
      final home=await Navigator.push<bool>(context,_QuickRoute<bool>(builder:(_)=>
        MatchScreen(engine:e,initial:initial,presets:presets,variants:catalog!['variants'],fresh:id==null,
          coached:guided || hints is bool,
          hintsOn:hints!=false,
          beforeCancel:players.current['startingLesson']==initial['game'] && guided
            ? ()=>savePlayers((p)=>p.update(_finishedCourse)) : null,
          onHints:(enabled)=>savePlayers((p)=>p.update({'coached':<String,dynamic>{
            ...?p.current['coached'] as Data?,initial['game']:enabled,
          }})),
          preferences:players.preferences,onSave:(patch)=>savePlayers((p)=>p.update(patch)))));
      if(mounted && home==true)setState(()=>section=1);
      if(mounted)await load();
    }catch(err){
      if(mounted)notice(context,err);
    }
  }
  @override
  Widget build(BuildContext context){
    if(catalog==null && failure==null){
      return const Scaffold(body:Center(child:CircularProgressIndicator(color:brass)));
    }
    if (_course==true && failure==null) {
      return PopScope(canPop:false,onPopInvokedWithResult:(popped,_){
        if(!popped)unawaited(_skipLesson());
      },child:FirstLesson(progress:_progress,onSave:_saveLesson,
        onLanguage:(language)async{
          await savePlayers((p)=>p.withLanguage(language).update({'learning':true}));
          if(mounted)appLanguage.value=players.language;
        },
        onStart:_startGuidedGame,onSkip:_skipLesson));
    }
    final games=failure==null ? List.of(catalog!['games'] as List) : [];
    final closedCount=games.where((g)=>g['closed']==true).length;
    // Keep the most recent unfinished game reachable even after a surrender.
    final activeIndex=games.indexWhere((g)=>g['closed']==false && g['profile']!='broken');
    if(activeIndex>0)games.insert(0,games.removeAt(activeIndex));
    if (measurePerformance && catalog != null && failure == null) perfMark('ready');
    final resume=activeIndex>=0;
    final tabs=MenuTabs(selected:section,onChanged:(value){
      if(!opening && !loading && value!=section){
        TableAudio.play(Cue.tap,players.preferences.sound);
        setState(()=>section=value);
      }
    });
    final actions=<Widget>[
      if(failure!=null)...[
        Text(failure!,textAlign:TextAlign.center),
        TextButton(onPressed:load,child:Text(msgText('application_017'))),
      ]else...[
        if(resume)...[
          GoldAction(
            label:games.first['manual']?msgText('application_018'):msgText('application_019'),
            subtitle:_resumeLabel(games.first),
            onTap:()=>open(id:games.first['id'])),
          SizedBox(height:MediaQuery.sizeOf(context).height<660?4:10),
          TextButton.icon(key:const Key('new-game'),icon:const Icon(Icons.add_circle_outline),
            label:Text(msgText('application_021'),style:TextStyle(fontSize:17,fontWeight:FontWeight.w700)),onPressed:()=>open()),
        ]else GoldAction(buttonKey:const Key('new-game'),label:msgText('application_021'),onTap:()=>open()),
        SizedBox(height:MediaQuery.sizeOf(context).height<660?8:14),
        LobbyModes(nearby:()=>open(nearby:true),manual:()=>open(manual:true),
          online:onlineEnabled ? _openOnline : null, resumeOnline:_online?.connected ?? false),
      ]
    ];
    return PopScope(
      canPop:section==1,
      onPopInvokedWithResult:(didPop,_) {if(!didPop && section!=1)setState(()=>section=1);},
      child:Stack(fit:StackFit.expand,children:[
        if(section==1)const RepaintBoundary(child:CustomPaint(painter:Felt(ornament:false))),
        Scaffold(backgroundColor:section==1?Colors.transparent:green,
        bottomNavigationBar:Column(mainAxisSize:MainAxisSize.min,children:[
          if(waiting)const LinearProgressIndicator(color:brass),
          tabs,
        ]),
        body:switch(section){
          0=>Scaffold(
            appBar:AppBar(title:Text(msgText('application_022'),style:header),
              actions:[if(failure==null)IconButton(tooltip:msgText('application_023'),onPressed:hub,
                icon:const Icon(Icons.account_circle_outlined,color:brass)),
                if(closedCount>0)IconButton(tooltip:msgText('application_024'),
                icon:const Icon(Icons.delete_sweep_outlined,color:brass),
                onPressed:waiting?null:()=>clearHistory(closedCount))]),
            body:_History(games:games, failure:failure, onOpen:(id)=>open(id:id),
              onNew:()=>open(),onManual:()=>open(manual:true))),
          2=>Guide(exercise:widget.exercise,solved:players.solved,onSolved:solved,onFinish:()=>setState(()=>section=1),
            resumeCourse:_progress.isNotEmpty,
            onCourse:()=>setState(()=>_course=true)),
          _=>LobbyTable(actions:actions,diagnosticsButton:_developerTools && engine!=null?
            IconButton(icon:const Icon(Icons.monitor_heart_outlined),tooltip:msgText('application_025'),
              onPressed:()=>diagnostics(context,engine!,null)):failure!=null?null:
              LayoutBuilder(builder:(context,_) {
                final screen=MediaQuery.sizeOf(context);
                if(screen.width<360 || screen.height<740 || MediaQuery.textScalerOf(context).scale(16)>20) {
                  return IconButton(key:const Key('player-hub'),tooltip:msgText('application_023'),
                    icon:const Icon(Icons.account_circle_outlined,color:brass),onPressed:hub);
                }
                return TextButton.icon(key:const Key('player-hub'),onPressed:hub,
                  style:TextButton.styleFrom(foregroundColor:brass,minimumSize:const Size(48,48),
                    padding:const EdgeInsets.symmetric(horizontal:16)),
                  icon:const Icon(Icons.account_circle_outlined,size:22),
                  label:Text(msgText('player_hub_010'),style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700)));
              })),
        },
      )]));
  }
}

class _History extends StatefulWidget {
  const _History({required this.games,required this.failure,required this.onOpen,
    required this.onNew,required this.onManual});
  final List games;
  final String? failure;
  final ValueChanged<String> onOpen;
  final VoidCallback onNew,onManual;
  @override
  State<_History> createState()=>_HistoryState();
}

class _HistoryState extends State<_History> {
  String filter='Все';

  @override
  void didUpdateWidget(_History oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.games.length!=oldWidget.games.length)filter='Все';
  }

  String date(int value){
    final dt=DateTime.fromMillisecondsSinceEpoch(value).toLocal();
    String pad(int n)=>n.toString().padLeft(2,'0');
    return '${pad(dt.day)}.${pad(dt.month)}.${dt.year}  ·  ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final games=widget.games;
    if(games.isEmpty){return SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.history_rounded,size:54,color:brass),
        const SizedBox(height:16),
        Text(widget.failure??msgText('application_027'),
          textAlign:TextAlign.center,style:muted),
        if(widget.failure==null)...[
          const SizedBox(height:20),
          FilledButton.icon(onPressed:widget.onNew,icon:const Icon(Icons.play_arrow_rounded),label:Text(msgText('application_021'))),
          TextButton(onPressed:widget.onManual,child:Text(msgText('application_028'))),
        ],
      ]))));}
    final shown=games.where((g)=>switch(filter){
      'Идут'=>g['closed']==false,
      'Архив'=>g['closed']==true,
      'Вживую'=>g['manual']==true,
      _=>true,
    }).toList();
    return SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:580),
      child:ListView.builder(key:ValueKey(filter),padding:const EdgeInsets.fromLTRB(16,6,16,24),
        itemCount:shown.length+1,itemBuilder:(context,index){
          if(index==0){return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            if(games.length>1)Wrap(spacing:6,children:[
              for(final label in ['Все','Идут','Архив','Вживую'])
                ChoiceChip(label:Text(gameTerm(label)),showCheckmark:false,selected:label==filter,
                  labelStyle:choiceStyle(label==filter),
                  onSelected:(_)=>setState(()=>filter=label)),
            ]),
            const SizedBox(height:8),
            if(shown.isEmpty)Text(msgText('application_032'),style:muted),
          ]);}
          final g=shown[index-1];
          final manual=g['manual']==true;
          final active=g['closed']==false&&g['profile']!='broken';
          return Padding(padding:const EdgeInsets.only(bottom:12),child:ClayPlate(
            radius:18, inset:!active,
            child:ListTile(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),
              contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:5),
              horizontalTitleGap:10,minLeadingWidth:24,
              leading:ClayEmblem(manual?Icons.edit_note:g['surrendered']==true?Icons.flag_outlined:Icons.style_outlined,
                muted:!active),
              title:Text(g['profile']=='broken'?msgText('application_033'):active?_resumeLabel(g):
                '${profiles[g['profile']]}  ·  ${g['surrendered']==true?msgText('application_034'):g['closed']?msgText('application_035'):msgText('application_036', [g['deal']])}',
                style:const TextStyle(fontWeight:FontWeight.w700,color:ivory)),
              subtitle:Text('${manual?msgText('application_037'):msgText('application_038')}  ·  ${date(g['updated'])}',style:muted.copyWith(fontSize:13)),
              trailing:Icon(active?Icons.play_arrow_rounded:Icons.chevron_right,color:active?brass:ivory),
              onTap:()=>widget.onOpen(g['id']))));
        }))));
  }
}

void notice(BuildContext context,Object error){
  final messenger=ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content:Text(error is EngineFailure?gameTerm(error.message):
    msgText('application_039'))));
}

class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key,required this.engine,required this.initial,required this.presets,required this.variants,this.fresh=false,
    this.preferences=const TablePreferences(),this.onSave,this.coached=false,this.hintsOn=true,this.onHints,this.beforeCancel});
  final Future<void> Function()? beforeCancel;
  final Future<void> Function(bool)? onHints;
  final bool coached,hintsOn;
  final TablePreferences preferences;
  final Future<void> Function(Data)? onSave;
  final bool fresh;
  final Data variants;
  final Engine engine;
  final Data initial;
  final List presets;
  @override
  State<MatchScreen> createState()=>_MatchScreenState();
}
class _MatchScreenState extends State<MatchScreen> with WidgetsBindingObserver {
  late TablePreferences prefs=widget.preferences;
  late bool _hints = widget.hintsOn;
  int? _requestedRevision;
  bool _savingHints = false;
  bool get _coached => widget.coached && state['humans']==1 && state['viewer']==null &&
      state['mode']!='manual' && state['reserves']==null;

  Future<void> _toggleHints() async {
    if (_savingHints || !_coached) return;
    setState(() {
      _hints = !_hints;
      _requestedRevision = _hints ? current['rev'] : null;
      _savingHints = true;
    });
    _announce(_hints?msgText('application_040'):msgText('application_041'));
    try {
      await widget.onHints?.call(_hints);
    } catch (e) {
      if (mounted) _announce(msgText('application_042'));
    } finally {
      if(mounted)setState(()=>_savingHints=false);
    }
  }
  late Data current=widget.initial;
  Data get state=>current['state'];
  bool busy=false;
  bool stalled=false;
  bool ending=false;
  bool background=false;
  bool savingClock=false;
  Data? pendingExpiry;
  bool get timed=>state['reserves']!=null && state['game']!=null;
  late final clock=DecisionClock(onExpire:(rev){
    if(!mounted || busy || ending || current['rev']!=rev)return;
    unawaited(send({'op':'timeout'}));
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState next) {
    if(!mounted || (!timed && !background))return;
    setState(()=>background=next!=AppLifecycleState.resumed);
    if(background){
      clock.pause();
      if(next==AppLifecycleState.paused && state['peek']?['pending']!=true)unawaited(saveClock());
    }
  }

  Future<void> saveClock({bool exit=false})async{
    if(savingClock || ending || busy)return;
    clock.pause();
    if(pendingExpiry!=null || (clock.boundTo(current['rev']) && clock.expired)){
      await send(pendingExpiry??{'op':'timeout'});
      if(exit && mounted && pendingExpiry==null)Navigator.pop(context);
      return;
    }
    setState(()=>savingClock=true);
    try{
      if(clock.boundTo(current['rev']) && clock.elapsed>(state['elapsed_ms']??0)){
        final saved=await widget.engine.call({'op':'clock_save','rev':current['rev'],
          'game':current['game'],'elapsed_ms':clock.elapsed});
        if(!mounted)return;
        current=saved;
      }
      if(exit && mounted)Navigator.pop(context);
    }catch(error){
      if(mounted)_announceError(error);
    }finally{
      if(mounted)setState(()=>savingClock=false);
    }
  }
  late bool fresh = widget.fresh;
  Data? finishing;
  String? _notice;
  Timer? _noticeTimer;
  List<int>? _delta;

  void _announce(String message){
    _noticeTimer?.cancel();
    setState(()=>_notice=message);
    _noticeTimer=Timer(const Duration(seconds:3),(){
      if(mounted)setState(()=>_notice=null);
    });
  }

  void _announceError(Object error)=>_announce(error is EngineFailure ? gameTerm(error.message) :
      msgText('application_039'));
  final _scoreFocus = FocusNode();
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    clock.dispose();
    _noticeTimer?.cancel();
    _scoreFocus.dispose();
    super.dispose();
  }
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_){if(!mounted)return;
      if(state['peek']?['pending']==true){
        send({'op':'peek_finish','held_ms':0,'revealed':false});
      }else if(state['bot']){send({'op':'bot'});}});
  }
  Future<bool> confirm(Data data,Data cmd)async{
    final switching=cmd['op']=='switch';
    return await showModalBottomSheet<bool>(context:context,isScrollControlled:true,
      builder:(ctx)=>SafeArea(child:FractionallySizedBox(heightFactor:.82,child:Padding(
        padding:const EdgeInsets.all(18),child:Column(children:[
          Text(switching?msgText('application_043'):cmd['op']=='close'?msgText('application_044'):msgText('application_045'),style:header),
          const SizedBox(height:12),
          Expanded(child:SingleChildScrollView(child:Sheet(data:data,entry:cmd['index']))),
          Wrap(alignment:WrapAlignment.end,spacing:16,children:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(msgText('application_046'))),
            FilledButton(key:const Key('commit'),onPressed:()=>Navigator.pop(ctx,true),
              child:Text(switching?msgText('application_047'):msgText('application_048')))]),
        ])))))??false;
  }
  Future<void> send(Data first)async{
    if(busy || savingClock || (pendingExpiry!=null && first!=pendingExpiry))return;
    if(timed && (first['op']=='act'||first['op']=='timeout'||first['op']=='peek_start'||first['op']=='peek_finish')){
      if(!clock.boundTo(current['rev']))return;
      clock.pause();
      first={...first,'elapsed_ms':clock.elapsed};
      if(clock.expired){
        first={'op':'timeout','elapsed_ms':clock.elapsed,'token':first['token']??uniqueId()};
        pendingExpiry=first;
        _announce(msgText('application_049'));
      }
    }
    setState((){busy=true;stalled=false;});
    try{
      Data op=first;
      do{
        if(op['op']=='bot'){
          final game=state['game'] as Data;
          final opening=fresh && game['phase']=='bid' && (game['bids'] as List).isEmpty;
          final collecting=collectingTrick(state);
          final delay=MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds:180)
            : opening ? dealDuration + const Duration(milliseconds:520)
            : collecting ? trickDuration + const Duration(milliseconds:100)
            : game['phase']=='kitty' ? const Duration(milliseconds:780)
            : const Duration(milliseconds:480);
          await Future<void>.delayed(prefs.duration(delay));
        }
        if(!mounted)return;
        final msg=<String,dynamic>{...op,'game':current['game'],'rev':current['rev']};
        if(['import','record','correct','switch','close'].contains(op['op'])){
          final preview=await widget.engine.call({...msg,'preview':true});
          if(!mounted||!await confirm(preview['preview'],op)||!mounted)return;
        }
        final response=await widget.engine.call(msg);
        if(!mounted)return;
        pendingExpiry=null;
        if(prefs.pause && state['humans']==1){
          await pauseAfterTrick(context,state,response['state']);
          if(!mounted)return;
        }
        final end=response['state']['final_trick'] as Data?;
        if(end!=null && !MediaQuery.disableAnimationsOf(context)){
          setState(()=>finishing=end);
          await Future<void>.delayed(prefs.duration(trickDuration + const Duration(milliseconds:220)));
          if(!mounted)return;
        }
        if(state['game']!=null && response['state']['game']==null && state['mode']!='manual'){
          TableAudio.play(Cue.finish,prefs.sound);
        }
        setState((){
          finishing=null;
          fresh=op['op']=='next';
          _delta=dealChange(state,response['state'],_delta,reset:
            const {'import','correct','switch'}.contains(op['op']));
          current=response;
        });
        if(response['warning']!=null)_announce(response['warning']);
        op={'op':'bot'};
      }while(state['bot']==true);
    }catch(err){
      if(mounted){stalled=state['bot']==true;_announceError(err);}
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }
  Future<void> options(String op)async{
    if(ending || savingClock)return;
    if(op=='settings' || op=='sound' || op=='favorite'){
      try{
        if(op=='sound'){
          final sound=await showSoundOptions(context,prefs.sound);
          if(!mounted||sound==null)return;
          final next=prefs.copyWith(sound:sound);
          await widget.onSave?.call({'table':next.toJson()});
          if(mounted)setState(()=>prefs=next);
        }else if(op=='settings'){
          if(timed||busy)return;
          final next=await showTablePreferences(context,prefs);
          if(!mounted||next==null)return;
          await widget.onSave?.call({'table':next.toJson()});
          if(mounted)setState(()=>prefs=next);
        }else{
          final table=freshTable({...state,'manual':state['mode']=='manual','timed':state['reserves']!=null});
          await widget.onSave!({'favorite':table});
          if(mounted)_announce(msgText('application_050'));
        }
      }catch(e){if(mounted)_announce(msgText('application_051'));}
      return;
    }
    if(op=='logs' && _developerTools){await diagnostics(context,widget.engine,current);return;}
    if(op=='check' && !busy){
      clock.pause();
      setState(()=>busy=true);
      try{
        final replay=await widget.engine.call({'op':'replay','game':current['game']});
        final ok=replay['verified']==current['rev'] && state['audited']==true;
        if(mounted){
          _announce(ok
            ? msgText('application_052') : msgText('application_053'));
        }
      }catch(_){
        if(mounted)_announce(msgText('application_054'));
      }finally{if(mounted)setState(()=>busy=false);}
      return;
    }
    if(op=='scores'){
      await showGameScore(context,state,delta:_delta);
      return;
    }
    if(busy)return;
    if(op=='cancel' || op=='surrender'){
      final surrender=op=='surrender';
      if(state['closed']==true || (surrender && state['can_surrender']!=true))return;
      final expected=current['rev'];
      final accepted=await _ask(context,
        surrender?msgText('application_055'):msgText('application_056'),
        surrender?msgText('application_057'):
          msgText('application_058'),
        surrender?msgText('application_059'):msgText('application_060'));
      if(!mounted || !accepted || busy || current['rev']!=expected)return;
      setState(()=>ending=true);
      try{
        if(surrender){
          await send({'op':'surrender'});
        }else{
          setState(()=>busy=true);
          // Don't remove the only record of a successful transition from the quiz.
          if(widget.beforeCancel!=null){
            try{
              await widget.beforeCancel!();
            }catch(_){
              if(mounted)_announce(msgText('application_061'));
              return;
            }
            if(!mounted)return;
          }
          await widget.engine.call({'op':'cancel','confirmed':true,'game':current['game'],'rev':current['rev']});
          if(mounted)Navigator.pop(context);
        }
      }catch(error){
        if(mounted)_announceError(error);
      }finally{
        if(mounted)setState((){busy=false;ending=false;});
      }
      return;
    }
    if(op=='switch'){
      final cmd=await Navigator.push<Data>(context,_QuickRoute(builder:(_)=>
        Setup(presets:widget.presets,variants:widget.variants,manual:state['mode']=='manual',current:state)));
      if(mounted&&cmd!=null)await send(cmd);
    }else if(op=='close'){await send({'op':'close'});}
  }
  @override
  Widget build(BuildContext context){
    final manual=state['mode']=='manual';
    final active=state['game']!=null;
    if (measurePerformance && manual) perfMark('secretary');
    final surrendered=state['surrendered']==true;
    final canChange=!active&&!busy&&!surrendered&&(state['draft'] as List).isEmpty;
    final peeking=state['peek']?['pending']==true;
    return PopScope(canPop:!ending && !timed && !peeking,onPopInvokedWithResult:(popped,_){
      if(peeking)return;
      if(!popped && timed && !ending){
        if(busy && state['bot']==true){Navigator.pop(context);return;}
        unawaited(saveClock(exit:true));
      }
    },child:AbsorbPointer(absorbing:ending || savingClock,child:Scaffold(
      appBar:peeking?null:AppBar(
      titleSpacing:8,
      title:FittedBox(fit:BoxFit.scaleDown,alignment:AlignmentDirectional.centerStart,
        child:Text(surrendered?msgText('application_062'):manual?msgText('application_037'):active?msgText('application_036', [state['deal']]):msgText('application_063', [state['deal']-1]),
          maxLines:1,style:const TextStyle(fontSize:18))),
      actions:[
        if(_coached && active)IconButton(key:const Key('coach-toggle'),
          tooltip:_hints?msgText('application_064'):msgText('application_065'),
          onPressed:_savingHints?null:_toggleHints,
          color:_hints?brass:ivory,
          icon:Icon(_hints?Icons.lightbulb_rounded:Icons.lightbulb_outline_rounded)),
        IconButton(key:const Key('guide'),tooltip:msgText('application_066'),onPressed:()=>showReference(context,state),
          icon:const Icon(Icons.help_outline_rounded)),
        IconButton(focusNode:_scoreFocus,onPressed:()async{
          // Restore focus to the score button instead of a numeric field on return.
          _scoreFocus.requestFocus();
          await WidgetsBinding.instance.endOfFrame;
          if(mounted)await options('scores');
        },
          icon:const Icon(Icons.table_chart_outlined),tooltip:msgText('application_067')),
        PopupMenuButton<String>(tooltip:msgText('application_068'),onSelected:options,itemBuilder:(_)=>[
          if(!manual&&!timed)PopupMenuItem(enabled:!busy,value:'settings',child:Text(msgText('application_069'))),
          if(!timed)PopupMenuItem(enabled:!busy,value:'sound',child:Text(msgText('application_070'))),
          if(widget.onSave!=null)PopupMenuItem(value:'favorite',child:Text(msgText('application_071'))),
          PopupMenuItem(enabled:!busy,value:'check',child:Text(msgText('application_072'))),
          if(canChange)PopupMenuItem(value:'switch',child:Text(msgText('application_073'))),
          if(canChange&&!state['closed'])PopupMenuItem(value:'close',child:Text(msgText('application_074'))),
          if(state['can_surrender']==true)
            PopupMenuItem(enabled:!busy,value:'surrender',child:Text(msgText('application_059'))),
          if(!state['closed'])
            PopupMenuItem(enabled:!busy,value:'cancel',child:Text(msgText('application_060'))),
          if(_developerTools)PopupMenuItem(value:'logs',child:Text(msgText('application_075'))),
        ]),
      ]),
      body:SafeArea(child:Stack(fit:StackFit.expand,children:[
        Column(children:[
        if(stalled)TextButton(onPressed:()=>send({'op':'bot'}),child:Text(msgText('application_076'))),
        if(pendingExpiry!=null && !busy)
          TextButton(onPressed:()=>send(pendingExpiry!),child:Text(msgText('application_077'))),
        Expanded(child:manual?
          Secretary(state:state,send:send,busy:busy,summary:Sheet(data:state,delta:_delta),
            onScore:()=>options('scores')):
          finishing!=null?FinalTrick(state:state,result:finishing!,preferences:prefs):
          active?LiveTable(state:state,send:send,busy:busy||pendingExpiry!=null,dealIn:fresh,preferences:prefs,
            coach:_coached && _hints, keepCoach:_requestedRevision!=null && _requestedRevision==current['rev'],
            clock:clock,paused:background||savingClock||ending):
          ListView(padding:const EdgeInsets.all(16),children:[
            if(!state['closed'])FilledButton(onPressed:busy?null:()=>send({'op':'next'}),
              child:Text(msgText('application_078')))
            else if(surrendered)...[
              Text(msgText('application_034'),style:header),
              Text(msgText('application_079'),style:muted),
              const SizedBox(height:12),
              FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(msgText('application_080'))),
            ]else Text(msgText('application_081'),style:header),
            if(!surrendered && state['humans']==1 && (state['history'] as List).isNotEmpty)...[
              const SizedBox(height:8),
              OutlinedButton.icon(key:const Key('review-deal'),icon:const Icon(Icons.replay_rounded),
                onPressed:busy?null:()=>Navigator.push(context,_QuickRoute<void>(
                  builder:(_)=>Practice(engine:widget.engine,source:current,preferences:prefs))),
                label:Text(msgText('application_082'))),
              LastDealExplanation(data:state),
              if(_coached && _hints) Padding(padding:const EdgeInsets.only(top:10),
                child:Text(msgText('application_083'),
                  key:const Key('coach-result'),style:muted)),
            ],
            const SizedBox(height:16),Sheet(data:state,delta:_delta),
          ])),
        ]),
        if(_notice!=null)Positioned(top:6,left:14,right:14,child:IgnorePointer(
          child:Semantics(liveRegion:true,child:Material(
            elevation:3,color:ivory,borderRadius:BorderRadius.circular(14),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),
              child:Text(_notice!,textAlign:TextAlign.center,
                style:const TextStyle(color:green,fontWeight:FontWeight.w700))))))),
      ])))));
  }
}

Future<void> diagnostics(BuildContext context,Engine engine,Data? match)async{
  try{
    final data=await engine.call({'op':'logs'});
    if(!context.mounted)return;
    final id=match?['game'];
    final rows=(data['traces'] as List).where((r)=>id==null||r['game']==id).toList();
    final json=const JsonEncoder.withIndent('  ').convert({
      'engine':data['engine'],'schema':data['schema'],'traces':rows,'client':engine.log.events,
    });
    String report='';
    await Navigator.push(context,_QuickRoute<void>(builder:(_)=>StatefulBuilder(
      builder:(ctx,refresh)=>Scaffold(appBar:AppBar(title:Text(msgText('application_025'))),
        body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
          Text('Rust ${data['engine']}  ·  SQLite v${data['schema']}',style:header),
          Text(msgText('application_084'),style:muted),
          if(engine.log.failed)Text(msgText('application_085')),
          if(id!=null)...[
            Padding(padding:const EdgeInsets.symmetric(vertical:12),
              child:SelectableText(msgText('application_086', [match!['rev'], id]))),
            FilledButton(onPressed:()async{
              try{
                final result=await engine.call({'op':'replay','game':id});
                if(ctx.mounted)refresh(()=>report=msgText('application_087', [result['verified']]));
              }catch(e){if(ctx.mounted)refresh(()=>report=e is EngineFailure?gameTerm(e.message):msgText('application_088'));}
            },child:Text(msgText('application_089'))),
            if(report.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:12),
              child:Text(report,style:const TextStyle(color:brass,fontWeight:FontWeight.w700))),
            const SizedBox(height:8),
          ],
          OutlinedButton.icon(onPressed:()async{
            await Clipboard.setData(ClipboardData(text:json));
            if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content:Text(msgText('application_090'))));
          },icon:const Icon(Icons.copy),label:Text(msgText('application_091'))),
          for(final row in rows)ListTile(contentPadding:EdgeInsets.zero,
            title:Text("#${row['rev']} · ${row['op']} · ${row['status']} ${row['reason']??''}"),
            subtitle:SelectableText(msgText('application_092', [row['phase'], row['us'], row['token']]))),
        ]))))));
  }catch(e){if(context.mounted)notice(context,e);}
}
