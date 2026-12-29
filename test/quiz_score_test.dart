import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/quiz_score.dart';

void main() {
  test('Every prefix counts first answers and never credits retries', () {
    for (var n=0;n<=5;n++) {
      for (var pattern=0;pattern<(1<<n);pattern++) {
        final attempts=List.generate(n,(i)=>pattern & (1<<i)==0?1:2);
        final copy=List<int>.of(attempts);
        expect(firstTryCount(attempts),attempts.where((item)=>item==1).length);
        expect(attempts,copy);
      }
    }
    expect(firstTryCount([2,1,2,1,2]),2);
    expect(firstTryCount([2,2,2,2,2]),0);
  });
}
