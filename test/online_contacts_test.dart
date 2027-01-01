import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/clay.dart';
import 'package:preferans/l10n/catalog.dart';
import 'package:preferans/live_table.dart' show LiveTable;
import 'package:preferans/online.dart';
import 'package:preferans/online_api.dart';
import 'package:preferans/online_player.dart';

import 'live_table_test.dart' as fixture;
import 'support/table_fonts.dart';

typedef _Map = Map<String, dynamic>;
const _self='ABCDEF234567';
const _peer='HHHHHH234567';
const _room='987612';
const _channel='AAAAAA23456723456723456723';
const _line='BBBBBB23456723456723456723';
const _reply='CCCCCC23456723456723456723';

_Map _public(String id, String nick) => {
  'id':id, 'nick':nick, 'rating':1000, 'played':2, 'wins':1, 'practice':1000,
  'botPlayed':2, 'botWins':1, 'friendly':1000, 'friendPlayed':0, 'friendWins':0,
};

class _Profile implements OnlineStore {
  @override
  Future<String?> read() async => jsonEncode({'key':'c'*64});
  @override
  Future<void> save(String? value) async => fail('Unexpected persistent write');
}

class _Fake implements OnlineTransport {
  bool visible=false;
  bool lost=false;
  bool seen=false;
  bool blocked=false;
  String? relation;
  String? sent;
  final sends=<String>[];
  final operations=<String>[];
  final pulses=<bool>[];
  final fill=Completer<_Map>();
  var fills=0;
  bool stale=false;
  Completer<_Map>? read;
  Completer<_Map>? heartbeat;
  Completer<_Map>? enable;
  bool wrongCertificate=false;
  int reads=0;
  String id=_peer;

  _Map book() => {
    'visible':visible,
    'contacts':[
      if(relation!=null) <String,dynamic>{
        'id':id,'relation':relation,
        if(relation!='blocked') 'nick':'Mira',
        if (relation=='friend') ...{'status':'recent','channel':_channel,'unread':seen?0:1},
      },
    ],
  };

  _Map history({bool ack=false}) => {
    'channel':_channel, 'unread':seen?0:1, if (ack) 'accepted':_reply,
    'messages':[
      <String,dynamic>{'id':_line,'mine':false,'text':'Hello Vistokrat','at':1800000001},
      if(sent!=null)<String,dynamic>{'id':_reply,'mine':true,'text':sent,'at':1800000002},
    ],
  };

  @override
  Future<_Map> post(String route,_Map body,{required String? session,required bool Function() current})async{
    if(route=='status') {
      expectSync(session,isNull);
      expectSync(body,isEmpty);
      return {'ok':true};
    }
    if(route=='create') return {'token':'b'*26,'seat':0,'room':_room};
    if(route=='lobby') {
      expectSync(session=='b'*26,isTrue);
      return {
        'rated':false,'seats':6,'target':10,'members':2,'seat':0,'room':_room,
        'players':[_public(_self,'Test'),_public(_peer,'Mira')],
        'names':['Test','Mira'],'humans':5,'canFill':!stale,'levels':[1],'botNames':['Бот · Анна'],
      };
    }
    if(route=='fill'){
      expectSync(session=='b'*26,isTrue);
      expectSync(body,{'members':2});
      fills++;
      return fill.future;
    }
    expectSync(session,isNull);
    expectSync(body.remove('profileKey')=='c'*64,isTrue);
    if(route=='resume') return {'active':false};
    if(route=='profile') return _public(_self,'Test');
    if(route=='pulse'){
      pulses.add(body['active'] as bool);
      if(body['active']==true && heartbeat!=null) return heartbeat!.future;
      return {'ok':true};
    }
    if(route=='friends'){
      final op=body['action'] as String;
      operations.add(op);
      if(!['list','show','hide'].contains(op)) expectSync(body['peer'],id);
      switch(op){
        case 'request': relation='outgoing';
        case 'accept': relation='friend';
        case 'decline'||'cancel'||'remove'||'unblock': relation=null;
        case 'show':
          visible=true;
          if(enable!=null) return enable!.future;
        case 'hide': visible=false;
        case 'block': relation='blocked';
        case 'list': break;
        default: fail('Unknown friend request');
      }
      return book();
    }
    if (route=='messages'){
      reads++;
      expectSync(body['peer'],_peer);
      expectSync(body['channel'],_channel);
      if(blocked) throw const OnlineError('chat_unavailable');
      if(body['seen']!=null){
        expectSync(body['seen'],_line);
        seen=true;
      }
      if(body['text']!=null){
        sent=body['text'];
        sends.add(body['request']);
        if(lost){lost=false;throw const OnlineError('connection');}
        if(wrongCertificate)throw const OnlineError('certificate');
        return history(ack:true);
      }
      if(read!=null)return read!.future;
      return history();
    }
    fail('Unexpected route $route');
  }

