import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online.dart';
import 'package:preferans/online_api.dart';
import 'package:preferans/online_player.dart';
import 'package:flutter/services.dart';
import 'package:preferans/platform/android/android_room_invites.dart';

typedef _Json = Map<String, dynamic>;

class _Memory implements OnlineStore {
  String? text;
  bool reject = false;
  int writes = 0;

  _Json get data => jsonDecode(text!) as _Json;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> save(String? value) async {
    if (reject) throw const OnlineError('storage');
    text = value;
    writes++;
  }
}

_Json _summary(String nick) => {
  'id': 'Player_1', 'nick': nick,
  'rating': 1100, 'played': 4, 'wins': 2,
  'practice': 1150, 'botPlayed': 9, 'botWins': 6,
  'friendly': 1200, 'friendPlayed': 3, 'friendWins': 1,
};

_Json _reserved() => {'room': '012345', 'seat': 1, 'token': 's' * 26};

Matcher _error(String code) =>
    throwsA(isA<OnlineError>().having((e) => e.code, 'code', code));

/// Script only the server responses. Client state transitions, request
/// identifiers and durable admission all use the real OnlineApi.
class _Server implements OnlineTransport {
  final calls = <String>[];
  String? profileKey;
  String? nick;
  _Json Function(String route, _Json body)? onRequest;
  Completer<_Json>? pendingMatch;

  @override
  Future<_Json> post(String route, _Json body, {
    required String? session,
    required bool Function() current,
  }) async {
    if (route == 'lobby' && session != null) {
      throw const OnlineError('invalid_session');
    }
    expect(session, isNull);
    expect(current(), isTrue);
    calls.add(route);
    final key = body['profileKey'];
    expect(key is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(key), isTrue);
    profileKey ??= key as String;
    expect(key == profileKey, isTrue);
    if (route == 'profile') {
      nick = body['nick'] as String? ?? nick;
      if (nick == null) throw const OnlineError('profile_missing');
      return _summary(nick!);
    }
    if (route == 'match' && pendingMatch != null) return pendingMatch!.future;
    if (onRequest == null) fail('Unexpected endpoint $route');
    return onRequest!(route, body);
  }

  @override
  void disconnect() {}
}

class _Device {
  final profile = _Memory();
  final seat = _Memory();
  final server = _Server();

  OnlinePlayer boot() {
    final api = OnlineApi(store: seat, transport: server);
    addTearDown(api.close);
    return OnlinePlayer(api, profile);
  }
}

