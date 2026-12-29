import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/live_table.dart';

Map<String, dynamic> state({
  int actor = 0,
  int humans = 1,
  String phase = 'play',
  List<Map<String, dynamic>>? actions,
}) => {
  'names': ['Лев', 'Анна', 'Игорь'],
  'dealer': 2,
  'deal': 1,
  'humans': humans,
  'active': [0, 1, 2],
  'rules': {'profile': 'sochi'},
  'game': <String, dynamic>{
    'actor': actor,
    'playing': actor,
    'phase': phase,
    'title': phase == 'play' ? 'Ваш ход' : 'Торговля',
    'contract': '6♠',
    'hand': actor == 0 ? [0,1,2,3,4,5,6,7,8,9] : [16,17,18,19,20,21,22,23,24,25],
    'table': <Map<String,dynamic>>[],
    'last': <Map<String,dynamic>>[],
    'tricks': [0,0,0],
    'kitty': <int>[],
    'bids': <Map<String,dynamic>>[],
    'open': <Map<String,dynamic>>[],
    'whist': <int>[],
    'lead': 1,
    'actions': actions ?? [
      if (actor == 0) <String,dynamic>{'id':'card:9','label':'8♣','card':9}
      else <String,dynamic>{'id':'card:16','label':'7♦','card':16},
    ],
  },
};

Widget screen(Map<String, dynamic> view, List<Map<String, dynamic>> sent,
    {bool busy=false, bool deal=false, bool reduced=false}) =>
  MaterialApp(home:Scaffold(
    appBar: AppBar(title:const Text('Преферанс')),
    body: MediaQuery(data:MediaQueryData(disableAnimations:reduced),
      child:LiveTable(state:view,busy:busy,send:sent.add,dealIn:deal)),
  ));

