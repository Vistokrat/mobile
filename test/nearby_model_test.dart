import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/bridge/frb_generated.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/scores.dart' show Sheet, whists;
import 'live_table_test.dart' show state;
import 'nearby_fixture.dart';

// Model boundary: real Nearby state machine and channel codec. The command
// recorder deliberately leaves the same action legal for a second revision.
class _Recorder implements Engine {
  _Recorder(this.n, this.timed);
  final int n;
  final bool timed;
  final commits = <Data>[];
  final creates = <Data>[];
  Future<void> Function(int)? beforeView;
  Future<Data> Function(Data)? audit;
  int? emptySeat;
  @override
  final log = _Log();

  Data view(int viewer) {
    final active = n > 3 ? [1, 2, 3] : List.generate(n, (i) => (i + 1) % n);
    final zeros = List.filled(n, 0);
    final v = state(actor: 1, humans: n);
    v.addAll({
      'names': [for (var i = 0; i < n; i++) 'Seat $i'],
      'mode': 'digital', 'dealer': 0, 'active': active, 'viewer': viewer,
      'closed': false, 'history': [], 'segments': [], 'audited': true,
      'balances': zeros,
      'rules': {...nearbySochi, if (n == 2) 'no_dummy': true},
      'ledger': {'stage': 0, 'pool': zeros, 'mountain': zeros,
        'whists': List.filled(n, zeros)},
      if (timed) ...{'reserves': zeros, 'elapsed_ms': commits.isEmpty ? 20000 : 0},
    });
    final game = v['game'] as Data;
    game['tricks'] = zeros;
    game['hand'] = active.contains(viewer) && viewer != emptySeat ? [15 + viewer] : <int>[];
    if (viewer != 1) game['actions'] = <Data>[];
    return v;
  }

  List<Data> auditWith(WidgetTester t, Engine native) {
    final commands = <Data>[];
    audit = (command) async {
      commands.add(command);
      final result = await t.runAsync(() async {
        try {
          return await native.call(command);
        } on EngineFailure catch (failure) {
          return failure;
        }
      });
      if (result is EngineFailure) throw result;
      return result as Data;
    };
    return commands;
  }

  @override
  Future<Data> call(Data command) async {
    switch (command['op']) {
      case 'new':
        creates.add(command);
        expect(command['humans'], n);
        expect(command['timed'] == true, timed);
      case 'table':
        await beforeView?.call(command['seat']);
        break;
      case 'act':
      case 'timeout':
        commits.add(command);
      case 'audit_table':
        if (audit != null) return audit!(command);
        return {'audited': true};
      default:
        fail('Unexpected command ${command["op"]}');
    }
    return {'rev': 1 + commits.length, 'state': view(command['seat'] ?? 1)};
  }
}

class _Log extends ClientLog {
  _Log() : super(Directory.current);
  @override
  void write(String kind, {String? token, Object? error, StackTrace? stack, Data? meta}) {
    events.add({'kind': kind});
  }
}

class _Channel {
  _Channel(this.t, this.engine);
  final WidgetTester t;
  final _Recorder engine;
  static const channel = MethodChannel('preferans/nearby');
  final frames = <(String, Data)>[];
  final drops = <String>[];
  final connects = <String>[];
  int openings = 0;
  String get room => frames.first.$2['room'];

