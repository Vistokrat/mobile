import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/online.dart';
import 'package:preferans/online_api.dart';
import 'package:preferans/platform/online_store.dart';

import 'live_table_test.dart' as fixture;

typedef _Data = Map<String, dynamic>;

class _Store implements OnlineStore {
  String? value;
  bool fail = false;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> save(String? next) async {
    if (fail) throw const OnlineError('storage');
    value = next;
  }
}

class _Transport implements OnlineTransport {
  _Transport(this.respond);
  final _Data Function(String route, _Data body) respond;

  @override
  void disconnect() {}

  @override
  Future<_Data> post(String route, _Data body,
      {required String? session, required bool Function() current}) async {
    expect(current(), isTrue);
    return respond(route, body);
  }
}

_Data _seat(int seat) => {'room': '123456', 'seat': seat, 'token': 'a' * 32};

_Data _snapshot() => {
  ...fixture.state(humans: 3),
  'mode': 'digital', 'viewer': 0, 'seat': 0, 'audited': true, 'closed': false,
  'rules': {'profile': 'sochi', 'target': 10},
  'balances': [0, 0, 0], 'total': [0, 0, 0],
  'ledger': {
    'pool': [0, 0, 0], 'mountain': [0, 0, 0],
    'whists': List.generate(3, (_) => [0, 0, 0]),
  },
};

Matcher _error(String code) =>
    throwsA(isA<OnlineError>().having((e) => e.code, 'code', code));

