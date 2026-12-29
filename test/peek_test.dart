import 'package:material_ui/material_ui.dart';
import 'package:preferans/clay_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/setup.dart';
import 'package:preferans/application.dart';
import 'live_table_test.dart' show screen,state;
import 'clock_recovery_test.dart' show turn;
import 'dart:io';

class _Recorder implements Engine {
  @override
  final log = ClientLog(Directory.current);
  final commands = <Data>[];

  @override
  Future<Data> call(Data command) async {
    commands.add(command);
    final next = turn(3);
    next['state']['peek'] = {'caught':true};
    next['state']['elapsed_ms'] = command['elapsed_ms'];
    return next;
  }
}

void main() {
  final choose = find.byKey(const Key('peek-choose'));
  final seat = find.byKey(const Key('peek-seat-1'));
  final ready = <String,dynamic>{'targets':[1,2]};
  testWidgets('only solo setup can opt in, leaving solo clears it', (t) async {
    final preset = <String,dynamic>{
      'profile':'sochi','progress':[1,2],'starts':[6,7],'target':20,
      'escape':0,'zero':'mountain',
      for(final key in ['stalingrad','whist_ten','half','gentle','return_half',
        'second_responsible','open_lead','kitty_bonus','reject_kitty',
        'no_kitty_misere','shared_misere','blind','repeat_pass','exit_on_loss',
        'reveal_pass','dealer_zero','penalties'])key:false,
    };
    Widget setup(bool manual) => MaterialApp(home:Setup(key:ValueKey(manual),
        manual:manual,presets:[preset],variants:const {}));
    await t.pumpWidget(setup(false));
    final option = find.byKey(const Key('allow-peek'));
    expect(t.widget<ClaySwitchTile>(option).value,isFalse);
    await t.tap(option);
    await t.pumpAndSettle();
    expect(t.widget<ClaySwitchTile>(option).value,isTrue);
    await t.tap(find.byKey(const Key('people-2')));
    await t.pumpAndSettle();
    expect(option,findsNothing);
    await t.tap(find.byKey(const Key('people-1')));
    await t.pumpAndSettle();
    expect(t.widget<ClaySwitchTile>(option).value,isFalse);
    await t.pumpWidget(setup(true));
    await t.pumpAndSettle();
    expect(option,findsNothing);
  });
  testWidgets('choose, cancel, reveal and keep selection on a narrow phone', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,640);
    addTearDown(t.view.reset);
    final sent=<Data>[];
    await t.pumpWidget(screen(state(),sent));
    expect(choose,findsNothing);
    final original=state()..['peek']=ready;
    await t.pumpWidget(screen(original,sent));
    await t.pumpAndSettle();
    await t.tap(choose);
    await t.pumpAndSettle();
    expect(seat,findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    final legal=find.byKey(const Key('live-card-9'));
    await t.ensureVisible(legal);
    await t.tap(legal);
    await t.pumpAndSettle();
    await t.tap(choose);
    await t.pumpAndSettle();
    await t.tap(seat);
    await t.pumpAndSettle();
    expect(sent,[{'op':'peek_start','target':1}]);
    final after=state()..['peek']={'target':1,'card':31};
    await t.pumpWidget(screen(after,sent));
    await t.pumpAndSettle();
    expect(choose,findsNothing);
    expect(find.text('Туз червей'),findsOneWidget);
    await t.tap(find.byKey(const Key('live-confirm')));
    expect(sent.last,{'op':'act','id':'card:9'});
    expect(t.takeException(),isNull);
  });
  testWidgets('caught persists and reopens only in a new deal, no stale sheet', (t) async {
    final sent=<Data>[];
    await t.pumpWidget(screen(state()..['peek']=ready,sent));
    await t.tap(choose);
    await t.pumpAndSettle();
    await t.pumpWidget(screen(state()..['peek']={'caught':true},sent));
    await t.pumpAndSettle();
    expect(seat,findsNothing);
    expect(choose,findsNothing);
    expect(find.textContaining('Вас заметили'),findsOneWidget);
    expect(sent,isEmpty);
    await t.pumpWidget(screen(state()..['deal']=2..['peek']=ready,sent));
    await t.pumpAndSettle();
    expect(choose,findsOneWidget);
    await t.pumpWidget(screen(state()..['viewer']=0..['peek']=ready,sent));
    await t.pumpAndSettle();
    expect(choose,findsNothing);
  });
  testWidgets('timed peek uses the same decision and never restores free seconds', (t) async {
    final engine=_Recorder();
    final initial=turn(2);
    initial['state']['elapsed_ms']=12000;
    initial['state']['peek']=ready;
    await t.pumpWidget(MaterialApp(home:MatchScreen(engine:engine,initial:initial,
        presets:const [],variants:const {})));
    await t.tap(choose);
    await t.pumpAndSettle();
    await t.tap(seat);
    await t.pumpAndSettle();
    final cmd=engine.commands.single;
    expect(cmd['op'],'peek_start');
    expect(cmd['elapsed_ms'],greaterThanOrEqualTo(12000));
    final table=t.widget<LiveTable>(find.byType(LiveTable));
    expect(table.clock!.free,lessThanOrEqualTo(8000));
    expect(table.clock!.running,isTrue);
    expect(find.byKey(const Key('peek-caught')),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
