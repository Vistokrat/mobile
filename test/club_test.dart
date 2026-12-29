import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/catch_window.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/nearby_watch.dart';
import 'package:preferans/live_table.dart';
import 'live_table_test.dart' show state;
import 'nearby_fixture.dart';

Data board({int viewer=0,int deal=1,int trick=0,int actor=1}){
  final view=state(actor:actor,humans:6);
  view.addAll({'viewer':viewer,'names':[for(int s=1;s<=6;s++)'Игрок $s'],
    'active':[0,1,2],'deal':deal,'mode':'digital','bot':false,'history':<Data>[]});
  final g=view['game'];
  g['tricks']=[trick,0,0,0,0,0];
  g['hand']=viewer==2?[7]:viewer==1?[16]:viewer==0?[18]:<int>[];
  if(viewer!=actor)g['actions']=<Data>[];
  return view;
}

class _Engine implements Engine{
  @override final log=ClientLog(Directory.current);
  int creates=0;
  @override Future<Data> call(Data cmd)async{
    if(cmd['op']=='new'){
      creates++;
      expect(cmd['humans'],6);
    }else{
      expect(cmd['op'],'table');
    }
    return {'rev':1,'state':board(viewer:cmd['seat']??1)};
  }
}

class _Radio{
  final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  static const channel=MethodChannel('preferans/nearby');
  final sent=<(String,Data)>[];
  final dropped=<String>[];
  final engine=_Engine();
  final WidgetTester t;
  _Radio(this.t);
  Future<void> start()async{
    messenger.setMockMethodCallHandler(channel,(c)async{
      if(c.method=='drop')dropped.add(c.arguments['peer'] as String);
      if(c.method=='send')sent.add((c.arguments['peer'] as String,jsonDecode(c.arguments['data']) as Data));
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(channel,null));
    await t.pumpWidget(MaterialApp(home:Nearby(engine:engine,variants:const {},presets:const [
      nearbySochi,
    ])));
  }
  Future<void> press(Finder f)async{
    if(f.evaluate().isEmpty)await t.scrollUntilVisible(f,210,scrollable:find.byType(Scrollable).hitTestable().first);
    await t.ensureVisible(f);
    await t.pump(const Duration(milliseconds:300));
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds:400));
  }
  Future<void> event(String peer,String kind,[Data? frame])async{
    final e={'kind':kind,'peer':peer,'name':peer,if(frame!=null)'data':jsonEncode(frame)};
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('event',e)),(r)=>channel.codec.decodeEnvelope(r!));
    await t.pump();
  }
  String get room=>sent.first.$2['room'];
  String get key=>sent.lastWhere((p)=>p.$2['type']=='rules').$2['key'];
  Future<void> guest(String peer,String type,[Data extra=const {}])=>event(peer,'data',
    {'type':type,'room':room,'rev':1,...extra});
  Future<void> hello(String peer,{bool modern=true})async{
    await event(peer,'connected');
    await event(peer,'data',{'type':'hello','version':1,if(modern)'club':3});
  }
  Future<void> approve(String peer,String which)=>event(peer,'data',{'type':'consent','key':which,'room':room});
  Future<void> leave()async{await t.pumpWidget(const SizedBox.shrink());}
}