  @override
  void disconnect(){}
}

class _VotingTable extends OnlineApi {
  _VotingTable(_Fake peer): super(transport:peer);
  bool pause=false;
  final seats=[_public(_self,'Test'),_public(_peer,'Mira'),null];
  final names=['Test','Mira','Бот · Анна'];
  @override
  Future<_Map> lobby() async => {
    'members':3, 'seats':3, 'humans':2, 'players':seats, 'levels':[1], 'names':names,
  };
  @override
  Future<_Map> view() async => {
    'rev':1, 'players':seats, 'levels':[1],
    'state':<String,dynamic>{
      ...fixture.state(humans:2),
      'viewer':0,'seat':0,'names':names,'mode':'digital',
      'balances':[0,0,0], 'closed':false,'audited':true,
      'rules':{'profile':'sochi','target':10},
      'ledger':<String,dynamic>{
        'pool':[0,0,0], 'mountain':[0,0,0],
        'whists':List.generate(3,(_)=>[0,0,0]),
      },
      '_control':<String,dynamic>{
        'generation':pause?1:0,'used':false,'pausedMs':0,
        'vote':pause ? <String,dynamic>{
          'id':'active-ballot','by':1,'kind':'pause','yes':1,'no':0,
          'needed':2,'mine':'','leftMs':30000,'tricks':null,
        } : null,
      },
    },
  };
}

