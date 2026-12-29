import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/secretary.dart';

typedef Json = Map<String,dynamic>;

Json _state({
  int rev = 1, bool force = false, int dealer = 2,
  List<Json> history = const [], List<Json> draft = const [],
}) => {
  '_rev': rev,
  'names': ['Лев','Анна','Игорь'],
  'active': [for (var i = 1;i <= 3;i++) (dealer+i)%3],
  'dealer': dealer,
  'closed': false,
  'deal': history.length + 1,
  'rules': <String,dynamic>{
    'profile': 'sochi', 'starts':[6], 'stalingrad': force,
    'whist_ten':true, 'return_half':false, 'escape':0, 'kitty_bonus': true,
  },
  'history': history,
  'draft': draft,
  'segments': const [],
  'ledger': <String,dynamic>{
    'stage':0, 'pool':[0,0,0], 'mountain':[0,0,0],
    'whists':[[0,0,0],[0,0,0],[0,0,0]],
  },
};

Widget _app(Json state,List<Json> sent) => MaterialApp(
  home:Scaffold(
    appBar: AppBar(title:const Text('Секретарь')),
    body: Secretary(state:state,send:sent.add,busy:false),
  ),
);

Future<void> _field(WidgetTester t, String key, [String? text]) async {
  final finder = find.byKey(Key(key));
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  if (text == null) {
    await t.tap(finder);
  } else {
    await t.enterText(finder,text);
  }
  await t.pumpAndSettle();
}

