import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/guide.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/bridge/frb_generated.dart';

void main() {
  test('Every challenge has one solution, one legal miss and one revoke per hand', () {
    const ranks = ['7','8','9','10','В','Д','К','Т'];
    const suits = ['♠','♣','♦','♥'];
    expect(practicePuzzles.map((p)=>p.id).toSet().length,practicePuzzles.length);
    for (final p in practicePuzzles) {
      final cards = [...p.table, ...p.hand, ...?p.partner];
      expect(cards.toSet().length,cards.length);
      expect(cards.every((card)=>suits.contains(card.characters.last) &&
          ranks.contains(card.substring(0,card.length-1))),isTrue);
      final lead = cards.first.characters.last;
      final moves = <String>[];
      if(p.defending) expect(p.mistake([],p.partner!.first),isNotNull);
      for(final hand in [p.hand,if(p.defending)p.partner!]) {
        expect(p.options(moves),hand);
        final winning = [...p.table,...moves].map((c)=>ranks.indexOf(
            c.substring(0,c.length-1))).reduce((a,b)=>a>b?a:b);
        final legal = hand.where((id)=>id.endsWith(lead));
        expect(legal,hasLength(2));
        final low = legal.singleWhere((id)=>ranks.indexOf(id.substring(0,id.length-1))<winning);
        final high = legal.singleWhere((id)=>id!=low);
        final revoke = hand.singleWhere((id)=>!id.endsWith(lead));
        expect(p.mistake(moves,revoke),contains('запрещён'));
        expect(p.mistake(moves,high),contains('допустим'));
        expect(p.mistake(moves,low),isNull);
        moves.add(low);
      }
      expect(p.options(moves),isEmpty);
      expect(p.mistake(moves,moves.first),isNotNull);
      expect([...p.table,...moves],hasLength(3));
      expect(p.table,contains(p.winner([...p.table,...moves])));
    }
  });

  test('Daily exercise is stable locally and rotates through month boundaries', () {
    final day = DateTime(2026,12,31);
    expect(dailyPuzzle(day),dailyPuzzle(DateTime(2026,12,31,23,59)));
    expect(dailyPuzzle(day),isNot(dailyPuzzle(DateTime(2027))));
    expect(List.generate(practicePuzzles.length,(i)=>dailyPuzzle(
      DateTime(2026,12,31+i))).toSet(),practicePuzzles.toSet());
  });

  testWidgets('A solved daily exercise reopens without a second profile credit', (t) async {
    final today = dailyPuzzle(DateTime.now());
    await t.pumpWidget(MaterialApp(home:Guide(
      exercise: const SizedBox(),
      onFinish: () => fail('Unexpected tutorial finish'),
      solved: {today.id,'unrelated-task'},
      onSolved: (_) => fail('Duplicate credit'),
    )));
    await t.scrollUntilVisible(find.byKey(const Key('daily-puzzle')), 200);
    await t.pumpAndSettle();
    expect(find.text('Решено 1 из 6'), findsOneWidget);
    await t.tap(find.byKey(const Key('daily-puzzle')));
    await t.pumpAndSettle();
    final moves = <String>[];
    while (today.options(moves).isNotEmpty) {
      final card = today.options(moves).singleWhere((id)=>today.mistake(moves,id)==null);
      final choice = find.byKey(ValueKey('lesson-$card'));
      await t.ensureVisible(choice);
      await t.tap(choice);
      await t.pumpAndSettle();
      moves.add(card);
    }
    expect(find.text('Задача решена'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Both open hands, illegal move, alternate play and one credit at large type',(t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final solved = <String>[];
    await t.pumpWidget(MaterialApp(
      builder:(context, child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
        textScaler:const TextScaler.linear(1.5)),child:child!),
      home:Guide(exercise:const SizedBox(), onFinish:()=>fail('lesson'),
        onSolved:solved.add),
    ));
    Future<void> tap(Finder f)async{
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
    }
    Future<void> card(String id)=>tap(find.byKey(ValueKey('lesson-$id')));
    await t.scrollUntilVisible(find.text('Все задачи'), 250);
    await t.pumpAndSettle();
    await tap(find.text('Все задачи'));
    await tap(find.byKey(const ValueKey('catch-clubs')));
    await card('7♣');
    expect(find.text('Ваш ход'),findsOneWidget);
    await card('7♥');
    expect(find.textContaining('Ход запрещён'),findsOneWidget);
    await card('Д♣');
    expect(find.textContaining('Ход допустим'),findsOneWidget);
    await card('8♣');
    expect(find.text('Теперь ход за Анну'),findsOneWidget);
    await card('К♣');
    expect(solved,isEmpty);
    await card('7♣');
    expect(solved,['catch-clubs']);
    await tap(find.text('А если сыграть Д♣?'));
    expect(find.textContaining('Лев уходит'),findsOneWidget);
    await tap(find.text('Решить ещё раз'));
    await card('8♣');
    await card('7♣');
    expect(solved,['catch-clubs']);
    await tap(find.text('К задачам'));
    expect(find.text('Все задачи'),findsOneWidget);
  });

  test('Default convention examples match a record made through the Rust engine', () async {
    final folder=Directory('build/test_native/${uniqueId()}')..createSync(recursive:true);
    final engine=await Engine.start(testFolder:folder,
      library:File('../engine/target/debug/preferans_engine.dll').absolute.path);
    addTearDown(()async {
      await engine.log.flush();
      RustLib.dispose();
      for(final file in folder.listSync().whereType<File>()) { file.deleteSync(); }
      folder.deleteSync();
    });
    final presets=(await engine.call({'op':'catalog'}))['profiles'] as List;
    expect(presets.map((p)=>p['profile']).toSet(),{'sochi','peter','rostov','nk','gdansk'});
    for(final preset in presets) {
      final id=uniqueId();
      await engine.call({'op':'new','rules':preset,'manual':true,'game':id,
        'names':['Вы','Лев','Анна'],'dealer':2,'humans':3,'rev':0});
      final result=await engine.call({'op':'record','game':id,'rev':1,
        'penalties':[0,0,0],'row':{'kind':'pass','whist':[],'level':0,'suit':4,
          'declarer':0,'tricks':[0,4,6],'finish':'played','multiplier':1}});
      final ledger=result['state']['ledger'];
      final profile=preset['profile'];
      expect(ledger['mountain'],switch(profile) {
        'sochi'=>[-2,8,12],'peter'=>[-8,16,24],'rostov'=>[0,0,0],_=>[0,16,24],
      },reason:profile);
      expect(ledger['pool'],switch(profile){
        'nk'||'gdansk'=>[4,0,0],'rostov'=>[2,0,0],_=>[0,0,0],
      },reason:profile);
      expect(ledger['whists'][0],profile=='rostov'?[0,40,60]:[0,0,0],reason:profile);
    }
  },skip:!Platform.isWindows);
}
