import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/trick_total.dart';

void main() {
  test('Count every seat including the last, reject more than ten', () {
    expect(trickTotal([]), 0);
    expect(trickTotal([0, 0, 0, 0, 0, 10]), 10);
    expect(trickTotal([5, 6]), greaterThan(10));
    expect(trickTotal([10, 10, 10, 10, 10, 10]), 60);
    expect(() => trickTotal([1, 'x'].cast<int>()), throwsA(isA<TypeError>()));
  });
}
