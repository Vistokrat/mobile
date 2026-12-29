import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/bridge/frb_generated.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Clock checkpoints keep their request ID across retries', () {
    const original = <String,dynamic>{'op':'clock_save','elapsed_ms':27000};
    final first = prepareClockSave(original);
    expect(first['token'], isA<String>().having((v)=>v.length,'length',32));
    expect(first['elapsed_ms'],original['elapsed_ms']);
    expect(original.containsKey('token'), isFalse);
    expect(prepareClockSave({...first}), equals(first));
    expect(prepareClockSave(original)['token'], isNot(first['token']));
    const move = <String,dynamic>{'op':'act'};
    expect(prepareClockSave(move),same(move));
  });
  test('FRB → Rust → SQLite: deal, invalid action, manual book, replay',()async{
    final folder=Directory('build/test_native/${uniqueId()}')..createSync(recursive:true);
    final engine=await Engine.start(testFolder:folder,
      library:File('../engine/target/debug/preferans_engine.dll').absolute.path);
    addTearDown(()async{
      await engine.log.flush();
      RustLib.dispose();
      for(final file in folder.listSync().whereType<File>()){file.deleteSync();}
      folder.deleteSync();
    });
    final versions = await engine.call({'op':'compatibility'});
    expect('v${versions['engine']}', File('engine.rev').readAsStringSync().trim());
    expect(versions['rules_version'], 1);
    final catalog=await engine.call({'op':'catalog'});
    final presets=catalog['profiles'];
    expect(catalog['variants']['peterHard']['starts'],[6,7,8]);
    expect(catalog['variants']['clubFourProgress'],[2,4,6,8]);
    expect(presets.length,5);
    final room=uniqueId();
    final currentRoom=await engine.call({'op':'new','rules':presets.first,'manual':false,
      'names':['Лев','Мария'],'dealer':0,'humans':2,'game':room,'rev':0});
    final host=(await engine.call({'op':'table','game':room,'seat':0}))['state'];
    final guest=(await engine.call({'op':'table','game':room,'seat':1}))['state'];
    expect(host['game']['actions'],isEmpty);
    expect(guest['game']['actions'],isNotEmpty);
    expect(guest['game']['hand'],hasLength(10));
    expect(validTable(guest),isTrue);
    expect(validTable({...guest,'active':[0,0]}),isFalse);
    expect(validTable({...guest,'active':[]}),isFalse);
    final closing=<String,dynamic>{...guest,'game':null,
      'final_trick':<String,dynamic>{'winner':0,'cards':[
        {'seat':1,'card':3},{'seat':0,'card':4},<String,dynamic>{'seat':2,'card':2}]}};
    expect(validTable(closing),isTrue);
    closing['final_trick']['cards'][2]['seat']=2.0;
    expect(validTable(closing),isFalse);
    closing['final_trick']['cards'][2]['seat']=2;
    closing['final_trick']['cards'][0]['card']=4;
    expect(validTable(closing),isFalse);
    closing['final_trick']['cards'][0]['card']=32;
    expect(validTable(closing),isFalse);
    expect(guest.containsKey('solo_hand'),isFalse);
    expect(validTable({...guest,'game':{...guest['game'] as Data,'table':[{'seat':1,'card':32}]}}),isFalse);
    expect(host['game']['hand'],hasLength(10));
    expect((host['game']['hand'] as List).toSet().intersection((guest['game']['hand'] as List).toSet()),isEmpty);
    final turn=currentRoom['state']['game'] as Data;
    final packet=<String,dynamic>{'type':'move','rev':1,'id':'pass','seat':1};
    expect(acceptsMove(packet,1,1,turn),isTrue);
    expect(acceptsMove(packet,0,1,turn),isFalse);
    expect(acceptsMove(packet,1,2,turn),isFalse);
    expect(acceptsMove({...packet,'id':'close'},1,1,turn),isFalse);
    final move=<String,dynamic>{'type':'move','rev':1,'id':'pass','room':'local'};
    expect(validGuestMove(move,'local',1,1,turn),isTrue);
    expect(validGuestMove(move,'other',1,1,turn),isFalse);
    expect(validGuestMove(move,'local',0,1,turn),isFalse);
    expect(validGuestMove(move,'local',1,2,turn),isFalse);
    expect(validGuestMove({...move,'seat':0},'local',1,1,turn),isFalse);
    expect(displayDeviceName('  A\u202eB\nC '),'A B C');
    final projection=peerView({...guest,'debug':'extra','game':{
      ...guest['game'] as Data,'all_hands':host['game']['hand']}},1);
    expect(projection.containsKey('debug'),isFalse);
    expect(projection['game'].containsKey('all_hands'),isFalse);
    expect(()=>peerView(host,1),throwsFormatException);
    expect(()=>peerView({...guest,'solo_hand':[2]},1),throwsFormatException);
    expect(validTable(projection),isTrue);
    Data proposal(String phase,List<int> counts)=>peerView({...guest,'game':{
      ...guest['game'] as Data,'phase':phase,'proposed':counts}},1);
    expect(projection['game'].containsKey('proposed'),isFalse);
    expect(proposal('vote',[7,3])['game']['proposed'],[7,3]);
    expect(validTable(proposal('claim',[6,3])),isTrue);
    expect(validTable(proposal('vote',[7,3])),isTrue);
    expect(validTable(proposal('vote',[6,3])),isFalse);
    expect(validTable(proposal('vote',[8,3])),isFalse);
    expect(validTable(proposal('claim',[3,-1])),isFalse);
    expect(validTable(proposal('claim',[7,3])),isFalse);
    for(final changes in <Data>[
      {'actions':[{'id':'pass','label':23}]},
      {'tricks':[6,5]}, {'hand':[1,1]}, {'lead':2.0}, {'last':[null]},
      {'bids':[{'seat':4,'label':'Пас'}]}, {'playing':'x'}, {'open':[null]},
    ]){
      expect(validTable({...guest,'game':{...guest['game'] as Data,...changes}}),isFalse);
    }
    expect(validTable({...guest,'history':[{'dealer':0}]}),isFalse);
    await auditTable(engine,projection);
    // Both players have the same invented credit. Mean settlement is still zero.
    await expectLater(auditTable(engine,{...projection,
      'ledger':{...projection['ledger'] as Data,'pool':[4,4]}}),
      throwsA(isA<EngineFailure>()));
    await expectLater(auditTable(engine,{...projection,'closed':true}),
      throwsA(isA<EngineFailure>()));
    expect(validTable({...guest,'active':[0,1]}),isFalse);
    await expectLater(auditTable(engine,{...projection,'balances':[120,-120]}),
      throwsA(isA<EngineFailure>()));
    await expectLater(auditTable(engine,{...projection,
      'ledger':{...projection['ledger'] as Data,'whists':[[1,0],[0,0]]}}),
      throwsA(isA<EngineFailure>()));
    expect((await engine.call({'op':'load','game':room}))['rev'],1);
    engine.log.write('nearby.invalid',token:'untrusted-value',
      meta:{'hand':'private-fixture','peer':'device-fixture','rev':'not-a-number'});
    await engine.log.flush();
    final journal=File('${folder.path}/client.jsonl').readAsStringSync();
    for(final value in ['private-fixture','device-fixture','not-a-number','untrusted-value','Мария']){
      expect(journal,isNot(contains(value)));
    }
    await expectLater(engine.call({'op':'table','game':room,'seat':2}),throwsA(isA<EngineFailure>()));
    expect((await engine.call({'op':'replay','game':room}))['verified'],1);
    // Exercise the real wire projection, including the fourth card on all-pass.
    for(int n=2;n<=6;n++){
      final game=uniqueId();
      var r=await engine.call({'op':'new','rules':presets.first,'manual':false,
        'names':[for(int i=1;i<=n;i++)'Seat $i'],'dealer':0,'humans':n,'game':game,'rev':0});
      bool indicator=false;
      for(int step=0;step<48;step++){
        final snapshot=await engine.call({'op':'table','game':game,'seat':1});
        final view=jsonDecode(jsonEncode(peerView(snapshot['state'],1))) as Data;
        expect(validTable(view),isTrue,reason:'n=$n step=$step phase=${view['game']?['phase']}');
        if(n>=4 && step==0){
          final earned=[1,1,...List.filled(n-2,0)];
          Data proposed(int dealer)=>{...view,'game':<String,dynamic>{
            ...view['game'] as Data,'phase':'claim','tricks':earned,
            'proposed':[dealer,2,...List.filled(n-2,0)]}};
          expect(validTable(proposed(1)),true);
          expect(validTable(proposed(2)),false);
          expect(validTable(proposed(0)),false);
        }
        await auditTable(engine,view);
        final current=r['state']['game'];
        if(current==null)break;
        if(current['last'].length==4)indicator=true;
        final actions=current['actions'] as List;
        final action=actions.firstWhere((a)=>current['phase']=='bid'?a['id']=='pass':a['card']!=null);
        r=await engine.call({'op':'act','game':game,'rev':r['rev'],'id':action['id']});
      }
      expect(r['state']['game'],isNull);
      expect(indicator,n>2);
      final end=(await engine.call({'op':'table','game':game,'seat':1}))['state'] as Data;
      await auditTable(engine,end);
      final entry=end['history'].single as Data;
      final altered={...entry,'notes':['Другая запись']};
      await expectLater(auditTable(engine,{...end,'history':[altered]}),throwsFormatException);
      expect(()=>restoreNearbyHistory({...end,'history':[altered]},end),throwsFormatException);
      expect(()=>restoreNearbyHistory({...end,'history':[]},end),throwsFormatException);
      await expectLater(auditTable(engine,{...end,'history':[{...entry,'dealer':1}]}),
        throwsA(isA<EngineFailure>()));
      final changed=[for(final points in end['ledger']['mountain']) points+1];
      await expectLater(auditTable(engine,{...end,
        'ledger':{...end['ledger'] as Data,'mountain':changed}}),
        throwsA(isA<EngineFailure>()));
    }
    // A long table must continue from locally verified chunks, with no
    // network-provided carry. A failed last entry must fail the entire sheet.
    final longGame=<String,dynamic>{...projection,'rules':{...projection['rules'] as Data,
      'profile':'gdansk','target':20,'zero':'none','progress':[1],'starts':[6]},
      'deal':66,'dealer':1,'active':[0,1],
      'history':[for(int i=0;i<65;i++)<String,dynamic>{'dealer':i%2,'notes':[],'actions':[],
        'result':{'kind':'pass','level':0,'suit':0,'whist':[],
          'finish':'played','tricks':[5,5],'multiplier':1}}]};
    expect(validTable(longGame),isTrue);
    await auditTable(engine,longGame);
    final delta=nearbySnapshot(longGame,1);
    expect(delta['historyFrom'],64);
    expect(delta['history'],hasLength(1));
    expect(()=>restoreNearbyHistory({...delta},projection),throwsFormatException);
    final prior=<String,dynamic>{...longGame,'deal':65,'dealer':0,'active':[1,0],
      'history':(longGame['history'] as List).take(64).toList()};
    expect(validTable(prior),isTrue);
    restoreNearbyHistory(delta,prior);
    expect(delta['history'],longGame['history']);
    await auditTable(engine,delta,previous:prior);
    final delayed={...prior,'deal':63,'history':(prior['history'] as List).take(62).toList()};
    expect(validTable(delayed),isTrue);
    final catchUp=nearbySnapshot(longGame,1,accepted:62);
    expect(catchUp['history'],hasLength(3));
    restoreNearbyHistory(catchUp,delayed);
    expect(validTable(catchUp),isTrue);
    expect(catchUp['history'],longGame['history']);
    await auditTable(engine,catchUp,previous:delayed);
    restoreNearbyHistory(nearbySnapshot(longGame,1),longGame);
    longGame['history'].last['result']['tricks']=[5,6];
    await expectLater(auditTable(engine,longGame),throwsA(isA<EngineFailure>()));
    final digital=uniqueId();
    var current=await engine.call({'op':'new','rules':presets[0],'manual':false,
      'names':['Alice','Bot 1','Bot 2'],'dealer':2,'humans':1,'game':digital,'rev':0});
    expect(current['state']['game']['phase'],'bid');
    await expectLater(engine.call({'game':digital,'op':'act','rev':1,'id':'card:44'}),
        throwsA(isA<EngineFailure>()));
    for(int i=0;i<100 && current['state']['game']!=null;i++){
      final s=current['state'];
      final List a=s['game']['actions'];
      if(s['bot']){
        expect(s['game']['hand'],isEmpty);
      }
      current=await engine.call({'game':digital,'rev':current['rev'],
        if(s['bot']) 'op':'bot' else ...{'op':'act','id':a.first['id']}});
    }
    expect(current['state']['game'],isNull);
    expect(current['state']['history'],hasLength(1));
    expect((await engine.call({'op':'replay','game':digital}))['verified'],current['rev']);
    final paper=uniqueId();
    await engine.call({'op':'new','rules':presets[0],'manual':true,
      'names':['Alice','Bob','Cat'],'dealer':2,'humans':3,'game':paper,'rev':0});
    final cmd={'game':paper,'op':'record','token':uniqueId(),'rev':1,'penalties':[0,0,0],
      'row':{'kind':'play','declarer':0,'whist':[1,2],'finish':'played','level':6,
        'multiplier':1,'tricks':[6,2,2],'suit':3}};
    await engine.call({...cmd,'preview':true});
    expect((await engine.call({'op':'load','game':paper}))['rev'],1);
    current=await engine.call(cmd);
    expect(current['state']['balances'],[640,-320,-320]);
    expect((await engine.call(cmd))['rev'],2);
    await engine.call({'game':paper,'op':'switch','rules':presets[1],'rev':2});
    current=await engine.call({...cmd,'token':uniqueId(),'rev':3});
    expect(current['state']['total'],[1920,-960,-960]);
    expect((await engine.call({'op':'replay','game':paper}))['verified'],4);
    final report=await engine.call({'op':'logs'});
    final log=jsonEncode(report);
    expect(log,isNot(contains('Alice')));
    expect(log,isNot(contains('card:44')));
    expect(log,contains('rejected'));
    expect(jsonEncode(engine.log.events),isNot(contains('Alice')));
  },skip:!Platform.isWindows?'Requires Windows host library':false);
}
