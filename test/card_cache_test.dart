import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/deck.dart';

void main() {
  testWidgets('Evicting textures, memory pressure and changing density keep the deck usable', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    Future<void> draw(double angle) async {
      await t.pumpWidget(MaterialApp(home:Scaffold(body:Wrap(children:[
        for (final suit in Suit.values)
          for (final rank in Rank.values)
            CardModel((rank:rank,suit:suit), width:32, flip:angle),
      ]))));
      expect(find.byType(CardModel), findsNWidgets(32));
      expect(t.takeException(), isNull);
    }
    await draw(0);
    await draw(math.pi);
    t.binding.handleMemoryPressure();
    await draw(math.pi/2);
    t.view.devicePixelRatio = 2;
    await draw(0);
    await draw(math.pi);
    expect(t.takeException(), isNull);
  });
}
