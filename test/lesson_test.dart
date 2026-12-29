import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/guide.dart';
import 'package:preferans/lesson_score.dart';

void main() {
  test('contract shortfall and invalid type', () {
    for (var order = 6; order <= 10; order++) {
      for (var got = 0; got <= 10; got++) {
        expect(missingTricks(order, got), (order-got).clamp(0, 10));
      }
    }
    final dynamic wrong = '6';
    expect(() => missingTricks(6, wrong), throwsA(isA<TypeError>()));
  });

  test('ten legal tricks from one complete deck', () {
    final hands = List.generate(3, (_) => <String>{});
    for (final trick in lessonTricks) {
      for (final (j,card) in trick.cards.indexed) {
        hands[(trick.lead+j)%3].add(card);
      }
    }
    expect(hands.map((h)=>h.length),[10,10,10]);
    const ranks=['7','8','9','10','В','Д','К','Т'];
    expect({...hands.expand((h)=>h),'7♣','7♦'},
      {for(final suit in ['♠','♣','♦','♥']) for(final r in ranks) '$r$suit'});
    var leader=1;
    final scores=[0,0,0];
    for(final trick in lessonTricks){
      expect(trick.lead,leader);
      final leadSuit=trick.cards.first.characters.last;
      int best=-1;
      for(final (j,card) in trick.cards.indexed){
        final seat=(j+trick.lead)%3;
        final hand=hands[seat];
        final suit=card.characters.last;
        if(hand.any((c)=>c.endsWith(leadSuit))){
          expect(suit,leadSuit);
        } else if(hand.any((c)=>c.endsWith('♥'))){
          expect(suit,'♥');
        }
        expect(hand.remove(card),isTrue);
        final strength=(suit=='♥'?16:suit==leadSuit?8:0)+ranks.indexOf(card.substring(0,card.length-1));
        if(strength>best){best=strength;leader=seat;}
      }
      expect(leader,trick.winner);
      scores[leader]++;
    }
    expect(scores,[6,2,2]);
  });

  testWidgets('wrong suit cannot advance, narrow tutorial finishes', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    var completed=false;
    await t.pumpWidget(MaterialApp(home:Guide(exercise:const SizedBox(), onFinish:()=>completed=true)));
    Future<void> tap(Finder f)async{
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
    }
    Future<void> label(String s)=>tap(find.text(s));
    Future<void> card(String s)=>tap(find.byKey(ValueKey('lesson-$s')));
    await label('Начать обучение');
    await label('10');
    await label('6 червей');
    await card('Т♠');
    await card('7♦');
    await label('Снести · 2 из 2');
    expect(find.textContaining('оставим старшие'),findsOneWidget);
    await card('Т♠');
    await card('7♣');
    await label('Снести · 2 из 2');
    await label('Заказать 6 червей');
    await card('Т♥');
    expect(find.textContaining('Нужно ответить'),findsOneWidget);
    expect(find.text('Следующая взятка'),findsNothing);
    for(final (i,trick) in lessonTricks.indexed){
      await card(trick.cards[(3-trick.lead)%3]);
      await label(i==9?'Посчитать очки':'Следующая взятка');
    }
    await label('Ещё 2 в пулю');
    expect(completed,isFalse);
    await label('2 в гору');
    await label('В главное меню');
    expect(completed,isTrue);
  });
}