void main(){
  test('Felt labels and movement outlines remain distinct on both surfaces',(){
    for(final bg in [green,const Color(0xff103f36)]){
      for(final fg in [ivory,brass,const Color(0xff97efd4),const Color(0xffff9877)]){
        expect((fg.computeLuminance()+.05)/(bg.computeLuminance()+.05),greaterThanOrEqualTo(4.5));
      }
    }
  });
  test('Host clock includes the boundary but rejects the next microsecond',(){
    expect(catchWindow(0,500001),1);
    expect(catchWindow(1,499999),1);
    expect(catchWindow(1,500000),1);
    expect(catchWindow(1,500001),0);
    for(final elapsed in [0,499999,500000,500001,5000000000]){
      final w=TableWatch()..sync(board());
      expect(w.begin(board(),1,2),true);
      expect(w.release(2,100),false);
      expect(w.release(1,100),true);
      expect(w.release(1,200),false);
      expect(w.accuse(board(),5,100+elapsed),elapsed<=500000);
      expect(w.forSeat(1)['banned'],elapsed<=500000);
    }
  });
  test('Closed targets only, false reports and bans follow deal and trick',(){
    final w=TableWatch()..sync(board());
    final view=board();
    expect(w.accuse(view,0,0),false);
    expect(w.accuse(view,1,0),isNull);
    expect(w.begin(view,1,1),false);
    expect(w.begin(view,1,5),false);
    expect(w.begin(view,4,0),false);
    view['game']['open']=[{'seat':2,'cards':[7]}];
    expect(w.begin(view,1,2),false);
    expect(w.begin(view,1,0),true);
    expect(w.accuse(view,0,0),isNull);
    expect(w.draw(2,board()),isNull);
    expect(w.draw(1,board(viewer:2)),isNull);
    expect(w.draw(1,board()),18);
    expect(w.draw(1,board()),isNull);
    for(int seat=0;seat<6;seat++){
      expect(w.forSeat(seat).keys,unorderedEquals(['used','banned','reported','serial','settling','moving']));
      expect(validWatch({...w.forSeat(seat),'card':18},view),false);
    }
    expect(w.accuse(view,4,0),true);
    w.sync(board(trick:1));
    expect(w.forSeat(0)['reported'],false);
    expect(w.begin(board(trick:1),1,0),false);
    w.sync(board(deal:2));
    expect(w.begin(board(deal:2),1,2),true);
    w.clearAttempt();
    expect(w.begin(board(deal:2),1,2),false);
    w.sync(board(deal:2,trick:1));
    expect(w.begin(board(deal:2,trick:1),1,0),true);
  });
  test('Only a current legal pair can cross the link',(){
    final turn=<String,dynamic>{'actor':2,'phase':'discard','hand':List.generate(12,(i)=>i),
      'actions':[for(int i=0;i<12;i++){'card':i,'id':'card:$i'}]};
    bool send(String id,{int seat=2,int rev=4})=>validGuestMove(
        {'type':'move','rev':rev,'room':'a','id':id},'a',seat,4,turn);
    expect(send('discard:0:11'),true);
    for(final bad in ['discard:0:0','discard:1:12','discard:00:11','discard:0:11:2','discard:0:32']){
      expect(send(bad),false);
    }
    expect(send('discard:0:11',seat:1),false);
    expect(send('discard:0:11',rev:3),false);
    turn['phase']='play';
    expect(send('discard:0:11'),false);
  });
  testWidgets('Seventh player is refused without displacing a ready guest',(t)async{
    final r=_Radio(t);
    await r.start();
    await r.press(find.text('Создать стол'));
    await r.press(find.byKey(const Key('people-6')));
    await r.press(find.text('Открыть стол'));
    final guests={for(int i=1;i<=5;i++)'p$i'};
    for(final guest in guests){await r.hello(guest);}
    final agreed=r.key;
    for(final guest in guests){await r.approve(guest,agreed);}
    await r.hello('extra');
    expect(r.dropped,contains('extra'));
    expect(r.sent.where((e)=>e.$1=='extra'),isEmpty);
    expect(r.key,agreed);
    await r.press(find.text('Раздать карты'));
    expect(r.engine.creates,1);
    expect(r.sent.where((e)=>e.$2['type']=='state').map((e)=>e.$1).toSet(),guests);
    await r.leave();
  });

  testWidgets('Six seats require fresh approval and only initiator gets a face',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,680);
    addTearDown(t.view.reset);
    final r=_Radio(t);
    await r.start();
    await r.press(find.text('Создать стол'));
    await r.press(find.byKey(const Key('people-6')));
    await r.press(find.text('Открыть стол'));
    for(int i=1;i<=5;i++){await r.hello('p$i');}
    final oldKey=r.key;
    await r.approve('p1',oldKey);
    await r.press(find.text('Изменить условия'));
    await r.press(find.byKey(const Key('club-fun')));
    await r.press(find.text('Применить условия'));
    expect(r.key,isNot(oldKey));
    await r.approve('p1',oldKey);
    for(int i=2;i<=5;i++){await r.approve('p$i',r.key);}
    await r.press(find.text('Раздать карты'));
    expect(r.engine.creates,0);
    await r.approve('p1',r.key);
    await r.press(find.text('Раздать карты'));
    expect(r.engine.creates,1);
    expect(r.sent.where((e)=>e.$2['type']=='state'),hasLength(5));

    await r.guest('p1','lift',{'target':2,'rev':0});
    await r.guest('p4','lift',{'target':2});
    await r.guest('p1','unfold');
    expect(r.sent.where((e)=>e.$2['type']=='face'),isEmpty);
    await r.event('p4','lost');
    await r.guest('p1','lift',{'target':2});
    expect(r.sent.last.$2['event'],'denied');
    expect(r.sent.last.$2['hold'],true);
    await r.hello('p4');
    final rules=r.sent.lastWhere((p)=>p.$1=='p4'&&p.$2['type']=='rules').$2;
    expect(rules['accepted'],true);
    expect(rules['count'],6);
    expect(r.sent.last.$2['hold'],false);
    await r.guest('p1','lift',{'target':2});
    expect(r.sent.where((e)=>e.$2['data']?['moving']==2),hasLength(5));
    await r.guest('p1','unfold');
    await r.guest('p1','unfold');
    expect(r.sent.where((e)=>e.$2.containsKey('card')).single.$1,'p1');
    expect(r.sent.where((e)=>e.$2.containsKey('card')).single.$2['card'],7);
    await r.guest('p1','release');
    await r.guest('p5','report');
    expect(r.sent.lastWhere((e)=>e.$1=='p1').$2['data']['banned'],true);
    await r.guest('p1','lift',{'target':2});
    await r.guest('p1','unfold');
    expect(r.sent.where((e)=>e.$2.containsKey('card')),hasLength(1));
    await r.leave();
  });

  testWidgets('Ordinary play refuses lifts and legacy peers cannot take a seat',(t)async{
    final r=_Radio(t);
    await r.start();
    await r.press(find.text('Создать стол'));
    await r.press(find.byKey(const Key('people-6')));
    await r.press(find.text('Открыть стол'));
    for(int i=1;i<=5;i++){await r.hello('p$i');}
    for(int i=1;i<=5;i++){await r.approve('p$i',r.key);}
    final agreed=r.key;
    await r.event('p1','lost');
    await r.hello('old',modern:false);
    expect(r.sent.where((e)=>e.$1=='old'),isEmpty);
    expect(r.key,isNot(agreed));
    final current=r.key;
    await r.event('old','lost');
    expect(r.key,current);
    await r.hello('p1');
    for(int i=1;i<=5;i++){await r.approve('p$i',r.key);}
    await r.press(find.text('Раздать карты'));
    expect(r.engine.creates,1);
    await r.guest('p2','lift',{'target':2});
    await r.guest('p2','unfold');
    expect(r.sent.where((e)=>e.$2.containsKey('card')||e.$2.containsKey('watch')),isEmpty);
    await r.leave();
  });
  testWidgets('A failed verification hides the candidate and incomplete rules time out',(t)async{
    final r=_Radio(t);
    await r.start();
    await r.press(find.text('Присоединиться'));
    await r.event('q','device');
    await r.event('q','service');
    await r.event('q','noService');
    expect(find.text('q'),findsNothing);
    await r.event('q','service');
    await r.event('q','scanDone');
    await r.press(find.text('q'));
    await r.event('q','checking');
    await r.event('q','unverified');
    expect(find.textContaining('Не удалось проверить'),findsOneWidget);
    expect(r.sent,isEmpty);
    expect(find.text('q'),findsNothing);
    await r.press(find.text('Другие устройства'));
    await r.press(find.text('q'));
    await r.event('q','connected');
    await r.event('q','data',{'type':'welcome','room':'0'*32,'version':1,'club':3});
    await t.pump(const Duration(seconds:13));
    expect(find.textContaining('Стол не отвечает'),findsOneWidget);
    expect(find.text('Готов к игре'),findsNothing);
    await r.leave();
  });
  testWidgets('Guest confirmation binds the displayed rules even after remote edits',(t)async{
    final r=_Radio(t);
    await r.start();
    await r.press(find.text('Присоединиться'));
    await r.event('p','device');
    await r.event('phone','device');
    expect(find.text('phone'),findsNothing);
    await r.event('p','service');
    await r.event('p','scanDone');
    expect(find.text('Обнаружена служба игры'),findsOneWidget);
    expect(find.text('phone'),findsNothing);
    await r.press(find.text('p'));
    await r.event('p','connected');
    final room='0'*32;
    await r.event('p','data',{'type':'welcome','room':room,'version':1,'club':3});
    final offer={...nearbyOffer(room,2),'key':'rule1','accepted':true};
    await r.event('p','data',offer);
    expect(find.text('Вы · Игрок 2'),findsOneWidget);
    final ready=find.ancestor(of:find.text('Готов к игре'),matching:find.byWidgetPredicate((w)=>w is FilledButton));
    expect(ready,findsOneWidget);
    final callback=t.widget<FilledButton>(ready).onPressed!;
    final changed={...offer,'key':'rule2','peek':true};
    await r.event('p','data',changed);
    callback();
    await t.pump();
    expect(r.sent.where((e)=>e.$2['type']=='consent'),isEmpty);
    await r.press(ready);
    await r.event('p','data',changed);
    expect(find.text('Вы готовы'),findsOneWidget);
    await r.leave();
  });

  testWidgets('Corner asks for a face only after pulling and closes on cancel',(t)async{
    final actions=<String>[];
    await t.pumpWidget(MaterialApp(home:NetworkCorner(name:'Игрок 3',card:null,
      onLift:()=>actions.add('lift'),onReveal:()=>actions.add('unfold'),onClose:()=>actions.add('close'))));
    final corner=find.byKey(const Key('nearby-corner'));
    final touch=await t.startGesture(t.getBottomRight(corner)-const Offset(15,15));
    await t.pump();
    expect(actions,['lift']);
    await touch.moveBy(const Offset(-110,-110));
    await t.pump();
    expect(actions,['lift','unfold']);
    await touch.cancel();
    await t.pump();
    expect(actions.last,'close');
  });
  testWidgets('Reduced motion marks the moving hand without leaving a ticker at large type',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,640);
    addTearDown(t.view.reset);
    final view=board(viewer:2)..['_stir']=2;
    view['game']['hand']=List.generate(10,(i)=>i);
    await t.pumpWidget(MaterialApp(home:Scaffold(body:MediaQuery(
        data:const MediaQueryData(size:Size(320,640),disableAnimations:true,textScaler:TextScaler.linear(1.45)),
        child:LiveTable(state:view,busy:false,send:(_)=>fail('Spectator move'))))));
    await t.pumpAndSettle(const Duration(milliseconds:100),EnginePhase.sendSemanticsUpdate,const Duration(seconds:3));
    expect(find.bySemanticsLabel(RegExp('Карты шевелятся')),findsOneWidget);
    expect(t.takeException(),isNull);
    expect(t.binding.hasScheduledFrame,false);
  });
}
