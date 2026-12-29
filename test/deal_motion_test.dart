import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/deal_motion.dart';

void main() {
  test('five rounds, three hands, two cards per hand and a separate kitty', () {
    final slots = <int>[];
    for (var round = 0; round < 5; round++) {
      for (var hand = 0; hand < 3; hand++) {
        for (var card = 0; card < 2; card++) {
          slots.add(dealSlot(round, hand, card));
        }
      }
    }
    expect(slots, [for (int i = 0; i < 32; i++) if (i != 12 && i != 13) i]);
    expect(slots.toSet(), hasLength(30));
    expect(slots, isNot(contains(12)));
    expect(slots, isNot(contains(13)));
    expect(() => (dealSlot as dynamic)(0, 0, '1'), throwsA(isA<TypeError>()));
  });
}