void main() {
  testWidgets('A restored pass-out cannot become a contract after a ruling', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(draft:[
      for (var seat = 0; seat < 3; seat++) {'type':'bid','label':'Пас','seat':seat},
      {'type':'ruling','label':'Запись проверена','seat':0},
    ]),sent));
    expect(find.byKey(const Key('sec-kind-play')), findsNothing);
    expect(find.byKey(const Key('sec-kind-misere')), findsNothing);
    expect(find.byKey(const Key('sec-kind-pass')), findsOneWidget);
    expect(sent,isEmpty);
  });
  testWidgets('Quick entry and detailed entry submit identical scores without a keyboard', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(),sent));
    await _field(t,'sec-whist-1');
    await _field(t,'sec-digit-6');
    await _field(t,'sec-digit-3');
    expect(t.testTextInput.isVisible,isFalse);
    expect(find.text('Игорь · остаток 1'),findsOneWidget);
    await _field(t,'sec-submit');
    expect(sent.single['row']['tricks'],[6,3,1]);
    // Cancelled review has not frozen the inferred count.
    await _field(t,'sec-seat-count-0');
    await _field(t,'sec-digit-8');
    await _field(t,'sec-submit');
    expect(sent,hasLength(1));
    expect(find.text('В завершённой сдаче должно быть 10 взяток'),findsOneWidget);
    await _field(t,'sec-digit-6');
    await _field(t,'sec-mode');
    await _field(t,'sec-tricks-2','1');
    await _field(t,'sec-submit');
    expect(sent,hasLength(2));
    expect(sent.last,sent.first);
    expect(t.takeException(),isNull);
  });

  testWidgets('Quick misere and pass-outs accept zero and respect the dealer limit', (t) async {
    final sent = <Json>[];
    final data = _state(dealer:3);
    data['active']=[0,1,2];
    data['names']=['Лев','Анна','Игорь','Саша'];
    data['rules']['reveal_pass']=true;
    await t.pumpWidget(_app(data,sent));
    await _field(t,'sec-kind-misere');
    await _field(t,'sec-digit-0');
    await _field(t,'sec-digit-4');
    await _field(t,'sec-submit');
    expect(sent.single['row']['tricks'],[0,4,6,0]);
    expect(sent.single['row']['kind'],'misere');
    await _field(t,'sec-kind-pass');
    await _field(t,'sec-seat-count-2');
    await _field(t,'sec-digit-3');
    await _field(t,'sec-submit');
    expect(sent,hasLength(1));
    expect(find.text('Саша · не больше 2 взяток'),findsOneWidget);
    await _field(t,'sec-digit-4');
    await _field(t,'sec-submit');
    expect(sent.last['row']['tricks'],[0,4,4,2]);
    expect(sent.last['row']['kind'],'pass');
    expect(t.takeException(),isNull);
  });

  testWidgets('Only infer the unique remainder, reject excess, allow correction', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,640);
    addTearDown(t.view.reset);
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(),sent));
    await _field(t,'sec-mode');
    await _field(t,'sec-kind-pass');
    await _field(t,'sec-tricks-0','6');
    await _field(t,'sec-submit');
    expect(sent,isEmpty);
    await _field(t,'sec-tricks-1','4');
    await _field(t,'sec-submit');
    expect(sent.single['row']['tricks'],[6,4,0]);
    sent.clear();
    await _field(t,'sec-tricks-2','1');
    await _field(t,'sec-submit');
    expect(find.text('В завершённой сдаче должно быть 10 взяток'),findsOneWidget);
    expect(sent,isEmpty);
    await _field(t,'sec-tricks-2','0');
    await _field(t,'sec-submit');
    final record = sent.single;
    expect(record['op'],'record');
    expect(record['row']['kind'],'pass');
    expect(record['row']['tricks'],[6,4,0]);
    await t.pumpWidget(_app(_state(rev:2,dealer:0,history:[
      {'result':record['row'],'penalties':record['penalties'],'dealer':2},
    ]),sent));
    await t.pumpAndSettle();
    await _field(t,'sec-correct');
    await _field(t,'sec-edit-0');
    await _field(t,'sec-tricks-0','5');
    await _field(t,'sec-tricks-1','5');
    await _field(t,'sec-submit');
    expect(sent.last['op'],'correct');
    expect(sent.last['index'],0);
    expect(sent.last['row']['tricks'],[5,5,0]);
    expect(t.takeException(),isNull);
  });

  testWidgets('Leaving forced six spades requires a new whist choice', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(force:true),sent));
    await _field(t,'sec-digit-7');
    await _field(t,'sec-digit-2');
    for (final change in ['sec-level-7','sec-suit-3']) {
      await _field(t,'sec-level-6');
      await _field(t,change);
      await _field(t,'sec-submit');
      expect(sent,isEmpty);
      expect(t.widget<FilterChip>(find.byKey(const Key('sec-whist-1'))).selected,isFalse);
    }
    await _field(t,'sec-whist-2');
    await _field(t,'sec-submit');
    expect(sent.single['row']['whist'],[2]);
  });

  testWidgets('Blind pass-outs do not double a subsequent ordinary contract', (t) async {
    final sent = <Json>[];
    final data = _state();
    data['rules']['blind'] = true;
    await t.pumpWidget(_app(data,sent));
    await _field(t,'sec-mode');
    await _field(t,'sec-kind-pass');
    final passer = find.widgetWithText(FilterChip,'Лев');
    await t.ensureVisible(passer);
    await t.tap(passer);
    await t.pumpAndSettle();
    expect(find.text('Пас втёмную  ·  ×2'),findsOneWidget);
    await _field(t,'sec-kind-play');
    await _field(t,'sec-whist-1');
    await _field(t,'sec-tricks-0','6');
    await _field(t,'sec-tricks-1','3');
    await _field(t,'sec-submit');
    final row = sent.single['row'];
    expect(row['multiplier'],1);
    expect(row['dark_passers'],isNull);
    expect(row['whist'],[1]);
  });

  testWidgets('Clockwise forced whist rotates with the declarer', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(force:true),sent));
    await _field(t,'sec-mode');
    await _field(t,'sec-player-1');
    await _field(t,'sec-tricks-0','2');
    await _field(t,'sec-tricks-1','6');
    await _field(t,'sec-tricks-2','2');
    await _field(t,'sec-submit');
    expect(sent.single['row']['declarer'],1);
    expect(sent.single['row']['whist'],[2,0]);
  });

  testWidgets('Import half-units and directed whists. Invalid precision is rejected.', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(),sent));
    await _field(t,'sec-import');
    expect(find.byKey(const Key('sec-whists-1-1')),findsNothing);
    await _field(t,'sec-pool-0','2');
    await _field(t,'sec-mountain-1','-0,5');
    await _field(t,'sec-whists-1-2','1.25');
    await _field(t,'sec-apply-import');
    expect(sent,isEmpty);
    await _field(t,'sec-whists-1-2','2,5');
    await _field(t,'sec-apply-import');
    expect(sent.single,{
      'op':'import','pool':[4,0,0],'mountain':[0,-1,0],
      'whists':[[0,0,0],[0,0,5],[0,0,0]],
    });
  });

  testWidgets('Winner journal survives a revision and can be undone', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(),sent));
    await _field(t,'sec-event');
    await _field(t,'sec-type-winner');
    await _field(t,'sec-seat-1');
    await _field(t,'sec-add');
    expect(sent.single,{'op':'event','event':{'seat':1,'type':'winner'}});
    await t.pumpWidget(_app(_state(rev:2,draft:[sent.first['event']]),sent));
    await t.pumpAndSettle();
    await _field(t,'sec-undo');
    expect(sent.last,{'op':'undo'});
    await t.pumpWidget(_app(_state(rev:3),sent));
    await t.pumpAndSettle();
    await _field(t,'sec-back');
    await _field(t,'sec-mode');
    expect(t.widget<TextField>(find.byKey(const Key('sec-tricks-1'))).controller!.text,isEmpty);
  });

  testWidgets('Closing a manual pool blocks new rows until a new segment', (t) async {
    final sent = <Json>[];
    await t.pumpWidget(_app(_state(),sent));
    expect(find.byKey(const Key('sec-submit')),findsOneWidget);
    await t.pumpWidget(_app(_state(rev:2)..['closed']=true,sent));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sec-submit')),findsNothing);
    expect(find.text('Пуля закрыта'),findsOneWidget);
    expect(find.text('Исправить сдачу'),findsNothing);
  });
}
