import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/deck.dart';

import 'live_table_test.dart' show screen, state;

void main() {
  testWidgets('deal keeps landed cards while the next cards still fly', (t) async {
    final sent = <Map<String, dynamic>>[];
    final data = state(phase: 'bid', humans: 2);
    await t.pumpWidget(screen(data, sent, deal: true));
    await t.pump(const Duration(milliseconds: 630));
    Finder slot(int i) => find.descendant(
      of: find.byKey(const Key('deal-flight')),
      matching: find.byKey(ValueKey(i)),
    );
    final landed = t.widget(slot(0));
    final flying = t.getCenter(find.descendant(
      of: slot(16), matching: find.byType(CardModel)));
    await t.pump(const Duration(milliseconds: 40));
    expect(t.getCenter(find.descendant(
      of: slot(16), matching: find.byType(CardModel))), isNot(flying));
    expect(t.widget(slot(0)), same(landed));
    await t.pumpWidget(screen(data, sent, deal: true, reduced: true));
    expect(find.byType(CardModel), findsNothing);
    expect(find.text('Передайте телефон'), findsOneWidget);
    await t.pumpAndSettle();
    expect(sent, isEmpty);
  });

  testWidgets('a played card moves without replacing its face', (t) async {
    final sent = <Map<String, dynamic>>[];
    final data = state();
    data['game']['table'] = [
      {'seat': 1, 'card': 17},
    ];
    await t.pumpWidget(screen(data, sent));
    final card = find.bySemanticsLabel('Восьмёрка бубен');
    final model = find.descendant(of: card, matching: find.byType(CardModel));
    final face = t.widget(model);
    final from = t.getCenter(card);
    await t.pump(const Duration(milliseconds: 80));
    final midway = t.getCenter(card);
    expect(midway, isNot(from));
    expect(t.widget(model), same(face));
    await t.pumpWidget(screen(data, sent, reduced: true));
    final end = t.getCenter(card);
    expect(end, isNot(midway));
    await t.pumpAndSettle();
    expect(t.getCenter(card), end);
    expect(sent, isEmpty);
  });

  testWidgets('trick holds its cards still before gathering them', (t) async {
    final sent = <Map<String, dynamic>>[];
    await t.pumpWidget(screen(state(), sent));
    final data = state();
    data['game']['last'] = [
      for (int i = 0; i < 3; i++) {'seat': i, 'card': 17 + i},
    ];
    data['game']['last_winner'] = 2;
    data['game']['tricks'] = [0, 0, 1];
    await t.pumpWidget(screen(data, sent));
    await t.pump(const Duration(milliseconds: 310));
    final label = find.text('Взятку взял · Игорь');
    final trick = find.ancestor(of: label, matching: find.byType(Stack)).first;
    final held = t.widget(trick);
    final card = find.bySemanticsLabel('Восьмёрка бубен');
    final position = t.getCenter(card);
    await t.pump(const Duration(milliseconds: 140));
    expect(t.widget(trick), same(held));
    expect(t.getCenter(card), position);
    await t.pump(const Duration(milliseconds: 290));
    expect(t.getCenter(card), isNot(position));
    await t.pumpAndSettle();
    expect(card, findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('drag only changes target on entry and exit, cancel never sends', (t) async {
    final sent = <Map<String, dynamic>>[];
    await t.pumpWidget(screen(state(), sent));
    final source = find.byKey(const Key('live-card-9'));
    await t.ensureVisible(source);
    await t.pumpAndSettle();
    final finger = await t.startGesture(t.getCenter(source));
    await finger.moveBy(const Offset(0, -40));
    await t.pumpAndSettle();
    final target = find.byKey(const Key('pull-target'));
    final floating = find.byKey(const Key('pull-floating'));
    final outside = t.widget(target);
    final start = t.getCenter(floating);
    await finger.moveBy(const Offset(-15, 0));
    await t.pump();
    expect(t.getCenter(floating).dx, closeTo(start.dx - 15, .01));
    expect(t.widget(target), same(outside));
    await finger.moveTo(t.getCenter(target));
    await t.pump();
    expect(find.text('Отпустите'), findsOneWidget);
    await finger.moveTo(t.getCenter(source));
    await t.pump();
    expect(find.text('Отпустите'), findsNothing);
    await finger.cancel();
    await t.pumpAndSettle();
    expect(floating, findsNothing);
    expect(sent, isEmpty);
  });
}
