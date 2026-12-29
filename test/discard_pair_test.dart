import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/decision_clock.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/engine.dart' show Data;
import 'package:preferans/live_table.dart';
import 'package:preferans/table_preferences.dart';

import 'card_pull_test.dart' show card, start, target;
import 'live_table_test.dart' show state;

Data discard({int count = 12}) {
  final hand = [0, 1, 7, 8, 9, 10, 12, 18, 19, 21, 24, 31].take(count).toList();
  final view = state(phase: 'discard', actions: [
    for (final id in hand) {'id': 'card:$id', 'label': 'Карта', 'card': id},
  ]);
  view['_rev'] = 7;
  view['game']['hand'] = hand;
  view['game']['title'] = 'Снос · осталось ${count - 10}';
  view['game']['kitty'] = [7, 9];
  return view;
}

Widget table(Data data, List<Data> sent, {bool paused = false, bool coach = false,
    DecisionClock? clock}) => MaterialApp(home: Scaffold(body: LiveTable(
  state: data, send: sent.add, busy: false, paused: paused, clock: clock,
  preferences: const TablePreferences(descending: true, spread: true),
  coach: coach,
)));

final confirm = find.byKey(const Key('live-confirm'));
Finder mark(int id) => find.byKey(Key('discard-mark-$id'));
VoidCallback? submit(WidgetTester t) => t.widget<FilledButton>(confirm).onPressed;

Future<void> pick(WidgetTester t, int id) async {
  await t.ensureVisible(card(id));
  await t.pumpAndSettle();
  await t.tap(card(id));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('320 dp: raise two cards, block a third, replace and confirm once', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.reset);
    final sent = <Data>[];
    await t.pumpWidget(table(discard(), sent));
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('Снести'), findsOneWidget);
    expect(submit(t), isNull);
    expect(t.getSize(card(7)).width, greaterThanOrEqualTo(48));
    double lift(int id) => t.getCenter(find.descendant(
      of: card(id), matching: find.byType(CardModel))).dy - t.getCenter(card(id)).dy;
    final initial = [lift(7), lift(31)];
    await pick(t, 7);
    expect(find.text('1/2'), findsOneWidget);
    expect(submit(t), isNull);
    await t.tap(confirm);
    await pick(t, 31);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.text('Снести Т♠ и Т♥'), findsOneWidget);
    expect(mark(7), findsOneWidget);
    expect(mark(31), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
    expect(lift(7), lessThan(initial.first));
    expect(lift(31), lessThan(initial.last));
    final stale = submit(t)!;
    await pick(t, 18);
    expect(mark(18), findsNothing);
    await pick(t, 7);
    expect(mark(7), findsNothing);
    expect(submit(t), isNull);
    await pick(t, 0);
    expect(find.text('Снести Т♥ и 7♠'), findsOneWidget);
    stale();
    expect(sent, isEmpty);
    await t.tap(confirm);
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(sent, [{'op': 'act', 'id': 'discard:31:0'}]);
    expect(submit(t), isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('Two drags select locally and the coach explains confirmation', (t) async {
    final sent = <Data>[];
    await t.pumpWidget(table(discard(), sent, coach: true));
    expect(find.textContaining('Нажмите на две карты'), findsOneWidget);
    for (final id in [9, 7]) {
      final finger = await start(t, card(id));
      await finger.moveTo(t.getCenter(target));
      await finger.up();
      await t.pumpAndSettle();
      expect(mark(id), findsOneWidget);
      expect(sent, isEmpty);
    }
    expect(find.textContaining('Проверьте карты на кнопке «Снести»'), findsOneWidget);
    expect(find.text('Снести 8♣ и Т♠'), findsOneWidget);
    final held = await t.startGesture(t.getCenter(card(9)));
    await t.tap(confirm);
    await held.up();
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(sent, [{'op': 'act', 'id': 'discard:9:7'}]);
  });

  testWidgets('Disconnect and revision change invalidate a selection and a held drag', (t) async {
    final data = discard();
    final sent = <Data>[];
    await t.pumpWidget(table(data, sent));
    await pick(t, 7);
    await pick(t, 18);
    final stale = submit(t)!;
    await t.pumpWidget(table(data, sent, paused: true));
    expect(submit(t), isNull);
    expect(find.text('0/2'), findsOneWidget);
    await t.pumpWidget(table(data, sent));
    stale();
    await pick(t, 7);
    final held = await start(t, card(18));
    await held.moveTo(t.getCenter(target));
    await t.pumpWidget(table({...data, '_rev': 8}, sent));
    await held.up();
    await t.pumpAndSettle();
    expect(find.text('0/2'), findsOneWidget);
    expect(submit(t), isNull);
    expect(sent, isEmpty);
  });

  testWidgets('Recheck both legal actions when the confirm callback runs', (t) async {
    final data = discard();
    final sent = <Data>[];
    await t.pumpWidget(table(data, sent));
    await pick(t, 7);
    await pick(t, 18);
    final pending = submit(t)!;
    (data['game']['actions'] as List).removeWhere((a) => a['card'] == 7);
    pending();
    expect(sent, isEmpty);
  });

  testWidgets('An expired decision belongs only to the timeout handler', (t) async {
    final data = discard()..['reserves'] = [0];
    final sent = <Data>[];
    final expired = <int>[];
    var now = 0;
    final clock = DecisionClock(onExpire: expired.add, now: () => now);
    addTearDown(clock.dispose);
    await t.pumpWidget(table(data, sent, clock: clock));
    await pick(t, 0);
    await pick(t, 1);
    now = graceMs;
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(expired, [7]);
    expect(sent, isEmpty);
    expect(submit(t), isNull);
  });

  testWidgets('Restored half-discard sends only the remaining card', (t) async {
    final sent = <Data>[];
    await t.pumpWidget(table(discard(count: 11), sent));
    expect(find.text('Снести'), findsOneWidget);
    await pick(t, 7);
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(sent, [{'op': 'act', 'id': 'card:7'}]);
  });
}