void main() {
  testWidgets('changing player discards queued and in-flight invitations', (t) async {
    final inbox=RoomInvites()..bindOwner('one');
    final pending=Completer<String>();
    const channel=MethodChannel('preferans/room-invites');
    final messenger=t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => pending.future);
    addTearDown(() {
      inbox.dispose();
      messenger.setMockMethodCallHandler(channel,null);
    });
    inbox.listen();
    inbox.value='a'*32;
    inbox.bindOwner('two');
    expect(inbox.value,isNull);
    inbox.bindOwner('one');
    pending.complete('b'*32);
    await t.pumpAndSettle();
    expect(inbox.value,isNull);
  });

  testWidgets('cancelling a restored search refreshes the existing profile', (t) async {
    final device=_Device();
    final player=device.boot();
    await player.refresh(nick:'Atlas');
    await player.start(3,false);
    await player.requestCancellation();
    device.server.onRequest=(route,body){
      expect(route,'cancel');
      return {'ok':true};
    };
    final next=device.boot();
    await t.pumpWidget(MaterialApp(home:OnlineRoom(api:next.api,player:next)));
    await t.pumpAndSettle();
    expect(next.searching,isFalse);
    expect(find.text('ID · Player_1'), findsOneWidget);
    expect(device.server.calls,['profile','cancel','profile']);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a stale saved seat does not hide the existing profile', (t) async {
    final device = _Device();
    final first = device.boot();
    await first.refresh(nick:'Atlas');
    device.server.onRequest = (route, body) {
      if (route == 'resume') return {'active':false};
      expect(route,'join');
      return _reserved();
    };
    await first.join(room:'012345');
    final next = device.boot();
    await next.api.restore();
    expect(next.api.connected,isTrue);
    await t.pumpWidget(MaterialApp(home:OnlineRoom(api:next.api,player:next)));
    await t.pumpAndSettle();
    expect(next.api.connected,isFalse);
    expect(find.text('Создать профиль'),findsNothing);
    expect(find.text('ID · Player_1'),findsOneWidget);
    expect(next.summary!.nick,'Atlas');
    expect(device.seat.text,isNull);
  });

  test('profile creation and rename preserve the device identity after restart', () async {
    final device = _Device();
    final player = device.boot();
    expect(await player.refresh(), isNull);
    await player.recover();
    expect(device.server.calls, isEmpty);
    expect(device.profile.text, isNull);

    final first = (await player.refresh(nick: 'Ёжик 7'))!;
    expect(first.nick, 'Ёжик 7');
    expect(first.ranked.points, 1100);
    expect(first.practice.played, 9);
    expect(first.friendly.wins, 1);
    expect(device.profile.data['key'] == device.server.profileKey, isTrue);
    final next = (await player.refresh(nick: 'Мира_2'))!;
    expect(next.id, first.id);
    expect(next.nick, 'Мира_2');

    final restored = (await device.boot().refresh())!;
    expect(restored.id, first.id);
    expect(restored.nick, next.nick);
    expect(device.server.calls, ['profile', 'profile', 'profile']);
    expect(device.seat.text, isNull);
  });

  test('invalid nicknames and unavailable storage fail before contacting the server', () async {
    final device = _Device();
    final player = device.boot();
    for (final nick in ['', ' ', '...', 'A' * 17, ' Alice', 'А\nБ', '<tag>', 'X\u202eY']) {
      await expectLater(player.refresh(nick: nick), _error('invalid_nick'));
    }
    expect(device.profile.writes, 0);
    device.profile.reject = true;
    await expectLater(player.refresh(nick: 'Мира'), _error('storage'));
    expect(device.server.calls, isEmpty);
    device.profile.reject = false;
    expect((await player.refresh(nick: 'A' * 16))!.nick, 'A' * 16);
  });

  test('a malformed public summary cannot supply a nickname, score or outcome', () {
    final valid = _summary('Мира');
    for (final patch in <_Json>[
      {'id': 'abc'}, {'id': '123/456'}, {'nick': ' '}, {'nick': 'A\nB'},
      {'rating': 99}, {'practice': 3001}, {'friendly': 1000.0},
      {'played': -1}, {'wins': 5}, {'botWins': 10}, {'friendWins': -1},
      {'botPlayed': false}, {'friendPlayed': null},
    ]) {
      expect(() => PlayerSummary.parse({...valid, ...patch}), _error('invalid_response'));
    }
  });

  test('opening a first invitation creates a guest, never a second active seat', () async {
    final device = _Device();
    final player = device.boot();
    final invite = 'i' * 26;
    device.server.onRequest = (route, body) {
      expect(route, 'join');
      expect(body['invite'], invite);
      expect(body.containsKey('room'), isFalse);
      expect(body['request'], matches(RegExp(r'^[0-9a-f]{32}$')));
      return _reserved();
    };
    await player.join(invite: invite);
    expect(device.server.calls, ['profile', 'profile', 'join']);
    expect(player.summary!.nick, matches(RegExp(r'^Гость [1-9][0-9]{3}$')));
    expect(player.api.code, '012345');
    expect(player.api.seat, 1);
    await expectLater(player.join(room: '543210'), _error('active_room'));
    await expectLater(player.start(3, false), _error('active_room'));
    await player.recover();
    expect(device.server.calls, hasLength(3));
    final next = device.boot();
    await next.api.restore();
    await next.recover();
    expect(next.api.seat, 1);
    expect(device.server.calls, hasLength(3));
  });

  test('ambiguous invitations and invalid bot settings do not reserve seats', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Тест');
    await expectLater(player.join(room: '012345', invite: 'i' * 26), _error('expired_invite'));
    await expectLater(player.join(invite: 'bad/path'), _error('expired_invite'));
    await expectLater(player.create(3, 10, [4]), _error('bad_bots'));
    await expectLater(player.create(2, 10, [0, 3]), _error('bad_bots'));
    expect(device.server.calls, ['profile']);
    expect(device.seat.text, isNull);
  });

  test('cancellation survives process death while the match response is pending', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick:'Вист');
    await player.start(3,false);
    final held = device.server.pendingMatch = Completer<_Json>();
    final original = player.poll();
    await Future<void>.delayed(Duration.zero);
    expect(device.server.calls.last,'match');
    await player.requestCancellation();
    final restarted = device.boot();
    await restarted.restore();
    expect(restarted.cancelPending,isTrue);
    device.server.onRequest = (route,body) {
      expect(route,'cancel');
      return {'ok':true};
    };
    await restarted.poll();
    expect(restarted.searching,isFalse);
    held.complete({'waiting':true});
    await original;
    expect(device.server.calls,['profile','match','cancel']);
    expect(device.profile.data.containsKey('search'),isFalse);
  });

  test('offline cancellation is durable before dispatch and only retries cancel', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Тест');
    await player.start(5, true);
    final request = device.profile.data['search']['request'];
    var offline = true;
    device.server.onRequest = (route, body) {
      expect(body['request'] == request, isTrue);
      if (route == 'match') {
        expect(body['seats'], 5);
        expect(body['bots'], true);
        return {'waiting': true};
      }
      expect(route, 'cancel');
      expect(body.keys, unorderedEquals(['profileKey', 'request']));
      expect(device.profile.data['search']['cancelling'], true);
      if (offline) throw const OnlineError('connection');
      return {'ok': true};
    };
    await player.poll();
    await expectLater(player.start(2, false), _error('queued'));
    await expectLater(player.poll(cancel: true), _error('connection'));
    expect(player.cancelPending, isTrue);
    final next = device.boot();
    await next.restore();
    expect(next.capacity, 5);
    expect(next.allowBots, isTrue);
    expect(next.cancelPending, isTrue);
    await next.recover();
    await expectLater(next.poll(), _error('connection'));
    offline = false;
    await next.poll();
    await next.poll();
    expect(next.searching, isFalse);
    expect(next.cancelPending, isFalse);
    expect(device.profile.data.containsKey('search'), isFalse);
    expect(device.server.calls, ['profile', 'match', 'cancel', 'cancel', 'cancel']);
    expect(device.seat.writes, 0);
  });

  test('failure to persist a cancel leaves the prior request intact without sending', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Тест');
    await player.start(3, false);
    final before = device.profile.text;
    device.profile.reject = true;
    await expectLater(player.poll(cancel: true), _error('storage'));
    expect(device.profile.text == before, isTrue);
    expect(player.searching, isTrue);
    expect(player.cancelPending, isFalse);
    expect(device.server.calls, ['profile']);
  });

  test('two failed stores after admission recover only the original request', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick:'Atlas');
    await player.start(3,false);
    final request = device.profile.data['search']['request'];
    device.server.onRequest = (route,body) {
      expect(body['request'],request);
      if (route == 'match') {
        device.seat.reject = device.profile.reject = true;
        return _reserved();
      }
      expect(route,'cancel');
      return {'ok':true};
    };
    await expectLater(player.poll(),_error('storage'));
    expect(player.api.connected,isTrue);
    device.seat.reject = device.profile.reject = false;
    final restarted = device.boot();
    await restarted.restore();
    expect(restarted.cancelPending,isTrue);
    await restarted.poll();
    expect(restarted.searching,isFalse);
    expect(device.server.calls,['profile','match','cancel']);
  });

  test('a failed match seat write cannot enqueue another game after expiry', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Мира');
    await player.start(3, false);
    final request = device.profile.data['search']['request'];
    device.server.onRequest = (route, body) {
      expect(body['request'], request);
      if (route == 'match') return _reserved();
      expect(route, 'cancel');
      return {'ok':true};
    };
    device.seat.reject = true;
    await player.poll();
    expect(player.api.connected, isTrue);
    expect(player.api.storageWarning, isNotNull);
    final restarted = device.boot();
    await restarted.restore();
    expect(restarted.cancelPending, isTrue);
    await restarted.poll();
    expect(restarted.searching, isFalse);
    expect(restarted.api.connected, isFalse);
    expect(device.server.calls, ['profile', 'match', 'cancel']);
  });

  test('a seat returned by cancel is recovered after a failed seat write', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Мира');
    await player.start(3, false);
    final request = device.profile.data['search']['request'];
    device.server.onRequest = (route, body) {
      expect(route, 'cancel');
      expect(body['request'] == request, isTrue);
      return _reserved();
    };
    device.seat.reject = true;
    await player.poll(cancel: true);
    expect(player.api.connected, isTrue);
    expect(player.api.storageWarning, isNotNull);
    expect(device.seat.text, isNull);
    expect(player.cancelPending, isTrue);
    expect(device.profile.data['search']['request'] == request, isTrue);

    device.seat.reject = false;
    final next = device.boot();
    await next.api.restore();
    await next.recover();
    expect(next.cancelPending, isTrue);
    await next.poll();
    expect(next.api.storageWarning, isNull);
    expect(next.api.connected, isTrue);
    expect(next.api.code, '012345');
    expect(next.api.seat, 1);
    expect(device.seat.writes, 1);
    expect(next.searching, isFalse);
    expect(device.profile.data.containsKey('search'), isFalse);
    expect(device.server.calls, ['profile', 'cancel', 'cancel']);
    final restored = device.boot();
    await restored.api.restore();
    await restored.recover();
    expect(restored.api.seat, 1);
    expect(device.server.calls, hasLength(3));
  });

  test('resume uses only a saved profile, preserves the seat and tolerates no room', () async {
    final device = _Device();
    await device.boot().refresh(nick: 'Мира');
    var active = false;
    device.server.onRequest = (route, body) {
      expect(route, 'resume');
      expect(body.keys, ['profileKey']);
      return active ? _reserved() : {'active': false};
    };
    final next = device.boot();
    await next.recover();
    expect(next.api.connected, isFalse);
    expect(device.seat.writes, 0);
    active = true;
    await next.recover();
    expect(next.api.connected, isTrue);
    expect(device.seat.data['seat'], 1);
    await next.recover();
    expect(device.server.calls, ['profile', 'resume', 'resume']);
  });

  test('invalid queued state is never sent or replaced during recovery', () async {
    final device = _Device();
    final player = device.boot();
    await player.refresh(nick: 'Тест');
    await player.start(3, false);
    final data = device.profile.data;
    final before = device.profile.text;
    final next = device.boot();
    for (final change in <_Json>[
      {'request': ''}, {'bots': 1}, {'seats': 7}, {'seats': 1},
      {'cancelling': 'true'},
    ]) {
      device.profile.text = jsonEncode({
        ...data, 'search': {...(data['search'] as _Json), ...change},
      });
      await expectLater(next.recover(), _error('storage'));
    }
    expect(device.server.calls, ['profile']);
    device.profile.text = before;
    await next.restore();
    expect(next.searching, isTrue);
    expect(next.allowBots, isFalse);
  });
}