void main() {
  testWidgets('Handover keeps long names private until reveal on a narrow phone', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320,600);
    addTearDown(t.view.reset);
    final data = state(humans:2);
    data['names'][0] = 'Александр Александрович';
    await t.pumpWidget(MaterialApp(home:Scaffold(
      body:MediaQuery(data:const MediaQueryData(size:Size(320,600),
        textScaler:TextScaler.linear(1.5)),
        child:LiveTable(state:data,busy:false,send:(_)=>fail('Unexpected action'))))));
    expect(find.byType(CardModel),findsNothing);
    final show = find.byKey(const Key('live-reveal'));
    await t.ensureVisible(show);
    await t.pumpAndSettle();
    expect(show.hitTestable(),findsOneWidget);
    expect(t.takeException(),isNull);
  });

  testWidgets('Fresh deal travels face down once, never leaks the next hand', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320,640);
    addTearDown(t.view.reset);
    final sent = <Map<String,dynamic>>[];
    final data = state(phase:'bid',humans:2);
    await t.pumpWidget(screen(data,sent,deal:true));
    await t.pump(const Duration(milliseconds:630));
    final backs = find.byType(CardModel);
    expect(t.widgetList<CardModel>(backs).length, greaterThan(1));
    expect(t.widgetList<CardModel>(backs).every((c) => c.flip > 3), isTrue);
    expect(find.byKey(const Key('live-card-9')), findsNothing);
    await t.pumpAndSettle();
    expect(find.text('Передайте телефон'),findsOneWidget);
    await t.pumpWidget(screen({...data},sent,deal:true));
    expect(find.byKey(const Key('deal-flight')), findsNothing);
    expect(backs, findsNothing);
    expect(sent,isEmpty);
    expect(t.takeException(),isNull);
  });

  testWidgets('Reduced motion and restored games skip the deal', (t) async {
    final sent = <Map<String,dynamic>>[];
    final data=state(phase:'bid');
    await t.pumpWidget(screen(data,sent,deal:true,reduced:true));
    expect(find.byKey(const Key('deal-flight')),findsNothing);
    expect(find.byKey(const Key('live-card-9')),findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(screen(data,sent));
    expect(find.byKey(const Key('deal-flight')),findsNothing);
  });

  testWidgets('Trick moves to winner and leaves only the history and result', (t) async {
    final sent = <Map<String,dynamic>>[];
    await t.pumpWidget(screen(state(),sent));
    final data=state();
    data['game']['last']=[for(int i=0;i<3;i++) {'seat':i,'card':17+i}];
    data['game']['last_winner']=2;
    data['game']['tricks']=[0,0,1];
    await t.pumpWidget(screen(data,sent));
    await t.pump(const Duration(milliseconds:480));
    expect(find.text('Взятку взял · Игорь'), findsOneWidget);
    expect(find.bySemanticsLabel('Восьмёрка бубен'),findsOneWidget);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Восьмёрка бубен'), findsNothing);
    expect(find.byKey(const Key('live-last')),findsOneWidget);
  });

  testWidgets('All-pass indicator waits for collection and does not replay on resume', (t) async {
    final sent = <Map<String,dynamic>>[];
    final data = state();
    data['game']['table']=[{'seat':3,'card':28}];
    data['game']['last']=[for(int i=0;i<3;i++) {'seat':i,'card':17+i}];
    data['game']['last_winner']=2;
    data['game']['tricks']=[0,0,1];
    expect(collectingTrick(data),isTrue);
    await t.pumpWidget(screen(state(),sent));
    await t.pumpWidget(screen(data,sent));
    await t.pump(const Duration(milliseconds:500));
    expect(find.bySemanticsLabel('Восьмёрка бубен'),findsOneWidget);
    expect(find.bySemanticsLabel('Валет червей'),findsNothing);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Валет червей'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(screen(data,sent));
    expect(find.bySemanticsLabel('Восьмёрка бубен'),findsNothing);
    expect(find.bySemanticsLabel('Валет червей'),findsOneWidget);
  });

  testWidgets('Only a confirmed legal card is sent. Non-spade IDs follow Rust suit order.', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320,640);
    addTearDown(t.view.reset);
    final sent = <Map<String,dynamic>>[];
    final data = state();
    await t.pumpWidget(screen(data,sent));
    await t.pumpAndSettle();
    final illegal = find.byKey(const Key('live-card-7'));
    final legal = find.byKey(const Key('live-card-9'));
    final play = find.byKey(const Key('live-confirm'));
    await t.ensureVisible(illegal);
    await t.tap(illegal);
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(play).onPressed,isNull);
    expect(find.text('Допустимая масть · трефы'), findsOneWidget);
    expect(t.widget<CardModel>(find.descendant(of:legal,matching:find.byType(CardModel))).card.suit,Suit.club);
    await t.ensureVisible(legal);
    await t.tap(legal);
    await t.pumpAndSettle();
    expect(find.text('Восьмёрка треф'),findsOneWidget);
    await t.tap(legal);
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(play).onPressed,isNull);
    await t.tap(legal);
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    await t.tap(play);
    await t.tap(play);
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'card:9'}]);
    expect(t.takeException(),isNull);
  });

  testWidgets('Handover removes either hand until explicitly revealed', (t) async {
    final sent = <Map<String,dynamic>>[];
    await t.pumpWidget(screen(state(humans:2),sent));
    expect(find.byType(CardModel),findsNothing);
    final show = find.byKey(const Key('live-reveal'));
    final gesture = await t.startGesture(t.getCenter(show));
    await gesture.cancel();
    await t.pumpAndSettle();
    expect(find.byType(CardModel), findsNothing);
    expect(show.hitTestable(), findsOneWidget);
    expect(sent, isEmpty);
    await t.tap(show);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('live-card-9')),findsOneWidget);
    await t.pumpWidget(screen(state(actor:1,humans:2),sent));
    expect(find.byType(CardModel),findsNothing);
    expect(find.text('Анна'),findsOneWidget);
    await t.tap(show);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('live-card-9')),findsNothing);
    expect(find.byKey(const Key('live-card-16')),findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.byType(CardModel),findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(show,findsOneWidget);
    expect(sent,isEmpty);
  });

  testWidgets('Auction delegates an opaque engine action and busy disables resubmission', (t) async {
    final sent = <Map<String,dynamic>>[];
    final auction = state(phase:'bid',actions:[
      {'id':'pass','label':'Пас'},
      {'id':'bid:0','label':'6♠'},
      {'id':'bid:1','label':'6♣'},
    ]);
    await t.pumpWidget(screen(auction,sent));
    await t.tap(find.byKey(const Key('live-more')));
    await t.pumpAndSettle();
    expect(find.descendant(of:find.byType(BottomSheet), matching:find.byType(CardModel)), findsNWidgets(10));
    await t.tap(find.byKey(const Key('live-action-bid:1')));
    await t.pumpAndSettle();
    expect(sent,[{'op':'act','id':'bid:1'}]);
    await t.pumpWidget(screen(auction,sent,busy:true));
    expect(t.widget<OutlinedButton>(find.byKey(const Key('live-action-pass'))).onPressed,isNull);
  });
}
