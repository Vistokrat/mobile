import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/menu.dart';

Widget _lobby(VoidCallback play, {bool reduced = false}) => MaterialApp(
  home: Scaffold(body: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: LobbyTable(actions: [
      FilledButton(onPressed: play, child: const Text('Играть')),
    ]),
  )),
);

void main() {
  testWidgets('menu unfolds five cards without moving or disabling Play', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.reset);
    int pressed = 0;
    await t.pumpWidget(_lobby(() => pressed++));
    final play = find.text('Играть');
    final button = t.getCenter(play);
    final cards = find.byType(CardModel);
    expect(cards, findsNWidgets(5));
    expect(t.widgetList<CardModel>(cards).every((c) => c.flip == math.pi), isTrue);
    final start = t.getCenter(cards.first);
    await t.tap(play);
    expect(pressed, 1);
    await t.pump(const Duration(milliseconds: 350));
    expect(t.widget<CardModel>(cards.first).flip, inExclusiveRange(0, math.pi));
    expect(t.widget<CardModel>(cards.last).flip, math.pi);
    expect(t.getCenter(cards.first).dx, lessThan(start.dx));
    expect(t.getCenter(play), button);
    await t.pump(const Duration(milliseconds: 980));
    final lifted = t.getCenter(cards.last);
    await t.pumpAndSettle();
    expect(t.widgetList<CardModel>(cards).every((c) => c.flip == 0), isTrue);
    expect(t.widgetList<CardModel>(cards).map((c) => c.card).toSet().length, 5);
    expect(t.getCenter(cards.last).dy, lessThan(lifted.dy));
    expect(t.getCenter(cards.first).dx, lessThan(start.dx - 30));
    expect(t.getCenter(play), button);
    expect(t.takeException(), isNull);
  });

  testWidgets('reduced motion presents the settled fan on the first frame', (t) async {
    await t.pumpWidget(_lobby(() {}, reduced: true));
    final cards = find.byType(CardModel);
    expect(cards, findsNWidgets(5));
    expect(t.widgetList<CardModel>(cards).every((c) => c.flip == 0), isTrue);
    final positions = [for (var i = 0; i < 5; i++) t.getCenter(cards.at(i))];
    await t.pump(const Duration(milliseconds: 340));
    expect([for (var i = 0; i < 5; i++) t.getCenter(cards.at(i))], positions);
    expect(t.binding.transientCallbackCount, 0);
    expect(t.takeException(), isNull);
  });
}
