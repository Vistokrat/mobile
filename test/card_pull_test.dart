import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/decision_clock.dart';
import 'package:preferans/engine.dart';
import 'live_table_test.dart' show screen,state;

Finder card(int id)=>find.byKey(Key('live-card-$id'));
final floating=find.byKey(const Key('pull-floating'));
final target=find.byKey(const Key('pull-target'));
final kitty=find.byKey(const Key('pull-kitty'));

Future<TestGesture> start(WidgetTester t, Finder source,{bool take=false})async{
  await t.ensureVisible(source);
  await t.pumpAndSettle();
  final finger=await t.startGesture(t.getCenter(source));
  await t.pump(const Duration(milliseconds:90));
  await finger.moveBy(Offset(1,take?40:-40));
  await t.pump();
  await t.pump(const Duration(milliseconds:120));
  expect(floating,findsOneWidget);
  return finger;
}

void main(){
  for(final buttonFirst in [true,false]){
    testWidgets('a second finger cannot confirm a selected card (button first: $buttonFirst)',(t)async{
      final sent=<Data>[];
      await t.pumpWidget(screen(state(),sent));
      final confirm=find.byKey(const Key('live-confirm'));
      await t.tap(card(9));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(confirm).onPressed,isNotNull);
      final finger=await t.startGesture(t.getCenter(card(6)));
      final button=await t.startGesture(t.getCenter(confirm));
      await (buttonFirst?button:finger).up();
      await (buttonFirst?finger:button).up();
      await t.pumpAndSettle();
      expect(sent,isEmpty);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(sent,[{'op':'act','id':'card:9'}]);
    });
  }

  testWidgets('resizing during a drag discards the obsolete drop target', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(390,844);
    addTearDown(t.view.reset);
    final sent=<Data>[];
    await t.pumpWidget(screen(state(),sent));
    final finger=await start(t,card(9));
    await finger.moveTo(t.getCenter(target));
    await t.pump();
    expect(find.text('Отпустите'),findsOneWidget);
    t.view.physicalSize=const Size(640,350);
    await t.pump();
    await finger.up();
    await t.pumpAndSettle();
    expect(sent.isNotEmpty,isFalse);
    expect(floating,findsNothing);
    expect(t.takeException(),isNull);
  });

  testWidgets('a second finger cannot open the participants sheet',(t)async{
    final sent=<Data>[];
    await t.pumpWidget(screen(state(),sent));
    final details=find.byTooltip('Участники и торговля');
    final finger=await t.startGesture(t.getCenter(card(6)));
    final button=await t.startGesture(t.getCenter(details));
    await finger.up();
    await button.up();
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet),findsNothing);
    await t.tap(details);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet),findsOneWidget);
    expect(sent,isEmpty);
  });

  testWidgets('TalkBack can submit a named bid through the semantics tree',(t)async{
    final sent=<Data>[];
    await t.pumpWidget(screen(state(phase:'bid',actions:[
      {'id':'pass','label':'Пас'},
      {'id':'bid:0','label':'6 пики'},
      {'id':'bid:1','label':'6 трефы'},
    ]),sent));
    await t.tap(find.byKey(const Key('live-more')));
    await t.pumpAndSettle();
    t.semantics.tap(find.semantics.byLabel('трефы'));
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    t.semantics.tap(find.semantics.byLabel('Заявить 6 трефы'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'bid:1'}]);
    expect(find.byType(BottomSheet),findsNothing);
  });

  testWidgets('two contacts do not pause expiry or confirm a stale move',(t)async{
    final actions=<String>[];
    int now=0;
    final clock=DecisionClock(onExpire:(rev)=>actions.add('timeout:$rev'),now:()=>now);
    addTearDown(clock.dispose);
    Widget show(int rev)=>MaterialApp(home:Scaffold(body:LiveTable(
      state:state()..addAll({'_rev':rev,'reserves':[0]}),
      clock:clock,busy:false,send:(m)=>actions.add(m['id']))));
    await t.pumpWidget(show(1));
    await t.tap(card(9));
    await t.pumpAndSettle();
    final finger=await t.startGesture(t.getCenter(card(6)));
    final button=await t.startGesture(t.getCenter(find.byKey(const Key('live-confirm'))));
    now=graceMs;
    await t.pump(const Duration(milliseconds:100));
    expect(actions,['timeout:1']);
    await t.pumpWidget(show(2));
    await finger.up();
    await button.up();
    await t.pumpAndSettle();
    expect(actions,['timeout:1']);
    expect(clock.free,graceMs);
    clock.pause();
  });

  testWidgets('horizontal-first diagonal path and second pointer are safe',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final sent=<Data>[];
    await t.pumpWidget(screen(state(),sent));
    final origin=t.getCenter(card(9));
    final g=await t.startGesture(origin);
    await g.moveBy(const Offset(-46,-9));
    await t.pump();
    expect(target,findsOneWidget);
    final dest=t.getCenter(target);
    await g.moveTo(dest);
    await t.pump();
    final second=await t.startGesture(t.getCenter(card(6)));
    await t.pump();
    await g.up();
    await second.up();
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    expect(floating,findsNothing);
    final retry=await t.startGesture(origin);
    await retry.moveBy(const Offset(-49,-6));
    await t.pump();
    await retry.moveTo(dest);
    await retry.up();
    await t.pumpAndSettle();
    expect(sent.single['id'],'card:9');
  });

  testWidgets('a hidden kitty stays face down during a reduced-motion pull',(t)async{
    final sent=<Data>[];
    final view=state(phase:'kitty',actions:[{'id':'take','label':'Взять прикуп'}]);
    view['game']['hand']=<int>[];
    await t.pumpWidget(screen(view,sent,reduced:true));
    final finger=await start(t,kitty,take:true);
    final models=t.widgetList<CardModel>(find.descendant(of:floating,matching:find.byType(CardModel)));
    expect(models,hasLength(2));
    expect(models.every((card)=>card.flip>3),isTrue);
    await finger.moveTo(t.getCenter(target));
    await finger.up();
    await t.pumpAndSettle();
    expect(sent.single['id'],'take');
  });

  for(final phase in ['play','discard','kitty']){
    testWidgets('pull into target commits one $phase on 320px',(t)async{
      t.view.devicePixelRatio=1;
      t.view.physicalSize=const Size(320,600);
      addTearDown(t.view.reset);
      final sent=<Data>[];
      final take=phase=='kitty';
      final view=state(phase:phase,actions:take?[{'id':'take','label':'Взять прикуп'}]:null);
      if(take)view['game']['kitty']=[20,21];
      await t.pumpWidget(screen(view,sent));
      final finger=await start(t,take?kitty:card(9),take:take);
      final before=t.getCenter(floating);
      await finger.moveBy(const Offset(33,2));
      await t.pump();
      expect(t.getCenter(floating).dx-before.dx,closeTo(33,1));
      await finger.moveTo(t.getCenter(target));
      await t.pump();
      expect(sent,isEmpty);
      await finger.up();
      await t.pumpAndSettle();
      expect(sent,[{'op':'act','id':take?'take':'card:9'}]);
      expect(floating,findsNothing);
      expect(t.takeException(),isNull);
    });
  }

  testWidgets('off target, cancel, illegal suit, background and stale actions do not play',(t)async{
    final sent=<Data>[];
    final view=state();
    await t.pumpWidget(screen(view,sent));
    final miss=await start(t,card(9));
    await miss.moveTo(const Offset(6,70));
    await miss.up();
    await t.pump();
    expect(floating,findsOneWidget);
    await t.pumpAndSettle();
    expect(floating,findsNothing);
    final cancelled=await start(t,card(9));
    final center=t.getCenter(target);
    await cancelled.moveTo(center);
    await cancelled.cancel();
    await t.pumpAndSettle();
    expect(floating,findsNothing);
    await t.dragFrom(t.getCenter(card(6)),center-t.getCenter(card(6)));
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    final hidden=await start(t,card(9));
    await hidden.moveTo(center);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(floating,findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await hidden.up();
    final late=await start(t,card(9));
    await late.moveTo(center);
    await t.pumpWidget(screen(state(),sent));
    await late.up();
    await t.pumpAndSettle();
    expect(sent,isEmpty);
  });

  testWidgets('same-frame return unlocks hand and a touch begun during busy cannot submit',(t)async{
    final sent=<Data>[];
    final view=state();
    await t.pumpWidget(screen(view,sent));
    final quick=await t.startGesture(t.getCenter(card(9)));
    await quick.moveBy(const Offset(0,-29));
    await quick.up();
    await t.pumpAndSettle();
    expect(floating,findsNothing);
    final first=await start(t,card(9));
    final point=t.getCenter(target);
    await first.cancel();
    await t.pumpAndSettle();
    await t.pumpWidget(screen(view,sent,busy:true));
    final held=await t.startGesture(t.getCenter(card(9)));
    await t.pumpWidget(screen(view,sent));
    await held.moveTo(point);
    await held.up();
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    final retry=await start(t,card(9));
    await retry.moveTo(point);
    await retry.up();
    await t.pumpAndSettle();
    expect(sent.single['id'],'card:9');
  });

  testWidgets('timeout while holding a card cancels the gesture and cannot submit the next turn',(t)async{
    final actions=<String>[];
    int now=0;
    final clock=DecisionClock(onExpire:(_)=>actions.add('timeout'),now:()=>now);
    addTearDown(clock.dispose);
    Widget show(int rev)=>MaterialApp(home:Scaffold(body:LiveTable(
      state:state()..addAll({'_rev':rev,'reserves':[0]}),
      clock:clock,busy:false,send:(m)=>actions.add(m['id']))));
    await t.pumpWidget(show(1));
    final finger=await start(t,card(9));
    await finger.moveTo(t.getCenter(target));
    now=20000;
    clock.sample();
    await t.pumpWidget(show(2));
    await finger.up();
    await t.pumpAndSettle();
    expect(actions,['timeout']);
    expect(clock.free,20000);
    clock.pause();
  });
}
