import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/pool_board.dart';

void main(){
  test('Paper directions at every viewer rotation',(){
    for(final n in [3,4]){
      final seats=n==3?[0,2,1]:[0,1,2,3];
      final edges=n==3?[[1,2],[0,1],[0,2]]:[[3,2,1],[0,3,2],[3,0,1],[0,1,2]];
      for(var shift=0;shift<n;shift++){
        for(var pos=0;pos<n;pos++){
          final local=sheetRecipients(n,(seats[pos]+shift)%n);
          expect(pos>=2?local.reversed:local,edges[pos].map((s)=>(s+shift)%n));
        }
      }
    }
  });
}
