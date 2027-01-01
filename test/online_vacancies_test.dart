import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online_vacancies.dart';

void main() {
  test('private fill counts only vacant human seats', () {
    expect(seatsToFill(6, 1, 0), 5);
    expect(seatsToFill(6, 2, 1), 3);
    expect(seatsToFill(6, 5, 0), 1);
    expect(seatsToFill(2, 1, 1), 0);
    expect(seatsToFill(6, 6, 5), 0);
    expect(() => (seatsToFill as dynamic)(6, '2', 0), throwsA(isA<TypeError>()));
  });

  test('every supported capacity fills to the limit without replacing seats', () {
    for (var seats = 2; seats <= 6; seats++) {
      for (var members = 1; members <= 6; members++) {
        for (var bots = 0; bots <= 5; bots++) {
          final free = seatsToFill(seats, members, bots);
          expect(free, inInclusiveRange(0, 5));
          if (members + bots >= seats) {
            expect(free, 0);
          } else {
            expect(free + members + bots, seats);
          }
        }
      }
    }
  });
}