Future<void> _open(WidgetTester t,_Fake backend,{bool narrow=false,bool table=false})async{
  t.view.devicePixelRatio=1;
  t.view.physicalSize=narrow?const Size(320,620):const Size(390,840);
  addTearDown(t.view.reset);
  if(narrow){
    t.platformDispatcher.textScaleFactorTestValue=1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final api=OnlineApi(transport:backend);
  final player=OnlinePlayer(api,_Profile());
  addTearDown(api.close);
  if(table) await api.create(6,10);
  await t.pumpWidget(MaterialApp(theme:clayTheme(),home:OnlineRoom(api:api,player:player)));
  await t.pumpAndSettle();
  if(!table) await _press(t,find.byKey(const Key('friends-open')));
}

Future<void> _press(WidgetTester t, Finder finder)async {
  if(finder.evaluate().isEmpty){
    await t.scrollUntilVisible(finder,150,
      scrollable:find.descendant(of:find.byType(ListView),matching:find.byType(Scrollable)).first);
  }
  if(finder.hitTestable().evaluate().isEmpty) await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _close(WidgetTester t) async {
  expect(t.takeException(),isNull);
  await t.pumpWidget(const SizedBox());
  await t.pumpAndSettle();
}

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(loadTableFonts);
  for(final lang in ['ru','en']){
    testWidgets('Narrow $lang, invitations require consent, block can be cancelled', (t)async{
      final original=displayLanguage;
      displayLanguage=lang;
      addTearDown(()=>displayLanguage=original);
      final backend=_Fake();
      await _open(t,backend,narrow:true);
      expect(backend.pulses,isEmpty);
      await _press(t,find.byKey(const Key('friends-add')));
      final field=find.byKey(const Key('friend-id'));
      await t.enterText(field,_self);
      await _press(t,find.byKey(const Key('friend-request')));
      expect(backend.operations, isNot(contains('request')));
      expect(find.text(msgText('friendsBadID')),findsOneWidget);
      await t.enterText(field,_peer.toLowerCase());
      await _press(t,find.byKey(const Key('friend-request')));
      expect(backend.operations.where((s)=>s=='request'),hasLength(1));
      expect(find.text(msgText('friendsWrite')),findsNothing);
      await _press(t,find.text(msgText('friendsCancel')));
      backend.relation='incoming';
      await _press(t,find.byTooltip(msgText('friendsUpdate')));
      expect(find.text(msgText('presenceRecent')),findsNothing);
      await _press(t,find.text(msgText('friendsAccept')));
      expect(find.text(msgText('presenceRecent')),findsOneWidget);
      await _press(t,find.byKey(const Key('contact-options-$_peer')));
      await _press(t,find.text(msgText('friendsBlock')));
      await _press(t,find.text(msgText('friendsCancelAction')));
      expect(backend.relation,'friend');
      await _press(t,find.byKey(const Key('contact-options-$_peer')));
      await _press(t,find.text(msgText('friendsBlock')));
      await _press(t,find.byKey(const Key('friends-confirm')));
      expect(backend.relation,'blocked');
      expect(find.text(msgText('friendsWrite')),findsNothing);
      expect(find.text('Mira'),findsNothing);
      await _press(t,find.text(msgText('friendsUnblock')));
      expect(backend.relation,isNull);
      await _close(t);
    });
  }

  testWidgets('Only human names lead to friends and the live ballot takes priority over an open chat',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(360,820);
    addTearDown(t.view.reset);
    final service=_Fake()..relation='friend';
    final api=_VotingTable(service);
    final player=OnlinePlayer(api,_Profile());
    addTearDown(api.close);
    await api.create(3,10);
    await t.pumpWidget(MaterialApp(theme:clayTheme(),home:OnlineRoom(api:api,player:player)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('live-profile-2')),findsNothing);
    expect(find.byKey(const Key('live-bot-2')),findsOneWidget);
    await _press(t,find.byKey(const Key('live-profile-1')));
    await _press(t,find.byKey(const Key('chat-$_peer')));
    expect(find.text('Hello Vistokrat'),findsOneWidget);
    api.pause=true;
    await t.pump(const Duration(milliseconds:700));
    await t.pumpAndSettle();
    expect(find.text('Hello Vistokrat'),findsNothing);
    expect(find.byKey(const Key('chat-send')),findsNothing);
    expect(find.text('За').hitTestable(),findsOneWidget);
    expect(find.byKey(const Key('live-profile-1')).hitTestable(),findsNothing);
    await _close(t);
  });

  for(final lang in ['ru','en']){
    testWidgets('Dealer and tricks leave two distinct bot labels on narrow $lang table',(t)async{
      final original=displayLanguage;
      displayLanguage=lang;
      addTearDown(()=>displayLanguage=original);
      t.view.devicePixelRatio=1;
      t.view.physicalSize=const Size(320,800);
      t.platformDispatcher.textScaleFactorTestValue=1.5;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final data=fixture.state();
      data['names']=['Ira',msgText('botLabel',['Anna']),msgText('botLabel',['Alex'])];
      data['game']['tricks']=[0,1,2];
      await t.pumpWidget(MaterialApp(theme:clayTheme(),home:Scaffold(
        body:LiveTable(state:data,busy:false,send:(_)=>fail('No input expected')))));
      await t.pumpAndSettle();
      final labels=<String>{};
      for(final seat in [1,2]){
        final field=find.byKey(Key('live-bot-$seat'));
        final text=t.widget<Text>(field).data!;
        expect(text,startsWith(lang=='ru'?'Бот':'Bot'));
        expect(t.getSize(field).width,greaterThan(20));
        labels.add(text);
      }
      expect(labels,hasLength(2));
      await _close(t);
    });
  }

  testWidgets('The spectator ID is actionable, the bot is not, double fill has one write',(t)async{
    final backend=_Fake();
    await _open(t,backend,narrow:true,table:true);
    expect(find.text('Бот · Анна'),findsOneWidget);
    expect(find.byKey(const Key('friend-seat-5')),findsNothing);
    expect(find.byKey(const Key('friend-seat-0')),findsNothing);
    await _press(t,find.byKey(const Key('friend-seat-1')));
    await _press(t,find.text(msgText('friendsAsk')));
    expect(backend.relation,'outgoing');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final fill=find.text(msgText('startWithBots'));
    await t.ensureVisible(fill);
    await t.pumpAndSettle();
    await t.tap(fill);
    await t.tap(fill);
    await t.pump(const Duration(milliseconds:20));
    expect(backend.fills,1);
    backend.stale=true;
    backend.fill.completeError(const OnlineError('lobby_changed'));
    await t.pump(const Duration(milliseconds:500));
    expect(backend.fills,1);
    await _close(t);
  });

  testWidgets('Chat acknowledges visible text and retries one lost send with the same id',(t)async{
    final backend=_Fake()..relation='friend'..lost=true;
    await _open(t,backend,narrow:true);
    expect(backend.seen,isFalse);
    await _press(t,find.byKey(const Key('chat-$_peer')));
    expect(find.text('Hello Vistokrat'),findsOneWidget);
    expect(backend.seen,isTrue);
    final field=find.byKey(const Key('chat-text'));
    final send=find.byKey(const Key('chat-send'));
    await t.enterText(field,'z'*241);
    await _press(t,send);
    expect(backend.sends,isEmpty);
    await t.enterText(field,'Hi');
    await _press(t,send);
    expect(backend.sends,hasLength(1));
    expect(find.text(msgText('chatUnsent')),findsOneWidget);
    backend.wrongCertificate=true;
    await _press(t,send);
    expect(backend.sends,hasLength(2));
    backend.wrongCertificate=false;
    await _press(t,send);
    expect(backend.sends,hasLength(3));
    expect(backend.sends.toSet().length,1);
    expect(backend.sends.first==backend.sends.last,isTrue);
    expect(find.text('Hi'),findsOneWidget);
    backend.blocked=true;
    backend.relation=null;
    await t.pump(const Duration(seconds:3));
    await t.pumpAndSettle();
    expect(find.text('Hi'),findsNothing);
    expect(find.text('Hello Vistokrat'),findsNothing);
    expect(find.text(msgText('chatRevoked')),findsOneWidget);
    expect(find.byKey(const Key('chat-send')),findsNothing);
    await _close(t);
  });

  testWidgets('Closing a profile during opt-in cannot publish a late online pulse',(t)async{
    final backend=_Fake()..enable=Completer<_Map>();
    await _open(t,backend);
    await t.tap(find.byKey(const Key('friends-presence')));
    await t.pump();
    expect(backend.visible,isTrue);
    await t.pumpWidget(const SizedBox());
    backend.enable!.complete(backend.book());
    await t.pumpAndSettle();
    expect(backend.pulses, isEmpty);
  });

  testWidgets('An offline heartbeat cannot overtake the last active one',(t)async{
    final backend=_Fake()..visible=true..heartbeat=Completer<_Map>();
    await _open(t,backend);
    await t.pumpWidget(const SizedBox());
    expect(backend.pulses, [true]);
    backend.heartbeat!.complete({'ok':true});
    await t.pumpAndSettle();
    expect(backend.pulses, [true,false]);
  });

  testWidgets('Presence opt-in, background clearing, obsolete reply ignored, opt-out',(t)async{
    final backend=_Fake()..relation='friend';
    await _open(t,backend);
    expect(backend.pulses,isEmpty);
    final toggle=find.byKey(const Key('friends-presence'));
    await _press(t,toggle);
    expect(backend.pulses,[true]);
    await _press(t,find.byKey(const Key('chat-$_peer')));
    expect(find.text('Hello Vistokrat'),findsOneWidget);
    final presence = find.text(msgText('presenceRecent'));
    expect(presence, findsOneWidget);
    backend.read=Completer<_Map>();
    await t.pump(const Duration(seconds:3));
    final reads=backend.reads;
    // Render the last visible frame before the platform stops producing frames.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(find.text('Hello Vistokrat'),findsNothing);
    expect(presence, findsNothing);
    expect(backend.pulses.last,isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final stale = backend.history();
    stale['messages'].first['text'] = 'Obsolete reply';
    backend.read!.complete(stale);
    backend.read=null;
    await t.pump(const Duration(seconds:60));
    expect(find.text('Hello Vistokrat'),findsNothing);
    expect(find.text('Obsolete reply'), findsNothing);
    expect(presence, findsNothing);
    expect(backend.reads,reads);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(find.text('Obsolete reply'), findsNothing);
    expect(presence, findsNothing);
    expect(backend.reads, reads);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(backend.reads, greaterThan(reads));
    expect(find.text('Obsolete reply'), findsNothing);
    expect(find.text('Hello Vistokrat'),findsOneWidget);
    expect(presence, findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await _press(t,toggle);
    expect(backend.visible,isFalse);
    final count=backend.pulses.length;
    await t.pump(const Duration(seconds:15));
    await _close(t);
    expect(backend.pulses,hasLength(count));
  });
}
