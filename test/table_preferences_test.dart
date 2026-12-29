import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/decision_clock.dart';
import 'package:preferans/engine.dart' show Data;
import 'package:preferans/live_table.dart';
import 'package:preferans/table_preferences.dart';

import 'live_table_test.dart' show state;

const smart = TablePreferences(confirmation: TableConfirmation.smart);
const single = TablePreferences(single:true, descending:true, spread:true);
Finder key(String name) => find.byKey(Key(name));

Widget screen(Data data, List<Data> sent, {TablePreferences preferences=smart,
  DecisionClock? clock, bool paused=false, bool deal=false}) =>
    MaterialApp(home:Scaffold(body:LiveTable(
      state:data,busy:false,send:sent.add,preferences:preferences,
      paused:paused,clock:clock,dealIn:deal,
    )));

void main() {
  test('Hand options survive a round trip, never rewrite card IDs, and tolerate old profiles', () {
    const prefs=TablePreferences(single:true,speed:TableSpeed.quick,descending:true,
        spread:true,confirmation:TableConfirmation.smart,pause:true);
    expect(TablePreferences.fromJson(prefs.toJson()),prefs);
    final old=TablePreferences.fromJson({'speed':'obsolete','confirmation':9});
    expect(old.toJson(),const TablePreferences().toJson());
    const hand=[0,7,9,10,26,21,23];
    expect(old.arrange(hand),[0,7,21,23,9,10,26]);
    expect(prefs.arrange(hand),[7,0,23,21,10,9,26]);
    expect(prefs.copyWith(alternate:false).arrange(hand),[7,0,10,9,23,21,26]);
    expect(prefs.duration(dealDuration),lessThan(dealDuration));
    expect(prefs.copyWith(speed:TableSpeed.relaxed).duration(dealDuration),greaterThan(dealDuration));
  });

  testWidgets('Narrow settings sheet keeps changes local until save', (t) async {
    await t.binding.setSurfaceSize(const Size(320,600));
    addTearDown(()=>t.binding.setSurfaceSize(null));
    TablePreferences? result;
    await t.pumpWidget(MaterialApp(home: Scaffold(body:Builder(builder:(context)=>
      TextButton(onPressed:() async {
        result=await showTablePreferences(context,smart);
      },child:const Text('Настройки'))))));
    await t.tap(find.text('Настройки'));
    await t.pumpAndSettle();
    await t.tap(find.text('От туза к семёрке'));
    await t.pumpAndSettle();
    expect(result,isNull);
    await t.tap(key('save-table-settings'));
    await t.pumpAndSettle();
    expect(result?.descending,isTrue);
    expect(smart.descending,isFalse);
    expect(t.takeException(),isNull);
  });

  testWidgets('Single legal card is selected once, can be deselected, never played automatically', (t) async {
    final data=state();
    final sent=<Data>[];
    await t.pumpWidget(screen(data,sent,preferences:single));
    await t.pumpAndSettle();
    expect(find.text('Единственный ход · Восьмёрка треф'),findsOneWidget);
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed,isNotNull);
    expect(sent,isEmpty);
    await t.tap(key('live-card-9'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed,isNull);
    await t.tap(key('live-card-9'));
    await t.pumpAndSettle();
    await t.tap(key('live-confirm'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'card:9'}]);
  });

  testWidgets('Paused tables suppress both highlighting and input', (t) async {
    final data = state();
    final sent = <Data>[];
    await t.pumpWidget(screen(data, sent, preferences: single, paused: true));
    expect(find.textContaining('Единственный ход'), findsNothing);
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed, isNull);
    await t.tap(key('live-card-9'));
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    await t.pumpWidget(screen(data, sent, preferences: single));
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed, isNotNull);
    await t.pumpWidget(screen(data, sent, preferences: single, paused: true));
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed, isNull);
    expect(sent, isEmpty);
  });

  for (final speed in [TableSpeed.quick, TableSpeed.relaxed]) {
    testWidgets('Clock starts only after the deal and reveal at $speed speed', (t) async {
      final prefs = TablePreferences(speed: speed);
      final data = state(phase: 'bid', actions: [{'id':'pass', 'label':'Пас'}])
        ..addAll({'_rev':4, 'reserves':[0,0,0]});
      final clock = DecisionClock(onExpire: (_) => fail('Unexpected timeout'), now: () => 0);
      addTearDown(clock.dispose);
      await t.pumpWidget(screen(data, [], preferences: prefs, clock: clock, deal: true));
      expect(key('deal-flight'), findsOneWidget);
      expect(clock.running, isFalse);
      await t.pump(prefs.duration(dealDuration) + const Duration(milliseconds: 1));
      await t.pump();
      expect(key('deal-flight'), findsNothing);
      expect(clock.running, isFalse);
      await t.pump(prefs.duration(revealDuration) - const Duration(milliseconds: 2));
      expect(clock.running, isFalse);
      await t.pump(const Duration(milliseconds: 5));
      expect(clock.running, isTrue);
      clock.pause();
    });
  }

  testWidgets('Restored discard fits eleven cards and reordered taps use original engine IDs',(t) async {
    await t.binding.setSurfaceSize(const Size(320,600));
    addTearDown(()=>t.binding.setSurfaceSize(null));
    final data=state(phase:'discard',actions:[
      {'id':'card:7','card':7,'label':'Туз пик'},
      {'id':'card:18','card':18,'label':'Девятка бубен'},
    ]);
    data['game']['hand']=[0,1,7,8,9,10,18,19,21,24,25];
    final sent=<Data>[];
    await t.pumpWidget(screen(data,sent,preferences:single));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(key('live-confirm')).onPressed,isNull);
    expect(t.getSize(key('live-card-7')).width,greaterThanOrEqualTo(48));
    expect(t.getCenter(key('live-card-7')).dx,lessThan(t.getCenter(key('live-card-1')).dx));
    expect(t.getCenter(key('live-card-18')).dy,lessThan(t.getCenter(key('live-card-8')).dy));
    await t.ensureVisible(key('live-card-18'));
    await t.pumpAndSettle();
    await t.tap(key('live-card-18'));
    await t.pumpAndSettle();
    await t.tap(key('live-confirm'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'card:18'}]);
    expect(t.takeException(),isNull);
  });

  for (final (id,label,phase) in [
    ('pass','Пас','bid'),('bid:15','Мизер','bid'),
    ('bid:16','9 пики','bid'),('order:0','6 пики','order'),
    ('escape','Уйти без 2','order'),('to_misere','Мизер в светлую','kitty'),
  ]) {
    testWidgets('Smart confirmation allows cancellation then one submission for $id', (t) async {
      final sent=<Data>[];
      final data=state(phase:phase,actions:[{'id':id,'label':label}]);
      await t.pumpWidget(screen(data,sent));
      await t.tap(key('live-action-$id'));
      await t.pumpAndSettle();
      expect(sent,isEmpty);
      await t.tap(key('decision-cancel'));
      await t.pumpAndSettle();
      expect(sent,isEmpty);
      await t.tap(key('live-action-$id'));
      await t.pumpAndSettle();
      await t.tap(key('decision-accept'));
      await t.pumpAndSettle();
      expect(sent,[{'op':'act','id':id}]);
    });
  }

  testWidgets('Bids reopen after scrim, Back, swipe and cancelled confirmation', (t) async {
    final sent=<Data>[];
    await t.pumpWidget(screen(state(phase:'bid',actions:[
      {'id':'pass','label':'Пас'}, {'id':'bid:0','label':'6 пики'}, {'id':'bid:15','label':'Мизер'},
    ]),sent));
    Future<void> open() async {
      await t.tap(key('live-more'));
      await t.pumpAndSettle();
      expect(key('live-action-bid:0'),findsOneWidget);
      expect(sent,isEmpty);
    }
    await open();
    await t.tapAt(const Offset(20,30));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet),findsNothing);
    await open();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet),findsNothing);
    await open();
    await t.dragFrom(t.getRect(find.byType(BottomSheet)).topCenter+const Offset(0,14),const Offset(0,500));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet),findsNothing);
    await open();
    await t.tap(key('bid-level-Мизер'));
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    await t.tap(key('live-action-bid:15'));
    await t.pumpAndSettle();
    await t.tap(key('decision-cancel'));
    await t.pumpAndSettle();
    await open();
    await t.tap(key('live-action-bid:0'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'bid:0'}]);
  });

  testWidgets('Confirmation from the bid picker closes when the revision changes', (t) async {
    final data=state(phase:'bid',actions:[
      {'id':'pass','label':'Пас'}, {'id':'bid:0','label':'6 пики'}, {'id':'bid:15','label':'Мизер'},
    ]);
    final sent=<Data>[];
    await t.pumpWidget(screen({...data,'_rev':1},sent));
    await t.tap(key('live-more'));
    await t.pumpAndSettle();
    await t.tap(key('bid-level-Мизер'));
    await t.pumpAndSettle();
    await t.tap(key('live-action-bid:15'));
    await t.pumpAndSettle();
    expect(key('decision-accept'),findsOneWidget);
    await t.pumpWidget(screen({...data,'_rev':2},sent));
    await t.pumpAndSettle();
    expect(key('decision-accept'),findsNothing);
    expect(sent,isEmpty);
  });

  testWidgets('At the exact deadline confirmation yields to the clock once', (t) async {
    var now=0;
    final sent=<Data>[], expired=<int>[];
    final clock=DecisionClock(onExpire:expired.add, now:()=>now);
    addTearDown(clock.dispose);
    final data=state(phase:'bid',actions:[{'id':'pass','label':'Пас'}])
      ..addAll({'_rev':3,'reserves':[0,0,0]});
    await t.pumpWidget(screen(data,sent,clock:clock));
    await t.tap(key('live-action-pass'));
    await t.pumpAndSettle();
    expect(clock.running,isTrue);
    now=graceMs;
    await t.tap(key('decision-accept'));
    await t.pumpAndSettle();
    clock.sample();
    expect(sent,isEmpty);
    expect(expired,[3]);
  });

  testWidgets('Backgrounding before the dialog first paints discards the pending decision', (t) async {
    final sent = <Data>[];
    final data = state(phase: 'bid', actions: [{'id':'pass', 'label':'Пас'}]);
    await t.pumpWidget(screen(data, sent));
    await t.tap(key('live-action-pass'));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(key('decision-accept'), findsNothing);
    expect(sent, isEmpty);
    await t.tap(key('live-action-pass'));
    await t.pumpAndSettle();
    expect(key('decision-accept'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(key('decision-accept'), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('Always asks on small bids while smart mode lets them through', (t) async {
    final data=state(phase:'bid',actions:[{'id':'bid:0','label':'6 пики'}]);
    final sent=<Data>[];
    await t.pumpWidget(screen(data,sent,preferences:smart.copyWith(confirmation:TableConfirmation.always)));
    await t.tap(key('live-action-bid:0'));
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    await t.tap(key('decision-cancel'));
    await t.pumpAndSettle();
    await t.pumpWidget(screen(data,sent));
    await t.tap(key('live-action-bid:0'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'bid:0'}]);
  });

  testWidgets('Only fresh solo tricks pause and the closing trick is also explained',(t) async {
    final before=state();
    final after=state();
    before['game']['trump']=1;
    final cards=[{'seat':0,'card':7},{'seat':1,'card':8},{'seat':2,'card':26}];
    after['game']['last']=cards;
    after['game']['last_winner']=1;
    await t.pumpWidget(screen(before,[]));
    final ctx=t.element(find.byType(LiveTable));
    var resumed=false;
    pauseAfterTrick(ctx,before,after).then((_)=>resumed=true);
    await t.pumpAndSettle();
    expect(resumed,isFalse);
    expect(find.textContaining('Старший козырь'),findsOneWidget);
    expect(find.textContaining('«Анна»'),findsOneWidget);
    await t.tap(key('pause-continue'));
    await t.pumpAndSettle();
    expect(resumed,isTrue);
    await pauseAfterTrick(ctx,after,after);
    await pauseAfterTrick(ctx,{...before,'humans':2},after);
    await pauseAfterTrick(ctx,{...before,'viewer':0},after);
    expect(key('pause-continue'),findsNothing);
    pauseAfterTrick(ctx,before,{'final_trick':{'cards':cards,'winner':1}});
    await t.pumpAndSettle();
    expect(key('pause-continue'),findsOneWidget);
    await t.tap(key('pause-continue'));
    await t.pumpAndSettle();
  });

  testWidgets('Review explains a non-competing all-pass indicator', (t) async {
    final data=state();
    data['game']['last']=[{'seat':3,'card':7},{'seat':1,'card':10},{'seat':2,'card':17},{'seat':0,'card':12}];
    data['game']['last_winner']=0;
    await t.pumpWidget(screen(data,[]));
    await t.tap(key('live-last'));
    await t.pumpAndSettle();
    expect(find.textContaining('Масти прикупа ни у кого нет'),findsOneWidget);
    expect(find.textContaining('«Лев»'),findsOneWidget);
  });

  testWidgets('A winning dummy card is distinguished from the credited defender', (t) async {
    final data = state()
      ..addAll({'names':['Лев','Анна'], 'active':[0,1], 'dealer':0});
    data['game']['last']=[{'seat':2,'card':7},{'seat':1,'card':1},{'seat':0,'card':3}];
    data['game']['last_winner']=1;
    await t.pumpWidget(screen(data,[]));
    await t.tap(key('live-last'));
    await t.pumpAndSettle();
    expect(find.textContaining('Взятка болвана записана защитнику'),findsOneWidget);
    expect(find.textContaining('«Анна»'),findsOneWidget);
    expect(find.textContaining('Старшая карта в масти хода — туз пик'),findsOneWidget);
  });

  testWidgets('Agreement names each recipient and reports the number still to assign', (t) async {
    final data=state(phase:'claim', humans:3, actions:[
      {'id':'give:0','label':'Месту 1 · осталось 3'},
      {'id':'give:1','label':'Месту 2 · осталось 3'},
      {'id':'give:2','label':'Месту 3 · осталось 3'},
      {'id':'cancel','label':'Отменить'},
    ]);
    data['game']['proposed']=[2,4,1];
    final sent=<Data>[];
    await t.pumpWidget(screen(data,sent));
    await t.tap(key('live-reveal'));
    await t.pumpAndSettle();
    expect(find.text('Анна · 4'),findsOneWidget);
    expect(find.text('Осталось распределить · 3'),findsOneWidget);
    expect(key('live-more'),findsNothing);
    await t.ensureVisible(find.text('Анна · +1 взятка'));
    await t.pumpAndSettle();
    await t.tap(find.text('Анна · +1 взятка'));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'give:1'}]);
  });
}
