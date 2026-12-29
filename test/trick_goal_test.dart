import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/decision_clock.dart';
import 'live_table_test.dart' show state;
import 'table_test.dart' show shot,capture;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(()async{
    for(final font in ['Manrope','Lora','MaterialIcons']){
      final loader=FontLoader(font)..addFont(rootBundle.load(
        font=='MaterialIcons'?'fonts/MaterialIcons-Regular.otf':'assets/fonts/$font.ttf'));
      await loader.load();
    }
  });
  testWidgets('At 320 dp and 130% all ten cards, bank, contract and action are visible',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    t.platformDispatcher.textScaleFactorTestValue=1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final data=state(actions:[
      {'id':'card:9','label':'8 треф','card':9},
      {'id':'card:8','label':'7 треф','card':8},
    ])..['balances']=[1440,-600,-840];
    data['game'].addAll({
      'contract':'7 трефы','trump':1,'declarer':0,'tricks':[1,0,0],
      'whist':[1,2],'lead':null,
    });
    final sent=<Map<String,dynamic>>[];
    Future<void> display() async {
      await t.pumpWidget(RepaintBoundary(key:shot,child:MaterialApp(
        debugShowCheckedModeBanner:false,
        theme:ThemeData(brightness:Brightness.dark,fontFamily:'Manrope',scaffoldBackgroundColor:const Color(0xff092e28)),
        home:Scaffold(appBar:AppBar(title:const Text('Сдача 1')),
          body:LiveTable(state:data,send:sent.add,busy:false)))));
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
    }
    await display();
    final badge=find.byKey(const Key('live-contract'));
    expect(t.getSemantics(badge).label,contains('7 трефы'));
    expect(find.text(' · 1/7'),findsOneWidget);
    expect(find.textContaining('Коснитесь карты'),findsOneWidget);
    final bank=find.textContaining('Мой банк  +12');
    final play=find.byKey(const Key('live-confirm'));
    expect(t.getBottomLeft(bank).dy,lessThanOrEqualTo(t.getTopLeft(play).dy));
    expect(t.getBottomLeft(play).dy,lessThanOrEqualTo(600));
    for (final id in data['game']['hand']) {
      final card=find.byKey(Key('live-card-$id'));
      expect(card.hitTestable(),findsOneWidget);
      expect(t.getBottomRight(card).dy,lessThanOrEqualTo(t.getTopLeft(bank).dy));
    }
    await capture(t,'audit-hand-320');
    await t.tap(find.byKey(const Key('live-card-9')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(play).onPressed,isNotNull);
    expect(sent,isEmpty);
    expect(t.takeException(),isNull);
  });
  testWidgets('The minimum order replaces the exposed kitty after the discard',(t)async{
    final data=state(phase:'order',actions:[{'id':'order:7','label':'7 трефы'}]);
    data['game'].addAll({'contract':'7 трефы','kitty':[12,14],'declarer':0});
    await t.pumpWidget(MaterialApp(home:Scaffold(body:LiveTable(
      state:data,busy:false,send:(_)=>fail('No decision yet')))));
    await t.pumpAndSettle();
    expect(find.text('Заказ от 7 трефы'),findsOneWidget);
    expect(find.byKey(const Key('pull-kitty')),findsNothing);
    expect(t.takeException(),isNull);
  });
  testWidgets('Goal distinguishes the declarer from combined defense on a narrow phone',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(340,740);
    addTearDown(t.view.reset);
    final clock=DecisionClock(onExpire:(_)=>fail('unexpected timeout'),now:()=>0);
    addTearDown(clock.dispose);
    Future<void> display(int declarer,List<int> tricks)async{
      final data=state(actions:[{'id':'card:9','label':'8 треф','card':9}])
        ..addAll({'deal':2,'reserves':[293000],'elapsed_ms':4000,'balances':[1440,-600,-840]});
      data['game'].addAll({
        'contract':'6 червы','trump':3,'declarer':declarer,'tricks':tricks,
        'whist':declarer==0?[1,2]:[0,2],
        'hand':[3,9,16,24,30,31],
        'table':<Map<String,dynamic>>[{'seat':1,'card':8},{'seat':2,'card':12}],
      });
      await t.pumpWidget(RepaintBoundary(key:shot,child:MaterialApp(
        debugShowCheckedModeBanner:false,
        theme:ThemeData(brightness:Brightness.dark,fontFamily:'Manrope',scaffoldBackgroundColor:const Color(0xff092e28)),
        home:Scaffold(appBar:AppBar(title:const Text('Сдача 2')),
          body:LiveTable(state:data,send:(_){},busy:false,clock:clock)))));
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
    }
    await display(0,[3,0,1]);
    expect(find.text('Ваша цель · 3 из 6'),findsOneWidget);
    expect(find.textContaining('Мой банк  +12'),findsOneWidget);
    await capture(t,'goal');
    await display(1,[2,1,1]);
    expect(find.text('Взятки защиты · 3 из 4'),findsOneWidget);
    await display(1,[2,0,2]);
    expect(find.text('Защита справилась · 4 из 4'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
    clock.pause();
  });
}