  Future<void> start({Data preset = nearbySochi}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(450, 1600);
    addTearDown(t.view.reset);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'host') openings++;
      if (call.method == 'connect') connects.add(call.arguments['peer']);
      if (call.method == 'send') {
        frames.add((call.arguments['peer'] as String, jsonDecode(call.arguments['data']) as Data));
      }
      if (call.method == 'drop') drops.add(call.arguments['peer']);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(MaterialApp(home: Nearby(engine: engine, variants: const {},
      presets: [preset])));
  }

  Future<void> event(String peer, String kind, [Data? packet]) async {
    await deliver(peer,kind,packet);
    await t.pump();
  }

  Future<void> deliver(String peer, String kind, [Data? packet]) async {
    final args = {'kind': kind, 'peer': peer, 'name': peer,
      if (kind == 'error') 'message': 'Bluetooth отключён',
      if (kind == 'device') ...?packet else if (packet != null) 'data': jsonEncode(packet)};
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(MethodCall('event', args)),
      (r) => channel.codec.decodeEnvelope(r!));
  }

  Future<void> hello(String peer) async {
    await event(peer, 'connected');
    await event(peer, 'data', {'type': 'hello', 'version': 1, 'club': 3, 'clock': true});
  }

  Future<Data> guest({int dealer = 0, Data? rules}) async {
    await start(preset: rules ?? nearbySochi);
    await t.tap(find.text('Присоединиться'));
    await t.pump(const Duration(milliseconds: 350));
    await event('p', 'device');
    await event('p', 'service');
    await event('p', 'scanDone');
    await t.tap(find.text('p'));
    await t.pump();
    await event('p', 'connected');
    final id = '0' * 32;
    await event('p', 'data', {'type': 'welcome', 'version': 1, 'club': 3, 'room': id});
    final offer = nearbyOffer(id, engine.n)..['dealer'] = dealer;
    if (rules != null) offer['rules'] = rules;
    await event('p', 'data', {...offer, 'accepted': false});
    await t.tap(find.text('Готов к игре'));
    await t.pump();
    await event('p', 'data', {...offer, 'accepted': true});
    expect(find.text('Вы готовы'), findsOneWidget);
    return offer;
  }

  Future<void> prepareHost({bool peek = false}) async {
    await start();
    await t.tap(find.text('Создать стол'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('people-${engine.n}')));
    await t.pumpAndSettle();
    if (engine.timed) {
      await t.tap(find.byKey(const Key('turn-clock')));
      await t.pumpAndSettle();
    }
    if (peek) {
      await t.tap(find.byKey(const Key('club-fun')));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    for (var i = 1; i < engine.n; i++) {
      await hello('p$i');
    }
    final key = frames.lastWhere((p) => p.$2['type'] == 'rules').$2['key'];
    for (var i = 1; i < engine.n; i++) {
      await event('p$i', 'data', {'type': 'consent', 'key': key, 'room': room});
    }
  }

  Future<void> host({bool peek = false}) async {
    await prepareHost(peek: peek);
    await t.tap(find.text('Раздать карты'));
    await t.pumpAndSettle();
    checkViews(1);
  }

  void checkViews(int revision) {
    for (var i = 1; i < engine.n; i++) {
      final f = frames.lastWhere((p) => p.$1 == 'p$i' && p.$2['type'] == 'state').$2;
      expect(f['rev'], revision);
      final view = f['state'] as Data;
      expect(view['viewer'], i);
      expect(view['game']['hand'], i <= 3 ? [15 + i] : isEmpty);
      expect(view['game']['actions'], i == 1 ? isNotEmpty : isEmpty);
      expect(validTable(view), isTrue);
    }
  }

  Future<void> move(int revision, {String peer = 'p1'}) =>
      event(peer, 'data', {'type': 'move', 'room': room, 'rev': revision, 'id': 'card:16'});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('club close needs a fresh affirmative vote from every distinct seat', () {
    final poll = ClubBallot()..open('a'*32, 'here', 51);
    final roster = {0,1,2,3,4,5};
    final vote = {...poll.frame('end_vote'), 'yes':true};
    for (final broken in [
      {...vote, 'seat':2}, {...vote, 'rev':50}, {...vote, 'room':'other'},
      {...vote, 'yes':'yes'}, {...vote, 'ballot':'b'*32},
    ]) {
      expect(poll.register(broken, 5, roster),isNull);
    }
    for (final seat in [0,1,1,2,3,4,6]) {
      expect(poll.register(vote,seat,roster),isNull);
    }
    expect(poll.register({...vote,'yes':false},5,roster),isFalse);
    poll.clear();
    poll.open('b'*32, 'here', 51);
    expect(poll.register(vote,5,roster),isNull);
    final valid = {...poll.frame('end_vote'), 'yes':true};
    for (final seat in [1,2,3,4]) {
      expect(poll.register(valid,seat,roster),isNull);
    }
    expect(poll.register(valid,5,roster),isTrue);
    expect(poll.register(valid,5,roster),isNull);
  });
  testWidgets('Host denies a peek after the previously visible hand becomes empty', (t) async {
    final engine = _Recorder(3, false);
    final radio = _Channel(t, engine);
    await radio.host(peek: true);
    engine.emptySeat = 2;
    await radio.move(1);
    await t.pumpAndSettle();
    final frame = radio.frames.lastWhere((f) => f.$1 == 'p2' && f.$2['type'] == 'state').$2;
    expect(frame['rev'], 2);
    expect(frame['state']['game']['hand'], isEmpty);
    final request = {'room': radio.room, 'rev': 2};
    await radio.event('p1', 'data', {...request, 'type': 'lift', 'target': 2});
    final denial = radio.frames.last;
    expect(denial.$1, 'p1');
    expect(denial.$2['type'], 'watch');
    expect(denial.$2['event'], 'denied');
    expect(denial.$2['data']['used'], isFalse);
    await radio.event('p1', 'data', {...request, 'type': 'unfold'});
    expect(radio.frames.where((f) => f.$2['type'] == 'face'), isEmpty);
    await radio.event('p1', 'data', {...request, 'type': 'lift', 'target': 0});
    await radio.event('p1', 'data', {...request, 'type': 'unfold'});
    final face = radio.frames.singleWhere((f) => f.$2['type'] == 'face');
    expect(face.$1, 'p1');
    expect(face.$2['card'], 15);
    expect(radio.drops, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a silent radio offers rejoin without replaying the guest move', (t) async {
    final engine = _Recorder(3,false);
    final radio = _Channel(t,engine);
    final room = (await radio.guest())['room'];
    await radio.event('p','data',{'type':'state','room':room,'rev':1,'state':peerView(engine.view(1),1)});
    await t.pumpAndSettle();
    t.widget<LiveTable>(find.byType(LiveTable)).send({'id':'card:16'});
    await t.pump();
    await t.pump(const Duration(seconds:16));
    expect(find.text('Подключиться снова'), findsOneWidget);
    expect(radio.drops,['p']);
    await t.tap(find.text('Подключиться снова'));
    await t.pump();
    expect(radio.connects,['p','p']);
    expect(radio.frames.where((f)=>f.$2['type']=='move'),hasLength(1));
    await t.pumpWidget(const SizedBox());
  });
  group('TLC private snapshots from actual Rust', () {
    late Directory folder;
    late Engine engine;
    setUpAll(() async {
      folder = Directory('build/test_native/${uniqueId()}')..createSync(recursive: true);
      engine = await Engine.start(testFolder: folder,
        library: File('../engine/target/debug/preferans_engine.dll').absolute.path);
    });
    tearDownAll(() async {
      await engine.log.flush();
      RustLib.dispose();
      for (final file in folder.listSync().whereType<File>()) {
        file.deleteSync();
      }
      folder.deleteSync();
    });
    test('All five native presets are valid offers at every table size', () async {
      final catalog = await engine.call({'op': 'catalog'});
      expect(catalog['profiles'], hasLength(5));
      for (final Data preset in catalog['profiles']) {
        if (preset['profile'] == 'sochi') expect(preset, nearbySochi);
        final dummy = nearbyRules(preset, catalog['variants'], 2, false);
        expect(validNearbyRules(dummy, preset, 2), isTrue);
        for (var n = 2; n <= 6; n++) {
          final rules = nearbyRules(preset, catalog['variants'], n, true);
          expect(validNearbyRules(rules, preset, n), isTrue);
          for (final bad in [
            {...rules, 'target': 0},
            {...rules, 'progress': [1.5]},
            {...rules, 'penalties': true},
            {...rules, 'book_014': false},
            {...rules, 'unknown': true},
          ]) {
            expect(validNearbyRules(bad, preset, n), isFalse);
          }
        }
      }
    });
    testWidgets('Real Rust guest starts with agreed dealer 3, follows two deals and rejects fake credit', (t) async {
      final snapshots = <Data>[];
      await t.runAsync(() async {
        final game = uniqueId();
        var reply = await engine.call({
          'op':'new','game':game,'rev':0,'humans':3,'dealer':2,
          'manual':false,'names':['One','Two','Three'],'rules':nearbySochi,
        });
        Future<void> capture() async {
          final table = await engine.call({'op':'table','game':game,'seat':1});
          snapshots.add({'type':'state','rev':table['rev'],'state':peerView(table['state'],1)});
        }
        await capture();
        for (var deal = 1; deal <= 2; deal++) {
          if (deal > 1) {
            reply = await engine.call({'op':'next','game':game,'rev':reply['rev']});
          }
          for (var step = 0; step < 48 && reply['state']['game'] != null; step++) {
            final turn = reply['state']['game'];
            final move = (turn['actions'] as List).firstWhere((a) =>
              turn['phase'] == 'bid' ? a['id'] == 'pass' : a['card'] != null);
            reply = await engine.call({'op':'act','game':game,'rev':reply['rev'],'id':move['id']});
          }
          expect(reply['state']['history'], hasLength(deal));
          await capture();
        }
        final first = snapshots.first['state'] as Data;
        await expectLater(auditTable(engine, first, approved:(dealer:0,seats:3)),
          throwsA(isA<EngineFailure>()));
        await auditTable(engine, snapshots.last['state'], approved:(dealer:2,seats:3));
      });
      expect(snapshots.map((s)=>s['state']['dealer']), [2,0,1]);
      final guest = _Recorder(3,false);
      final audits = guest.auditWith(t, engine);
      final radio = _Channel(t,guest);
      final room = (await radio.guest(dealer:2))['room'];
      for (final (i,frame) in snapshots.indexed) {
        await radio.event('p','data',{...frame,'room':room});
        expect(radio.drops,isEmpty);
        expect(find.text(i==0?'Сдача 1':'Итог сдачи $i'),findsOneWidget);
      }
      expect(audits.map((a)=>a['checkpoint']['dealer']), [2,2,0]);
      final view = snapshots.last['state'] as Data;
      final ledger = view['ledger'] as Data;
      await radio.event('p','data',{'type':'state','room':room,'rev':snapshots.last['rev']+1,
        'state':{...view,'ledger':{...ledger,'pool':[for(final x in ledger['pool'])x+1]}}});
      expect(audits, hasLength(4));
      expect(radio.drops,['p']);
      await t.pumpWidget(const SizedBox());
    });
    group('Nearby guest club closure', () {
      late Data preset, before, closed;
      late String room;
      late _Channel radio;
      late List<Data> audits;
      final first = 'a' * 32, fresh = 'b' * 32;

      setUpAll(() async {
        final catalog = await engine.call({'op': 'catalog'});
        preset = (catalog['profiles'] as List).singleWhere((p) => p['profile'] == 'nk');
        final game = uniqueId();
        var reply = await engine.call({
          'op': 'new', 'game': game, 'rev': 0, 'humans': 3, 'dealer': 2,
          'manual': false, 'names': ['One', 'Two', 'Three'], 'rules': preset,
        });
        Future<void> act(String id) async {
          reply = await engine.call({'op': 'act', 'game': game, 'rev': reply['rev'], 'id': id});
        }
        Future<Data> snapshot() async {
          final table = await engine.call({'op': 'table', 'game': game, 'seat': 1});
          return {'type': 'state', 'rev': table['rev'], 'state': nearbySnapshot(table['state'], 1)};
        }
        for (final id in ['bid:1', 'pass', 'pass', 'take']) {
          await act(id);
        }
        final hand = reply['state']['game']['hand'];
        for (final id in ['discard:${hand[0]}:${hand[1]}', 'order:1', 'pass', 'pass']) {
          await act(id);
        }
        before = await snapshot();
        expect(before['state']['closed'], isFalse);
        expect(before['state']['history'], hasLength(1));
        expect(before['state']['balances'], isNot(everyElement(0)));
        await engine.call({
          'op': 'close', 'game': game, 'rev': before['rev'],
          'close_agreement': {'deals': 1, 'seats': [0, 1, 2]},
        });
        closed = await snapshot();
        expect(closed['state']['closed'], isTrue);
        expect(closed['state']['close_agreement'], {'deals': 1, 'seats': [0, 1, 2]});
      });

      Future<void> receive(Data frame) => radio.event('p', 'data', {'room': room, ...frame});
      Data ballot(String type, String id) => {'type': type, 'rev': before['rev'], 'ballot': id};
      Iterable<Data> votes() => radio.frames.where((f) => f.$2['type'] == 'end_vote').map((f) => f.$2);

      Future<void> join(WidgetTester t) async {
        final guest = _Recorder(3, false);
        audits = guest.auditWith(t, engine);
        radio = _Channel(t, guest);
        room = (await radio.guest(dealer: 2, rules: preset))['room'];
        await receive(before);
        expect(audits.single['rounds'], hasLength(1));
        expect(radio.drops, isEmpty);
        expect(find.text('Ждём следующую сдачу'), findsOneWidget);
      }

      Future<void> vote(WidgetTester t, String id, bool yes) async {
        await receive(ballot('end_proposal', id));
        expect(find.text('Закрыть пулю с текущим счётом?'), findsOneWidget);
        await t.tap(find.text(yes ? 'Завершить' : 'Продолжить игру'));
        await t.pump();
        expect(votes().last, {...ballot('end_vote', id), 'room': room, 'yes': yes});
        expect(find.text('Ожидаем решения остальных'), findsOneWidget);
      }

      testWidgets('A decline needs a fresh vote and an audited close preserves the score', (t) async {
        await join(t);
        final proposal = ballot('end_proposal', first);
        await receive({...proposal, 'rev': before['rev'] - 1});
        await receive({...proposal, 'room': 'f' * 32});
        expect(find.text('Закрыть пулю с текущим счётом?'), findsNothing);
        expect(votes(), isEmpty);
        await vote(t, first, false);
        await receive(ballot('end_cancel', first));
        expect(find.text('Ждём следующую сдачу'), findsOneWidget);
        await vote(t, fresh, true);
        await receive(ballot('end_cancel', first));
        await receive(ballot('end_ack', fresh));
        await t.pump(const Duration(seconds: 16));
        expect(find.text('Ожидаем решения остальных'), findsOneWidget);
        expect(votes(), hasLength(2));
        await receive({...closed, 'ballot': fresh});
        expect(radio.drops, isEmpty);
        expect(audits, hasLength(2));
        expect(audits.last['close_agreement'], {'deals': 1, 'seats': [0, 1, 2]});
        expect(audits.last['checkpoint']['deals'], 1);
        expect(audits.last['rounds'], isEmpty);
        expect(find.text('Партия завершена'), findsOneWidget);
        expect(find.text('Закрыть пулю с текущим счётом?'), findsNothing);
        final sheet = t.widget<Sheet>(find.byType(Sheet)).data;
        for (final key in ['ledger', 'balances', 'history']) {
          expect(sheet[key], before['state'][key], reason: key);
        }
        for (final int value in before['state']['balances']) {
          expect(find.text('${value > 0 ? "+" : ""}${whists(value)}'), findsWidgets);
        }
        await t.pumpWidget(const SizedBox());
      });

      testWidgets('An unanswered vote times out even with a foreign acknowledgement', (t) async {
        await join(t);
        await vote(t, fresh, true);
        await receive(ballot('end_ack', first));
        await t.pump(const Duration(seconds: 14));
        expect(radio.drops, isEmpty);
        await t.pump(const Duration(seconds: 2));
        expect(radio.drops, ['p']);
        expect(find.text('Подключиться снова'), findsOneWidget);
        expect(find.text('Партия завершена'), findsNothing);
        expect(votes(), hasLength(1));
        expect(audits, hasLength(1));
        await t.pumpWidget(const SizedBox());
      });

      for (final reason in ['unsolicited', 'wrong ballot', 'tampered balances']) {
        testWidgets('Rejects an otherwise final snapshot with $reason', (t) async {
          await join(t);
          if (reason != 'unsolicited') await vote(t, fresh, true);
          final view = closed['state'] as Data;
          final totals = List<int>.from(view['balances']);
          totals[0]++;
          totals[1]--;
          await receive({
            ...closed, 'ballot': reason == 'wrong ballot' ? first : fresh,
            if (reason == 'tampered balances') 'state': {...view, 'balances': totals},
          });
          expect(audits, hasLength(reason == 'tampered balances' ? 2 : 1));
          expect(radio.drops, ['p']);
          expect(find.text('Подключиться снова'), findsOneWidget);
          expect(find.text('Партия завершена'), findsNothing);
          final sheet = t.widget<Sheet>(find.byType(Sheet)).data;
          expect(sheet['closed'], isFalse);
          expect(sheet['balances'], before['state']['balances']);
          await t.pumpWidget(const SizedBox());
        });
      }
    });
    for (var n = 2; n <= 6; n++) {
      test('$n seats and ten tricks', () async {
        final catalog = await engine.call({'op': 'catalog'});
        final sochi = (catalog['profiles'] as List).singleWhere((p) => p['profile'] == 'sochi');
        final game = uniqueId();
        var reply = await engine.call({
          'op': 'new', 'game': game, 'rev': 0, 'humans': n, 'dealer': 0,
          'manual': false, 'names': [for (var i = 0; i < n; i++) 'Seat $i'],
          'rules': nearbyRules(sochi, catalog['variants'], n, true),
        });
        final original = <int, Set<int>>{};
        for (var step = 0; step < 48; step++) {
          final authority = reply['state'] as Data;
          final turn = authority['game'] as Data?;
          final cards = <int>{};
          for (var seat = 0; seat < n; seat++) {
            final table = await engine.call({'op': 'table', 'game': game, 'seat': seat});
            expect(table['rev'], reply['rev']);
            final local = table['state'] as Data;
            final v = seat == 0 ? local : jsonDecode(jsonEncode(peerView(local, seat))) as Data;
            expect(v['viewer'], seat);
            expect(validTable(v), isTrue, reason: 'n=$n step=$step seat=$seat');
            expect(v['ledger'], authority['ledger']);
            expect(v['balances'], authority['balances']);
            expect(v.containsKey('solo_hand'), isFalse);
            if (turn == null) {
              expect(v['game'], isNull);
              await auditTable(engine, v);
              continue;
            }
            final body = v['game'] as Data;
            expect(body.containsKey('all_hands'), isFalse);
            expect(body['open'], isEmpty);
            final hand = (body['hand'] as List).cast<int>().toSet();
            if (step == 0) {
              expect(hand.length, v['active'].contains(seat) ? 10 : 0);
              original[seat] = hand;
            }
            expect(original[seat]!.containsAll(hand), isTrue);
            expect(cards.intersection(hand), isEmpty);
            cards.addAll(hand);
            if (seat == turn['actor']) {
              expect(body['actions'], turn['actions']);
              expect(body['hand'], turn['hand']);
            } else {
              expect(body['actions'], isEmpty);
            }
          }
          if (turn == null) break;
          final move = (turn['actions'] as List).firstWhere((a) =>
              turn['phase'] == 'bid' ? a['id'] == 'pass' : a['card'] != null);
          reply = await engine.call({'op': 'act', 'game': game, 'rev': reply['rev'], 'id': move['id']});
        }
        expect(reply['state']['game'], isNull);
        final row = reply['state']['history'].single['result'];
        expect(row['kind'], 'pass');
        expect((row['tricks'] as List).cast<int>().reduce((a, b) => a + b), 10);
        expect((await engine.call({'op': 'replay', 'game': game}))['verified'], reply['rev']);
      });
    }
  }, skip: !Platform.isWindows ? 'Requires the Windows Rust library' : false);

  for (int n = 2; n <= 6; n++) {
    testWidgets('TLC host $n seats refuses outsider, paused and replayed actions', (t) async {
      final host = _Recorder(n, false);
      final radio = _Channel(t, host);
      await radio.host();
      await radio.event('outsider', 'connected');
      expect(radio.drops, contains('outsider'));
      await radio.move(1, peer: 'outsider');
      if (n > 2) await radio.move(1, peer: 'p2');
      expect(host.commits, isEmpty);
      await radio.move(1);
      expect(host.commits, hasLength(1));
      radio.checkViews(2);
      final gone = 'p${n - 1}';
      await radio.event(gone, 'lost');
      await radio.move(2);
      expect(host.commits, hasLength(1));
      radio.frames.removeWhere((f) => f.$2['type'] == 'state');
      await radio.hello(gone);
      radio.checkViews(2);
      await radio.move(1);
      expect(host.commits, hasLength(1));
      await radio.move(2);
      expect(host.commits.map((c) => c['rev']), [1, 2]);
      radio.checkViews(3);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Nearby phones need a tap to pair and never impersonate a verified service', (t) async {
    final radio = _Channel(t,_Recorder(3,false));
    await radio.start();
    await t.tap(find.text('Присоединиться'));
    await t.pump(const Duration(milliseconds:350));
    final prompt = find.text('Телефон рядом · нажмите для сопряжения');
    final verified = find.text('Обнаружена служба игры');
    await radio.event('headset','device',{'fresh':'other'});
    await radio.event('phone','device',{'fresh':'phone'});
    await radio.event('phone','device',{'fresh':'phone'});
    expect(find.text('phone'),findsOneWidget);
    expect(find.text('headset'),findsNothing);
    expect(prompt,findsOneWidget);
    expect(verified,findsNothing);
    expect(find.textContaining('Выберите телефон ведущего'),findsOneWidget);
    await radio.event('table','device');
    await radio.event('table','service');
    expect(t.getTopLeft(find.text('table')).dy,lessThan(t.getTopLeft(find.text('phone')).dy));
    expect(t.getTopLeft(find.text('phone')).dy,lessThan(t.getTopLeft(find.text('Другие устройства')).dy));
    await radio.event('phone','service');
    expect(find.text('phone'),findsOneWidget);
    expect(verified,findsNWidgets(2));
    expect(prompt,findsNothing);
    await radio.event('phone','noService');
    await radio.event('table','noService');
    await radio.event('phone','scanDone');
    expect(find.text('phone'),findsOneWidget);
    expect(prompt,findsOneWidget);
    expect(verified,findsNothing);
    expect(find.text('table'),findsNothing);
    expect(find.textContaining('Выберите телефон ведущего'),findsOneWidget);
    await t.tap(find.text('Другие устройства'));
    await t.pumpAndSettle();
    expect(find.text('phone'),findsOneWidget);
    expect(find.text('headset'),findsOneWidget);
    expect(find.text('table'),findsOneWidget);
    expect(radio.connects,isEmpty);
    expect(radio.frames,isEmpty);
    await t.tap(find.text('phone'));
    await t.pump();
    expect(radio.connects,['phone']);
    expect(radio.frames,isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Rescan clears phone and service classifications before a repeated address', (t) async {
    final radio = _Channel(t,_Recorder(3,false));
    await radio.start();
    await t.tap(find.text('Присоединиться'));
    await t.pump(const Duration(milliseconds:350));
    await radio.event('phone','device',{'fresh':'phone'});
    await radio.event('table','device');
    await radio.event('table','service');
    await radio.event('table','scanDone');
    await t.tap(find.text('Искать снова'));
    await t.pump();
    expect(find.text('phone'),findsNothing);
    expect(find.text('table'),findsNothing);
    await radio.event('table','service');
    await radio.event('table','device');
    await radio.event('phone','device');
    await radio.event('phone','scanDone');
    expect(find.text('phone'),findsNothing);
    expect(find.text('table'),findsNothing);
    expect(find.text('Другие устройства'),findsOneWidget);
    expect(find.text('Обнаружена служба игры'),findsNothing);
    expect(find.textContaining('нажмите для сопряжения'),findsNothing);
    expect(radio.connects,isEmpty);
    expect(radio.frames,isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('A replacement guest cannot reuse a departed player’s offer key', (t) async {
    final host = _Recorder(3,false);
    final radio = _Channel(t,host);
    await radio.prepareHost();
    final oldKey = radio.frames.last.$2['key'];
    await radio.event('p2','lost');
    await radio.hello('replacement');
    final current = radio.frames.last.$2;
    expect(current['key'], isNot(oldKey));
    expect(current['seat'], 2);
    expect(current['accepted'], isFalse);
    Future<void> approve(String peer, String key) => radio.event(peer,'data',
      {'type':'consent','key':key,'room':radio.room});
    await approve('p1',current['key']);
    await approve('replacement',oldKey);
    await t.tap(find.text('Раздать карты'));
    await t.pump();
    expect(host.creates,isEmpty);
    await approve('replacement',current['key']);
    await t.tap(find.text('Раздать карты'));
    await t.pumpAndSettle();
    expect(host.creates,hasLength(1));
    expect(radio.frames.where((item)=>item.$1=='replacement' && item.$2['type']=='state'),hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Concurrent copies of one state run a single guest audit', (t) async {
    final guest = _Recorder(3,false);
    final radio = _Channel(t,guest);
    final offer = await radio.guest();
    final pending = Completer<Data>();
    var audits = 0;
    guest.audit = (command) {
      audits++;
      return pending.future;
    };
    final first = {'type':'state','room':offer['room'],'rev':1,'state':peerView(guest.view(1),1)};
    final a = radio.deliver('p','data',first);
    await t.pump();
    expect(audits,1);
    final b = radio.deliver('p','data',first);
    await t.pump();
    expect(audits,1);
    expect(find.text('Сдача 1'),findsNothing);
    pending.complete({'audited':true});
    await Future.wait([a,b]);
    await t.pump();
    expect(find.text('Сдача 1'),findsOneWidget);
    await radio.event('p','data',first);
    expect(audits,1);
    expect(radio.drops,isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  for (final terminal in ['error','lost']) {
    for (final failure in [false,true]) {
      testWidgets('Guest keeps reconnect after $terminal during audit, late failure $failure', (t) async {
        final guest = _Recorder(3,false);
        final radio = _Channel(t,guest);
        final offer = await radio.guest();
        final frame = {'type':'state','room':offer['room'],'rev':1,'state':peerView(guest.view(1),1)};
        await radio.event('p','data',frame);
        final pending = Completer<Data>();
        var started = false;
        guest.audit = (command) {
          started = true;
          return pending.future;
        };
        final inFlight = radio.deliver('p','data',{...frame,'rev':2});
        await t.pump();
        expect(started,isTrue);
        await radio.event('p',terminal);
        final message = terminal=='error'?'Bluetooth отключён':'Связь прервалась. Подключитесь снова.';
        expect(find.text(message),findsOneWidget);
        expect(find.text('Подключиться снова'),findsOneWidget);
        if(failure){
          pending.completeError(const FormatException());
        }else{
          pending.complete({'audited':true});
        }
        await inFlight;
        await t.pump();
        expect(find.text(message),findsOneWidget);
        expect(find.text('Подключиться снова'),findsOneWidget);
        expect(radio.drops,isEmpty);
        await t.tap(find.text('Подключиться снова'));
        await t.pump();
        await radio.event('p','connected');
        expect(radio.frames.last.$2['room'],offer['room']);
        await radio.event('p','data',{'type':'welcome','version':1,'club':3,'room':'1'*32});
        expect(radio.drops,['p']);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('Same phone can reopen a different lobby and must get fresh consent', (t) async {
    final guest = _Recorder(3,false);
    final radio = _Channel(t,guest);
    final offer = await radio.guest();
    await radio.event('p','lost');
    await t.tap(find.text('Другие устройства'));
    await t.pumpAndSettle();
    await t.tap(find.text('p'));
    await t.pump();
    await radio.event('p','connected');
    expect(radio.frames.last.$2['room'],isNull);
    final room = '1'*32;
    await radio.event('p','data',{'type':'welcome','version':1,'club':3,'room':room});
    final reopened = {...offer,'room':room,'accepted':true};
    await radio.event('p','data',reopened);
    expect(find.text('Вы готовы'),findsNothing);
    await t.tap(find.text('Готов к игре'));
    await t.pump();
    expect(radio.frames.last.$2['room'],room);
    await radio.event('p','data',reopened);
    expect(find.text('Вы готовы'),findsOneWidget);
    expect(radio.drops,isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('First host projection failure retries the committed game without a second new', (t) async {
    final host = _Recorder(3,false);
    final radio = _Channel(t,host);
    await radio.prepareHost();
    var failed = false;
    host.beforeView = (seat) async {
      if (seat == 0 && !failed) {
        failed = true;
        throw const FormatException();
      }
    };
    final deal = find.ancestor(of:find.text('Раздать карты'),matching:find.byWidgetPredicate((w)=>w is FilledButton));
    final stale = t.widget<FilledButton>(deal).onPressed!;
    await t.tap(deal);
    await t.pumpAndSettle();
    expect(failed,isTrue);
    expect(host.creates,hasLength(1));
    expect(find.text('Обновить стол'),findsOneWidget);
    expect(find.text('Раздать карты'),findsNothing);
    expect(find.text('Изменить условия'),findsNothing);
    stale();
    await t.pumpAndSettle();
    expect(host.creates,hasLength(1));
    await t.tap(find.text('Обновить стол'));
    await t.pumpAndSettle();
    expect(host.creates,hasLength(1));
    expect(find.text('Сдача 1'),findsOneWidget);
    radio.checkViews(1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('A guest rejoining during retry gets the saved move and releases the hold', (t) async {
    final host = _Recorder(3, false);
    final radio = _Channel(t, host);
    await radio.host();
    host.beforeView = (seat) async {
      if (seat == 2) throw const FormatException();
    };
    await radio.move(1);
    expect(find.text('Обновить стол'), findsOneWidget);
    await radio.event('p1', 'lost');
    radio.frames.removeWhere((f) => f.$2['type'] == 'state');
    final pending = Completer<void>();
    var pendingSeat = -1;
    host.beforeView = (seat) async {
      pendingSeat = seat;
      if (seat == 2) await pending.future;
    };
    await t.tap(find.text('Обновить стол'));
    await t.pump();
    expect(pendingSeat, 2);
    await radio.hello('p1');
    pending.complete();
    await t.pumpAndSettle();
    expect(host.commits, hasLength(1));
    expect(find.text('Обновить стол'), findsNothing);
    expect(radio.frames.any((f) => f.$1 == 'p1' && f.$2['type'] == 'state'), isTrue);
    radio.checkViews(2);
    expect(radio.frames.lastWhere((f) =>
        f.$1 == 'p2' && f.$2['type'] == 'presence').$2['hold'], isFalse);
    await t.pumpWidget(const SizedBox());
  });

  for (final timeoutFirst in [false, true]) {
    testWidgets('TLC deadline resolves once, timeout first $timeoutFirst', (t) async {
      final host = _Recorder(6, true);
      final radio = _Channel(t, host);
      await radio.host();
      await radio.event('p1', 'data', {'type': 'ready', 'rev': 1, 'room': radio.room});
      if (timeoutFirst) await t.pump(const Duration(milliseconds: 101));
      expect(host.commits.length, timeoutFirst ? 1 : 0);
      await radio.move(1);
      await t.pump(const Duration(milliseconds: 150));
      expect(host.commits.single['op'], 'timeout');
      expect(host.commits.single['rev'], 1);
      radio.checkViews(2);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Host opens Bluetooth after setup, waits for all six seats and applies one-point Sochi', (t) async {
    final engine = _Recorder(6, false);
    final r = _Channel(t, engine);
    await r.start();
    await t.tap(find.text('Создать стол'));
    await t.pumpAndSettle();
    expect(r.openings, 0);
    await t.tap(find.byKey(const Key('people-6')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '0');
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    expect(r.openings, 0);
    expect(find.textContaining('Цель и цены'), findsOneWidget);
    await t.tap(find.text('1 очко'));
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    expect(r.openings, 1);
    await r.event('old', 'connected');
    await r.event('old', 'data', {'type':'hello', 'version':1, 'club':2});
    expect(r.drops, contains('old'));
    for (var i = 1; i < 6; i++) {
      await r.hello('p$i');
      final offer = r.frames.last.$2;
      expect(offer['count'], 6);
      expect(offer['rules']['target'], 1);
      expect(offer['dealer'], 0);
      expect(offer['peek'], false);
      await r.event('p$i', 'data', {'type':'consent', 'key':offer['key'], 'room':r.room});
      if (i == 4) {
        await t.tap(find.text('Раздать карты'));
        await t.pump();
        expect(engine.creates, isEmpty);
      }
    }
    await r.hello('extra');
    expect(r.drops, contains('extra'));
    await t.tap(find.text('Раздать карты'));
    await t.pumpAndSettle();
    final command = engine.creates.single;
    expect(command['dealer'], 0);
    expect(command['rules'], {...nearbySochi, 'target': 1});
    expect(command['humans'], 6);
    expect(command['timed'], isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Two-seat setup preserves dealer, dummy and custom rules on reopen', (t) async {
    final engine = _Recorder(2, false);
    final r = _Channel(t, engine);
    await r.start();
    Future<void> tap(Finder finder) async {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
      await t.tap(finder);
      await t.pumpAndSettle();
    }
    await tap(find.text('Создать стол'));
    await tap(find.byKey(const Key('people-2')));
    await tap(find.text('Игрок 1 · вы'));
    await tap(find.text('Игрок 2').last);
    await tap(find.text('Без болвана'));
    await tap(find.text('Особые правила'));
    await tap(find.text('Обязательный вист на 6 пик'));
    await tap(find.text('Открыть стол'));
    await r.hello('p1');
    final offer = r.frames.last.$2;
    expect(offer['dealer'], 1);
    expect(offer['rules'], {...nearbySochi, 'stalingrad': true});
    await r.event('p1', 'data', {'type':'consent', 'key':offer['key'], 'room':r.room});
    await tap(find.text('Изменить условия'));
    await tap(find.text('Применить условия'));
    await tap(find.text('Раздать карты'));
    expect(engine.creates.single['dealer'], 1);
    expect(engine.creates.single['rules'], offer['rules']);
    await t.pumpWidget(const SizedBox());
  });

  for (final change in ['none','peer','room','key','seat','rules','accepted','back']) {
    testWidgets('Rescan after consent before first deal, changed $change', (t) async {
      final engine = _Recorder(3, false);
      final r = _Channel(t, engine);
      final offer = await r.guest();
      await r.event('p', 'lost');
      if (change == 'back') {
        await t.tap(find.text('Назад'));
        await t.pumpAndSettle();
        await t.tap(find.text('Присоединиться'));
      } else {
        await t.tap(find.text('Искать снова'));
      }
      await t.pump(const Duration(milliseconds: 350));
      final peer = change == 'peer' ? 'other' : 'p';
      final room = change == 'room' ? '1' * 32 : offer['room'];
      await r.event(peer, 'device');
      await r.event(peer, 'service');
      await r.event(peer, 'scanDone');
      await t.tap(find.text(peer));
      await t.pump();
      await r.event(peer, 'connected');
      await r.event(peer, 'data', {'type':'welcome', 'version':1, 'club':3, 'room':room});
      await r.event(peer, 'data', {
        ...offer, 'room':room, 'accepted':change != 'accepted',
        if (change == 'key') 'key':'new',
        if (change == 'seat') 'seat':2,
        if (change == 'rules') 'rules':{...nearbySochi, 'target':1},
      });
      expect(find.text('Вы готовы'), change == 'none' ? findsOneWidget : findsNothing);
      expect(r.frames.where((frame)=>frame.$2['type']=='consent'), hasLength(1));
      await r.event(peer, 'data', {'type':'state','room':room,'rev':1,
        'state':peerView(engine.view(1),1)});
      if (change == 'none') {
        expect(r.drops, isEmpty);
        expect(find.text('Сдача 1'), findsOneWidget);
      } else {
        expect(r.drops, [peer]);
        expect(find.text('Сдача 1'), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('A changed offer cannot reuse consent even with the same key', (t) async {
    final r = _Channel(t, _Recorder(2, false));
    final initial = await r.guest();
    final changed = {...initial, 'accepted':true, 'dealer':1,
      'rules':{...nearbySochi, 'target':1, 'no_dummy':true, 'blind':true}};
    await r.event('p', 'data', changed);
    expect(find.text('Вы готовы'), findsNothing);
    expect(find.text('Размер пули · 1'), findsOneWidget);
    expect(find.textContaining('Сдаёт игрок 2'), findsOneWidget);
    expect(find.textContaining('Условия изменились'), findsOneWidget);
    await t.tap(find.text('Особые правила'));
    await t.pumpAndSettle();
    expect(find.text('Торговля втёмную · да'), findsOneWidget);
    await t.tap(find.text('Особые правила'));
    await t.pumpAndSettle();
    await t.tap(find.text('Готов к игре'));
    await t.pump();
    await r.event('p', 'data', changed);
    expect(find.text('Вы готовы'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  for (final key in ['target', 'dealer', 'blind']) {
    testWidgets('Guest refuses a changed $key before the first deal', (t) async {
      final engine = _Recorder(3, false);
      final r = _Channel(t, engine);
      final offer = await r.guest();
      final changed = peerView(engine.view(1), 1);
      if (key == 'dealer') {
        changed['dealer'] = 1;
        changed['active'] = [2, 0, 1];
      } else {
        changed['rules'][key] = key == 'target' ? 1 : true;
      }
      expect(validTable(changed), isTrue);
      await r.event('p', 'data', {'type':'state','room':offer['room'],'rev':1,'state':changed});
      expect(r.drops, ['p']);
      expect(find.text('Сдача 1'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('After consent the host cannot silently replace the profile', (t) async {
    final engine = _Recorder(3, false);
    final r = _Channel(t, engine);
    final room = (await r.guest())['room'];
    final first = {'type': 'state', 'room': room, 'rev': 1, 'state': peerView(engine.view(1), 1)};
    await r.event('p', 'data', first);
    expect(r.drops, isEmpty);
    expect(find.text('Сдача 1'), findsOneWidget);
    final changed = peerView(engine.view(1), 1);
    changed['rules']['profile'] = 'peter';
    await r.event('p', 'data', {...first, 'rev': 2, 'state': changed});
    expect(r.drops, ['p']);
    await t.pumpWidget(const SizedBox());
  });
}
