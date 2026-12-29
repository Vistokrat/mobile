import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/application.dart';
import 'package:preferans/bridge/frb_generated.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/live_table.dart';
import 'live_table_test.dart' show state;

Data turn(int revision) => {
  'rev':revision,'game':'clock-test','state':{
    ...state(), '_rev':revision,'reserves':[0], 'elapsed_ms':revision==1?19999:0,
    'closed':false,'bot':false,'mode':'digital','balances':[0,0,0],
  },
};

class _ClockEngine implements Engine {
  @override
  final log=ClientLog(Directory.current);
  final attempts=<Data>[];
  @override
  Future<Data> call(Data command)async {
    attempts.add(command);
    if(attempts.length==1)throw const EngineFailure('Запись прервана');
    return turn(2);
  }
}

void main(){
  testWidgets('Resuming at the deadline commits one real Rust decision and restores control',(t)async{
    final folder=Directory('build/test_native/${uniqueId()}')..createSync(recursive:true);
    final engine=(await t.runAsync(()=>Engine.start(testFolder:folder,
      library:File('../engine/target/debug/preferans_engine.dll').absolute.path)))!;
    addTearDown(()async{
      await engine.log.flush();
      RustLib.dispose();
      for(final file in folder.listSync().whereType<File>()){file.deleteSync();}
      folder.deleteSync();
    });
    final id=uniqueId();
    Future<Data> call(Data request)async=>(await t.runAsync(()=>engine.call({...request,'game':id})))!;
    await call({'op':'new','rev':0,'humans':1,'dealer':2,'manual':false,'timed':true,
      'names':['Лев','Анна','Игорь'],'rules':{'profile':'sochi','blind':true}});
    await call({'op':'clock_save','rev':1,'elapsed_ms':319999});
    final loaded=await call({'op':'load'});
    await t.pumpWidget(MaterialApp(home:MatchScreen(engine:engine,initial:loaded,
      presets:const [],variants:const {})));
    for(int i=0;i<100;i++){
      await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
      await t.pump(const Duration(milliseconds:100));
      if(t.widget<LiveTable>(find.byType(LiveTable)).state['_rev']==3)break;
    }
    await t.pump(const Duration(milliseconds:500));
    final table=t.widget<LiveTable>(find.byType(LiveTable));
    expect(table.state['_rev'],3);
    expect(table.state['game']['actor'],0);
    expect(table.state['game']['hand'],hasLength(10));
    expect(table.clock!.reserve,0);
    expect(table.clock!.running,isTrue);
    expect(table.clock!.free,greaterThan(0));
    expect((await call({'op':'replay'}))['verified'],3);
    await t.pumpWidget(const SizedBox());
  },skip:!Platform.isWindows);

  testWidgets('deadline tap and failed timeout retry share one token and one revision',(t)async{
    final engine=_ClockEngine();
    await t.pumpWidget(MaterialApp(home:MatchScreen(engine:engine,initial:turn(1),
      presets:const [],variants:const {})));
    final table=t.widget<LiveTable>(find.byType(LiveTable));
    await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
    expect(table.clock!.expired,isTrue);
    table.send({'op':'act','id':'card:9'});
    table.clock!.sample();
    await t.pump(const Duration(milliseconds:250));
    expect(engine.attempts.single['op'],'timeout');
    expect(engine.attempts.single['elapsed_ms'],20000);
    await t.tap(find.text('Повторить автоход'));
    await t.pump();
    await t.pump(const Duration(milliseconds:500));
    expect(engine.attempts,hasLength(2));
    expect(engine.attempts.last,engine.attempts.first);
    expect(engine.attempts.last['token'],isNotEmpty);
    expect(table.clock!.boundTo(2),isTrue);
    expect(table.clock!.running,isTrue);
    await t.pumpWidget(const SizedBox());
  });
}
