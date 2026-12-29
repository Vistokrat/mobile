import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/time_reserve.dart';
import 'package:preferans/decision_clock.dart';
import 'package:preferans/live_table.dart';
import 'live_table_test.dart' show state;

void main(){
  test('free boundary and invalid type',(){
    for(final reserve in [0,1,7000,299999,300000]){
      for(final ms in [0,1,19999,20000,20001,27000,319999,320000]){
        expect(remainingReserve(reserve,ms),(reserve-(ms-20000).clamp(0,300000)).clamp(0,300000));
      }
    }
    expect(minuteClock(remainingReserve(300000,27000)),'4:53');
    final dynamic wrong='20';
    expect(()=>remainingReserve(300000,wrong),throwsA(isA<TypeError>()));
  });

  test('stopwatch pauses and fires once per human decision',(){
    var now=0;
    final fired=<int>[];
    final clock=DecisionClock(onExpire:fired.add,now:()=>now);
    addTearDown(clock.dispose);
    final data=state()..['reserves']=[300000];
    clock.bind(data,2,ready:false);
    now=8000;
    expect(clock.elapsed,0);
    clock.bind(data,2,ready:true);
    now+=20000;
    expect(clock.free,0);
    expect(clock.reserve,300000);
    now+=7000;
    clock.pause();
    now+=50000;
    clock.bind(data,2,ready:true);
    expect(clock.reserve,293000);
    now+=292999;
    clock.sample();
    expect(fired,isEmpty);
    now++;
    clock.sample();
    clock.bind(data,2,ready:true);
    clock.sample();
    expect(fired,[2]);
    data['reserves']=[0];
    clock.bind(data,3,ready:true);
    expect(clock.free,20000);
    now+=20000;
    clock.sample();
    expect(fired,[2,3]);
    clock.bind(state(actor:1)..['reserves']=[300000],4,ready:true);
    expect(clock.enabled,isFalse);
  });

  test('guest cannot expire or rewind a different revision',(){
    var now=0;
    final clock=DecisionClock(onExpire:(_)=>fail('guest timeout'),now:()=>now);
    addTearDown(clock.dispose);
    final data=state()..['reserves']=[1000];
    clock.bind(data,7,ready:true,mirror:true);
    clock.receive(6,14000,true);
    clock.receive(7,-1,true);
    expect(clock.running,isFalse);
    clock.receive(7,20500,true);
    now=850;
    clock.sample();
    expect(clock.running,isFalse);
    expect(clock.reserve,0);
  });

  testWidgets('viewer balance, trump, handover and paused time on narrow screen',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final clock=DecisionClock(onExpire:(_)=>fail('handover expired'));
    addTearDown(clock.dispose);
    final data=state(humans:2)..['reserves']=[300000,300000]..['balances']=[240,-120,-120];
    data['game'].addAll({'trump':3,'contract':'6 червы','declarer':0});
    Widget view()=>MaterialApp(home:Scaffold(body:LiveTable(state:data,send:(_){},busy:false,clock:clock)));
    await t.pumpWidget(view());
    expect(clock.running,isFalse);
    expect(find.textContaining('Мой банк'),findsNothing);
    await t.tap(find.byKey(const Key('live-reveal')));
    await t.pumpAndSettle();
    expect(clock.running,isTrue);
    expect(find.textContaining('Мой банк  +2'),findsOneWidget);
    expect(find.bySemanticsLabel('6 червы · Ваша цель · 0 из 6'),findsOneWidget);
    expect(find.textContaining('Ваша цель'),findsOneWidget);
    for(final label in ['БК','Мизер','Распасы']){
      data['game']['trump']=null;
      data['game']['contract']=label=='БК'?'6 БК':label;
      await t.pumpWidget(view());
      await t.pumpAndSettle();
      expect(find.text(label=='БК'?'6 БК':label),findsWidgets);
    }
    await t.pumpWidget(const SizedBox());
    clock.pause();
    expect(t.takeException(),isNull);
  });
}
