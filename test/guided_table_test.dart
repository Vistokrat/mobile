import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/application.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/main.dart';
import 'live_table_test.dart' show state;

Data board({int revision=1, int deal=1}) => {
  ...state(), 'deal':deal, '_rev':revision, 'mode':'live', 'draft':[],
  'closed':false,'bot':false,
};

class _NoLog implements ClientLog {
  @override
  void write(String kind,{String? token,Object? error,StackTrace? stack,Data? meta}) {}
  @override
  Never noSuchMethod(Invocation i)=>throw StateError(i.memberName.toString());
}

class _Storage implements Engine {
  @override
  final ClientLog log = _NoLog();
  Data book={'selected':'main','language':'ru','items':<String,dynamic>{'main':<String,dynamic>{
    'name':'Бот 1','learning':true,'lessons':<String,dynamic>{
      'version':1,'step':15,'answer':null,'retry':false,'attempts':[2,1,1,1,1],
    },
  }}};
  final games=<Data>[];
  Data? created;
  bool failAfterCreation=true;
  @override
  Future<Data> call(Data command)async {
    switch (command['op']) {
      case 'catalog':
        return {'players':book,'games':games,'profiles':[<String,dynamic>{'profile':'sochi'}],
          'variants':<String,dynamic>{}};
      case 'players':
        if (games.isNotEmpty && failAfterCreation) throw const EngineFailure('write failed');
        book=command['players'];
        return {'saved':true};
      case 'new':
        created=command;
        games.add({'id':command['game'],'profile':'sochi','closed':false,'manual':false,'deal':1});
        return {'game':command['game'],'rev':1,'state':board()};
      case 'load':
        return {'game':command['game'],'rev':2,'state':board(revision:2,deal:2)};
      case 'act':
        return {'game':command['game'],'rev':3,'state':board(revision:3,deal:2)};
      case 'cancel':
        games.removeWhere((g)=>g['id']==command['game']);
        return {'cancelled':true};
      default: throw StateError('Unexpected move ${command["op"]}');
    }
  }
}

void main(){
  testWidgets('Immediate cancellation after a failed profile write cannot revive the quiz',(t)async{
    final e=_Storage();
    Future<void> tap(Finder f)async{
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }
    Future<void> cancel()async{
      await tap(find.byTooltip('Меню партии'));
      await tap(find.text('Отменить партию'));
      await tap(find.text('Отменить партию'));
    }
    await t.pumpWidget(PreferansApp(engine:e));
    await t.pumpAndSettle();
    await tap(find.text('Играть с ботами'));
    await cancel();
    expect(e.games,hasLength(1));
    expect(find.textContaining('Партия осталась на месте'),findsOneWidget);
    e.failAfterCreation=false;
    await cancel();
    expect(e.games,isEmpty);
    expect(e.book['items']['main']['lessons'],isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(PreferansApp(engine:e));
    await t.pumpAndSettle();
    expect(find.text('Играть с ботами'),findsNothing);
    expect(find.text('Новая игра'),findsOneWidget);
  });

  testWidgets('Only legal cards glow and an illegal tap cannot send a move',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final calls=<Data>[];
    Future<void> show(Data data,{bool coaching=true,bool mirror=false,bool paused=false})async {
      await t.pumpWidget(MaterialApp(home:Scaffold(
        body:MediaQuery(data:const MediaQueryData(size:Size(320,600),textScaler:TextScaler.linear(1.45)),
        child:LiveTable(state:data,send:calls.add,busy:false,mirror:mirror,paused:paused,coach:coaching)))));
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
    }
    Finder key(String k)=>find.byKey(Key(k));
    final data=board();
    await show(data);
    expect(key('coach-card-9'),findsOneWidget);
    expect(key('coach-card-0'),findsNothing);
    expect(find.textContaining('Ответьте в масть'),findsOneWidget);
    await t.ensureVisible(key('live-card-0'));
    await t.tap(key('live-card-0'));
    await t.pumpAndSettle();
    expect(key('coach-line'),findsOneWidget);
    expect(calls,isEmpty);
    await show(data,coaching:false);
    expect(key('coach-line'),findsNothing);
    await show(data,paused:true);
    expect(key('coach-line'),findsNothing);
    await show(data,mirror:true);
    expect(key('coach-line'),findsNothing);
    await show({...board(),'viewer':0});
    expect(key('coach-line'),findsNothing);
    await show({...board(),'reserves':[300000]});
    expect(key('coach-line'),findsNothing);
    final later=board(revision:2,deal:2);
    await show(later);
    expect(key('coach-line'),findsNothing);
    await t.ensureVisible(key('coach-ask'));
    await t.tap(key('coach-ask'));
    await t.pumpAndSettle();
    expect(key('coach-card-9'),findsOneWidget);
    await show(board(revision:3,deal:2));
    expect(key('coach-line'),findsNothing);
    expect(calls,isEmpty);
  });

  testWidgets('A committed coached game survives interruption without duplicate creation',(t)async{
    final e=_Storage();
    Future<void> boot()async{
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(PreferansApp(engine:e));
      await t.pumpAndSettle();
    }
    await boot();
    expect(e.games,isEmpty);
    final play=find.text('Играть с ботами');
    await t.ensureVisible(play);
    await t.tap(play);
    await t.tap(play);
    await t.pumpAndSettle();
    expect(e.created!['ai_v1'],[0,0]);
    expect(e.created!['timed'],false);
    expect(e.created!['humans'],1);
    expect(e.created!['rules']['profile'],'sochi');
    expect((e.created!['names'] as List).toSet(),hasLength(3));
    expect(e.games,hasLength(1));
    expect(find.byType(MatchScreen),findsOneWidget);
    expect(find.byKey(const Key('coach-line')),findsOneWidget);
    await boot();
    expect(find.textContaining('Не удалось открыть список партий'),findsOneWidget);
    expect(play,findsNothing);
    e.failAfterCreation=false;
    await boot();
    expect(play,findsNothing);
    expect(e.book['items']['main']['startingLesson'],isNull);
    expect(e.book['items']['main']['learning'],false);
    Future<void> tap(Finder f)async{
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }
    await tap(find.text('Продолжить игру'));
    expect(find.byKey(const Key('coach-ask')),findsOneWidget);
    await tap(find.byKey(const Key('coach-toggle')));
    expect(find.byKey(const Key('coach-line')),findsNothing);
    await boot();
    await tap(find.text('Продолжить игру'));
    expect(find.byKey(const Key('coach-line')),findsNothing);
    await tap(find.byKey(const Key('coach-toggle')));
    expect(find.byKey(const Key('coach-line')),findsOneWidget);
    await tap(find.byKey(const Key('live-card-9')));
    await tap(find.byKey(const Key('live-confirm')));
    expect(find.byKey(const Key('coach-line')),findsNothing);
    expect(find.byKey(const Key('coach-ask')),findsOneWidget);
    expect(e.games,hasLength(1));
    e.games.clear();
    await boot();
    expect(play,findsNothing);
    expect(find.text('Новая игра'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}
