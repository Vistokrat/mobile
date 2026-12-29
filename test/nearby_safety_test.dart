import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'live_table_test.dart' show state;
import 'nearby_fixture.dart';

class _Log extends ClientLog {
  _Log():super(Directory.current);
  @override
  void write(String kind,{String? token,Object? error,StackTrace? stack,Data? meta}){
    events.add({'kind':kind});
  }
}

class _Host implements Engine {
  @override
  final log = _Log();
  int acts=0;
  bool timed=false;
  @override
  Future<Data> call(Data command) async {
    if(command['op']=='new')timed=command['timed']==true;
    if(command['op']=='act')acts++;
    final view=state(actor:1,humans:3);
    view['history']=<Data>[];
    if(timed)view.addAll({'reserves':[300000,300000,300000],'elapsed_ms':0});
    if(command['op']=='table'){
      final seat=command['seat'];
      view['viewer']=seat;
      if(seat!=1){
        view['game']['actions']=[];
        view['game']['hand']=[];
      }
    }
    return {'rev':1+acts,'state':view};
  }
}

void main(){
  test('Nearby applies club and dummy options only to matching seat counts',(){
    final preset=<String,dynamic>{'profile':'gdansk','progress':[2,4,6]};
    final variants=<String,dynamic>{'clubFourProgress':[2,4,6,8]};
    expect(nearbyRules(preset,variants,2,true)['no_dummy'],true);
    expect(nearbyRules(preset,variants,2,false).containsKey('no_dummy'),isFalse);
    expect(nearbyRules(preset,variants,4,false)['progress'],[2,4,6,8]);
    expect(nearbyRules(preset,variants,5,false)['progress'],[2,4,6]);
    expect(preset.containsKey('no_dummy'),false);
  });
  for(final timed in [false,true]){
  testWidgets('Only a current move from the correct radio link reaches the engine once, timer $timed', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(412,960);
    addTearDown(t.view.reset);
    const channel=MethodChannel('preferans/nearby');
    final messenger=t.binding.defaultBinaryMessenger;
    final sent=<Data>[];
    messenger.setMockMethodCallHandler(channel,(call)async{
      if(call.method=='send')sent.add(jsonDecode(call.arguments['data']) as Data);
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(channel,null));
    Future<void> radio(String peer, [String? data])async{
      final event={'kind':data==null?'connected':'data','peer':peer,'data':data};
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('event',event)),(result){
          channel.codec.decodeEnvelope(result!);
        });
      await t.pump();
    }
    final host=_Host();
    await t.pumpWidget(MaterialApp(home:Nearby(engine:host,variants:const {},presets:const [
      nearbySochi,
    ])));
    await t.tap(find.text('Создать стол'));
    await t.pumpAndSettle();
    if(timed){
      await t.ensureVisible(find.byKey(const Key('turn-clock')));
      await t.tap(find.byKey(const Key('turn-clock')));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    for(final peer in ['one','two']){
      await radio(peer);
      await radio(peer,jsonEncode({'type':'hello','version':1,'club':3,'room':null,if(timed)'clock':true}));
    }
    final room=sent.first['room'];
    await t.pumpAndSettle();
    final key=sent.lastWhere((m)=>m['type']=='rules')['key'];
    for(final peer in ['one','two']){
      await radio(peer,jsonEncode({'type':'consent','key':key,'room':room}));
    }
    await t.tap(find.text('Раздать карты'));
    await t.pumpAndSettle();
    final move={'type':'move','rev':1,'room':room,'id':'card:16'};
    if(timed){
      final ready={'type':'ready','rev':1,'room':room};
      await radio('two',jsonEncode(ready));
      await radio('one',jsonEncode({...ready,'rev':0}));
      await radio('one',jsonEncode({...ready,'room':'another'}));
      await radio('one',jsonEncode(move));
      expect(host.acts,0);
      expect(sent.where((m)=>m['type']=='clock'),isEmpty);
      await radio('one',jsonEncode(ready));
      await t.pump();
      expect(sent.last['running'],true);
    }
    await radio('two',jsonEncode(move));
    await radio('one',jsonEncode({...move,'room':'another'}));
    await radio('one',jsonEncode({...move,'seat':2}));
    await radio('one','{');
    expect(host.acts,0);
    expect(host.log.events.single['kind'],'nearby.invalid');
    await radio('one',jsonEncode(move));
    await radio('one',jsonEncode(move));
    expect(host.acts,1);
    expect(sent.last['type'],'wait');
    expect(t.takeException(),isNull);
    await t.pumpWidget(const SizedBox());
  });
  }
}