void main() {
  test('An acknowledged move fences late polls and repeated submissions', () async {
    var sent = 0;
    var revision = 2;
    final api = OnlineApi(transport: _Transport((route, body) {
      if (route == 'create') return _seat(0);
      if (route == 'view') {
        return {
          'ok':true, 'rev':revision, 'state':_snapshot(), 'players':[null, null, null],
          'levels':<int>[], 'control':{'generation':0, 'pausedMs':0, 'used':false, 'vote':null},
        };
      }
      expect(route, 'act');
      sent++;
      return {'ok':true, 'rev':3};
    }));
    addTearDown(api.close);
    await api.create(3, 10);
    await api.view();
    final first = api.act(2, 'card:9');
    await expectLater(api.act(2, 'card:9'), _error('stale_revision'));
    await first;
    await expectLater(api.act(2, 'card:9'), _error('stale_revision'));
    expect(sent, 1);
    await expectLater(api.view(), _error('stale_revision'));
    revision = 3;
    expect((await api.view())['rev'], 3);
    await api.forget();
    await api.create(3, 10);
    revision = 1;
    expect((await api.view())['rev'], 1);
  });

  for (final operation in ['end', 'vote', 'next']) {
    test('A completed $operation cannot bring an older hand back', () async {
      var writes = 0;
      num accepted = 3.0;
      final api = OnlineApi(transport: _Transport((route, body) {
        if (route == 'create') return _seat(0);
        if (route == 'view') {
          return {
            'ok':true, 'rev':2, 'state':_snapshot(), 'players':[null, null, null],
            'levels':<int>[], 'control':{'generation':0, 'pausedMs':0, 'used':false, 'vote':null},
          };
        }
        expect(route, operation == 'end' ? 'propose' : operation);
        writes++;
        return {'ok':true, 'rev':accepted};
      }));
      addTearDown(api.close);
      await api.create(3, 10);
      await api.view();
      Future<void> send() => switch (operation) {
        'end' => api.propose(2, 0, 'end'),
        'vote' => api.vote(2, 'ballot1', true),
        _ => api.next(2),
      };
      await expectLater(send(), _error('invalid_response'));
      expect((await api.view())['rev'], 2);
      accepted = 3;
      await send();
      await expectLater(api.view(), _error('stale_revision'));
      await expectLater(send(), _error('stale_revision'));
      expect(writes, 2);
    });
  }

  test('A waiting fourth seat cannot be dealt a private bidding hand', () {
    final state = _snapshot();
    final game = state['game'] as _Data;
    final waiting = <String,dynamic>{
      ...state, 'seat':3, 'viewer':3, 'dealer':3, 'humans':4,
      'names':['Лев','Анна','Игорь','Ася'], 'active':[0,1,2],
      'balances':[0,0,0,0], 'total':[0,0,0,0],
      'ledger':{
        'pool':[0,0,0,0], 'mountain':[0,0,0,0],
        'whists':List.generate(4, (_) => [0,0,0,0]),
      },
      'game':{...game, 'phase':'bid', 'contract':'', 'tricks':[0,0,0,0],
        'actions':[], 'hand':<int>[]},
    };
    validateSeatView(waiting, 3, 4, 10);
    waiting['game']['hand'] = <int>[19];
    expect(() => validateSeatView(waiting, 3, 4, 10), _error('invalid_response'));
  });

  test('Only visible legal cards and open defenders reach the table', () {
    final state = _snapshot();
    final game = state['game'] as _Data;
    void check(_Data patch, {bool valid = false}) {
      void validate() => validateSeatView({...state,'game':{...game,...patch}}, 0, 3, 10);
      expect(validate, valid ? returnsNormally : _error('invalid_response'));
    }
    final defense = [{'seat':1,'cards':[19,20]}];
    check({'declarer':2,'open':defense}, valid:true);
    check({'declarer':2,'open':defense,'phase':'bid','actions':[]});
    check({'declarer':1,'open':defense});
    check({'declarer':2,'open':[...defense,...defense]});
    check({'contract':'Распасы','declarer':null,'open':defense});
    check({'phase':'claim','actions':[]});
    check({'phase':'vote','actions':[]});
    for (final key in ['table', 'last']) {
      check({'contract':'Распасы',key:[{'card':15,'seat':3}]}, valid:true);
      check({'contract':'Распасы',key:[{'card':15,'seat':3.0}]});
    }
    check({'phase':'bid','kitty':[20,21],'actions':[]});
    check({'actions':[{'id':'card:23','card':23,'label':'23'}]});
    check({'actions':[...game['actions'], ...game['actions']]});
    check({'table':[{'card':15,'seat':2},{'card':15,'seat':1}]});
    check({'phase':'bid','hand':[9],'actions':[]});
    check({'phase':'bid','actions':[]}, valid:true);
    expect(() => validateSeatView({...state,'solo_hand':[20]}, 0, 3, 10),
        _error('invalid_response'));
    expect(() => validateSeatView({...state,'viewer':0.0}, 0, 3, 10),
        _error('invalid_response'));
  });

  testWidgets('Build timeout releases admission without sending or reserving a seat', (t) async {
    final store = _Store();
    var attempts = 0, clients = 0;
    final api = OnlineApi(store: store, readBuild: () {
      if (++attempts == 1) return Completer<ClientBuild>().future;
      throw const FormatException('unreadable build');
    });
    await HttpOverrides.runZoned(() async {
      Object? failure;
      unawaited(api.create(3, 10).catchError((Object error) { failure = error; }));
      await t.pump(const Duration(seconds: 9));
      expect(failure, isA<OnlineError>().having((e) => e.code, 'code', 'connection'));
      await expectLater(api.create(3, 10), _error('build_unavailable'));
      expect(attempts, 2);
      expect(api.hasPendingAdmission, isFalse);
      expect(store.value, isNull);
      expect(clients, 0);
    }, createHttpClient: (_) {
      clients++;
      fail('Admission must not start a network exchange');
    });
    api.close();
  });

  test('Rejected revisions and player lists cannot advance either cursor', () async {
    var revision = 2, generation = 0;
    var players = <dynamic>[null, null, null];
    final api = OnlineApi(transport: _Transport((route, body) {
      if (route == 'create') return _seat(0);
      if (route == 'act') {
        expect(body['generation'], 0);
        return {'ok':true, 'rev':4};
      }
      expect(route, 'view');
      return {'ok':true, 'rev':revision, 'state':_snapshot(), 'players':players,
        'levels':<int>[], 'control':{'generation':generation, 'pausedMs':0,
          'used':false, 'vote':null}};
    }));
    await api.create(3, 10);
    expect((await api.view())['rev'], 2);
    generation = 9;
    revision = 1;
    await expectLater(api.view(), _error('stale_revision'));
    revision = 8;
    players = [];
    await expectLater(api.view(), _error('invalid_response'));
    players = [null, {'nick': 1}, null];
    await expectLater(api.view(), _error('invalid_response'));
    players = [null, null, null];
    revision = 3;
    generation = 0;
    expect((await api.view())['rev'], 3);
    await api.act(3, 'pass');
    revision = 4;
    generation = 1;
    expect((await api.view())['rev'], 4);
    revision = 8;
    generation = 0;
    await expectLater(api.view(), _error('stale_revision'));
    revision = 4;
    generation = 2;
    expect((await api.view())['rev'], 4);
    await api.forget();
    await api.create(3, 10);
    revision = 1;
    generation = 0;
    expect((await api.view())['rev'], 1);
    api.close();
  });

  test('Local profiles cannot resume or delete another seat or pending invite', () async {
    final backing = _Store();
    final a = ScopedOnlineStore(backing, 'main');
    final b = ScopedOnlineStore(backing, 'other');
    final network = _Transport((_, _) => throw const OnlineError('connection'));
    final first = OnlineApi(store: a, transport: network);
    await expectLater(first.takeSeat('a' * 64, invite: 'i' * 24), _error('connection'));
    first.close();
    final second = OnlineApi(store: b, transport: _Transport((_, _) => _seat(0)));
    await second.restore();
    expect(second.connected || second.hasPendingAdmission, isFalse);
    await second.create(3, 10);
    final restored = OnlineApi(store: a, transport: _Transport((route, body) {
      expect(route, 'join');
      expect(body['invite'], 'i' * 24);
      expect(body['profileKey'], 'a' * 64);
      return _seat(2);
    }));
    await restored.restore();
    expect(restored.connected, isFalse);
    expect(restored.hasPendingAdmission, isTrue);
    await expectLater(restored.join('999999'), _error('admission_pending'));
    await restored.retryAdmission();
    expect(restored.seat, 2);
    await second.forget();
    expect(await b.read(), isNull);
    final again = OnlineApi(store: a);
    await again.restore();
    expect(again.seat, 2);
  });

  test('Legacy records need confirmation on shared devices and survive other writes', () async {
    final backing = _Store()..value = jsonEncode({'key': 'a' * 64});
    final a = ScopedOnlineStore(backing, 'main');
    final b = ScopedOnlineStore(backing, 'other');
    expect(await b.read(), isNull);
    await b.save(jsonEncode({'key': 'b' * 64}));
    await expectLater(a.read(), _error('legacy_profile'));
    await a.claimLegacy();
    expect(jsonDecode((await a.read())!)['key'], 'a' * 64);
    expect(jsonDecode((await b.read())!)['key'], 'b' * 64);
    await expectLater(b.save(jsonEncode({'key': 'x' * 4096})), _error('storage'));
    expect(jsonDecode((await a.read())!)['key'], 'a' * 64);
    expect(jsonDecode((await b.read())!)['key'], 'b' * 64);
  });

  test('Read old owner records and never rewrite unknown storage formats', () async {
    final store = _Store()..value = jsonEncode({'owners':{
      'main':{'key':'first'}, 'other':{'key':'second'},
    }});
    final main = ScopedOnlineStore(store, 'main');
    expect(jsonDecode((await main.read())!)['key'], 'first');
    await main.save(jsonEncode({'key':'changed'}));
    expect(jsonDecode(store.value!)['version'], 1);
    expect(jsonDecode(store.value!)['owners']['other']['key'], 'second');
    for (final version in [null, 2, '1', 1.0, true, -1]) {
      for (final row in [{'owners':{}}, {'key':'old'}]) {
        final before = jsonEncode({...row, 'version':version});
        store.value = before;
        await expectLater(main.read(), _error('storage'));
        await expectLater(main.claimLegacy(), _error('storage'));
        await expectLater(main.save(null), _error('storage'));
        await expectLater(main.save('{}'), _error('storage'));
        expect(store.value, before);
      }
    }
  });

  test('Restart after losing the final seat response reuses the saved request', () async {
    final store = _Store();
    _Data? original;
    final network = _Transport((route, body) {
      expect(route, 'join');
      if (original == null) {
        original = {...body};
        expect(store.value, isNotNull);
        expect(store.value, contains(body['request']));
        throw const OnlineError('connection');
      }
      if (jsonEncode(body) != jsonEncode(original)) throw const OnlineError('full');
      return _seat(2);
    });
    final first = OnlineApi(store: store, transport: network);
    await expectLater(first.join('123456'), _error('connection'));
    first.close();
    final second = OnlineApi(store: store, transport: network);
    await second.restore();
    expect(second.connected, isFalse);
    await second.join('123456');
    expect(second.seat, 2);
    expect(store.value, isNot(contains(original!['request'])));
    second.close();
    final third = OnlineApi(store: store);
    await third.restore();
    expect(third.seat, 2);
  });

  test('Protected store refusal prevents sending the admission', () async {
    final store = _Store()..fail = true;
    final network = _Transport((_, _) => fail('Admission sent without durable request'));
    final api = OnlineApi(store: store, transport: network);
    await expectLater(api.create(3, 10), _error('storage'));
    expect(api.connected, isFalse);
  });

  test('Unreadable response and failed final save keep the original attempt', () async {
    final store = _Store();
    final requests = <String>[];
    final network = _Transport((route, body) {
      expect(route, 'create');
      expect(body['bots'], [-1, 3]);
      requests.add(body['request']);
      if (requests.length == 1) return {};
      store.fail = requests.length == 2;
      return _seat(0);
    });
    for (var i = 0; i < 3; i++) {
      final api = OnlineApi(store: store, transport: network);
      await api.restore();
      final admission = api.openTable('a' * 64, 3, 10, [-1, 3]);
      if (i == 0) {
        await expectLater(admission, _error('invalid_response'));
      } else {
        await admission;
        expect(api.connected, isTrue);
        expect(api.storageWarning != null, i == 1);
      }
      api.close();
      store.fail = false;
    }
    expect(requests, hasLength(3));
    expect(requests.toSet(), hasLength(1));
  });

  test('Malformed public fields never reach typed LiveTable getters', () {
    final s = _snapshot();
    validateSeatView(s, 0, 3, 10);
    final game = s['game'] as _Data;
    for (final patch in <_Data>[
      {'bids': null},
      {'bids': [{'label': 17, 'seat': 0}]},
      {'bids': [{'label': 'Пас', 'seat': 3}]},
      {'whist': null}, {'whist': ['yes']}, {'whist': [3]},
      {'contract': 1}, {'trump': 4}, {'lead': -1},
      {'declarer': 3}, {'last_winner': '1'},
      {'actions': [{'id': 'card:9', 'label': '8♣', 'card': '9'}]},
    ]) {
      expect(() => validateSeatView({...s, 'game': {...game, ...patch}}, 0, 3, 10),
          _error('invalid_response'), reason: patch.keys.single);
    }
  });

  for (final broken in ['whist', 'players']) {
    testWidgets('Bad $broken preserves the last table until successful manual retry', (t) async {
      int reads = 0;
      final api = OnlineApi(transport: _Transport((route, body) {
        if (route == 'create') return _seat(0);
        if (route == 'lobby') {
          return {'room':'123456','seat':0,'seats':3,'target':10,'members':3,
            'names':['Лев','Анна','Игорь']};
        }
        expect(route, 'view');
        final state = _snapshot();
        reads++;
        if (reads == 2 && broken == 'whist') state['game'].remove('whist');
        return {'ok':true, 'rev':reads, 'state':state,
          if (reads == 2 && broken == 'players') ...{'players':[], 'levels':[]},
          'control':{'generation':reads == 2 ? 9 : 0,'pausedMs':0,'used':false,'vote':null}};
      }));
      await api.create(3, 10);
      await t.pumpWidget(MaterialApp(home: OnlineRoom(api: api)));
      await t.pump();
      LiveTable table() => t.widget<LiveTable>(find.byType(LiveTable));
      expect(table().state['_rev'], 1);
      await t.pump(const Duration(milliseconds: 650));
      await t.pump();
      expect(table().state['_rev'], 1);
      expect(table().paused, isTrue);
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Обновить'));
      await t.pump();
      expect(table().state['_rev'], 3);
      expect(table().paused, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      api.close();
    });
  }
}
