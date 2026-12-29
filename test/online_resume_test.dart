import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online_api.dart';

class _Local implements OnlineStore {
  String? record;
  bool refuseDeletion = false;
  @override
  Future<String?> read() async => record;
  @override
  Future<void> save(String? value) async {
    if (value == null && refuseDeletion) throw const OnlineError('storage');
    record = value;
  }
}

void main() {
  const root = String.fromEnvironment('PREF_ONLINE_ROOT');
  final seat = {'seat': 2, 'room': '000001', 'token': 'a' * 32, 'root': root};

  test('failed deletion retains a usable seat until retry', () async {
    final store = _Local()..record=jsonEncode(seat)..refuseDeletion=true;
    final api=OnlineApi(store:store);
    await api.restore();
    await expectLater(api.forget(), throwsA(isA<OnlineError>()));
    expect(api.connected,isTrue);
    expect(store.record,isNotNull);
    store.refuseDeletion=false;
    await api.forget();
    expect(api.connected,isFalse);
    expect(store.record,isNull);
  });

  test('closing the client retains the seat and explicit leave erases it', () async {
    final store = _Local()..record=jsonEncode(seat);
    final first = OnlineApi(store: store);
    await first.restore();
    expect(first.connected, isTrue);
    expect(first.seat, 2);
    first.close();
    expect(first.connected, isFalse);
    final second = OnlineApi(store: store);
    await second.restore();
    expect(second.code, '000001');
    await second.forget();
    expect(store.record,isNull);
    expect(second.connected,isFalse);
  });

  test('broken or foreign records cannot restore seats', () async {
    for(final value in ['broken',jsonEncode({...seat, 'root':'another'}),
        jsonEncode({...seat,'seat':6}), jsonEncode({...seat,'token':'invalid'})]) {
      final store=_Local()..record=value;
      final api=OnlineApi(store:store);
      await api.restore();
      expect(api.connected,isFalse);
      expect(store.record,isNull);
    }
  });

  test('an in-flight read cannot re-admit a player after exit', () async {
    final store=_Local()..record=jsonEncode(seat);
    final api=OnlineApi(store:store);
    final task=api.restore();
    await api.forget();
    await task;
    expect(api.connected,isFalse);
    expect(store.record,isNull);
  });

  test('an incompatible vote, clock or distribution is rejected', () {
    final state=<String,dynamic>{'humans':3, 'closed':false,'active':[0,1,2],
      'game':{'phase':'play','actor':1,'tricks':[1,1,0]}};
    final proposal=<String,dynamic>{'yes':1,'no':0,'mine':'','by':1,'id':'x'*26,
      'needed':3,'kind':'round','leftMs':30000,'tricks':[1,9,0]};
    final control=<String,dynamic>{'generation':1,'used':false,'pausedMs':0,'vote':proposal};
    validateControl(control,state);
    for(final invalid in [
      {...control,'pausedMs':1}, {...control,'vote':null,'pausedMs':90001},
      {...control,'vote':{...proposal,'leftMs':0}},
      {...control,'vote':{...proposal,'tricks':[0,10,0]}},
      {...control,'vote':{...proposal,'tricks':[1,9,1]}},
      {...control,'vote':{...proposal,'needed':2}},
    ]) {
      expect(()=>validateControl(invalid,state),throwsA(isA<OnlineError>()));
    }
  });
}
