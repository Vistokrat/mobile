import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart' show ClientLog, Data, Engine;
import 'package:preferans/live_table.dart';
import 'package:preferans/main.dart' show PreferansApp;
import 'package:preferans/menu.dart';
import 'package:preferans/online.dart';
import 'package:preferans/online_api.dart';

import 'live_table_test.dart' as fixture;

class _Probe implements OnlineTransport {
  bool available = true;
  String? failure;
  final routes = <String>[];
  @override
  Future<Data> post(String route, Data body, {
    required String? session, required bool Function() current,
  }) async {
    routes.add(route);
    expect(route, 'status');
    expect(current(), isTrue);
    expect(session, isNull);
    expect(body, isEmpty);
    if (!available) throw const OnlineError('connection');
    if (failure case final reason?) throw OnlineError(reason);
    return {'ok':true};
  }
  @override
  void disconnect() {}
}

class _Catalog implements Engine {
  Data players = {
    'selected': 'main',
    'language': 'ru',
    'items': <String, dynamic>{'main': <String, dynamic>{'name': 'Игрок 1'}},
  };

  @override
  ClientLog get log => throw StateError('Unexpected log access');

  @override
  Future<Data> call(Data command) async {
    if (command['op'] == 'players') {
      players = command['players'];
      return {};
    }
    if (command['op'] != 'catalog') fail('Unexpected change to the local game');
    return {
      'players': players,
      'games': [
        {'profile': 'sochi', 'closed': false, 'manual': false, 'deal': 2},
      ],
    };
  }
}

class _Table extends OnlineApi {
  @override
  int seat = -1;
  @override
  String code = '';
  @override
  bool get connected => seat >= 0;

  int seats = 6;
  int target = 1;
  int members = 1;
  int rev = 1;
  int reads = 0;
  bool lost = false;
  bool loseNextResponse = false;
  bool between = false;
  bool closed = false;
  bool loseMoveResponse = false;
  bool expired = false;
  bool allowClaim = false;
  Data control = {'generation': 0, 'used': false, 'pausedMs': 0, 'vote': null};
  final proposals = <(int, int, String, List<int>?)>[];
  final votes = <(int, String, bool)>[];
  int rooms = 0;
  int cancellations = 0;
  final joins = <String>[];
  final actions = <String>[];
  final nexts = <int>[];

  @override
  Future<void> create(int seats, int target) async {
    rooms++;
    seat = 0;
    this.seats = seats;
    this.target = target;
    code = '012345';
  }

  @override
  Future<void> join(String code) async {
    joins.add(code);
    if (code != '012345') throw const OnlineError('unknown_room');
    if (members == seats) throw const OnlineError('full');
    this.code = code;
    seat = members++;
  }

  List<String> get names => List.generate(members, (i) => 'Игрок ${i+1}');

  @override
  Future<Data> lobby() async {
    reads++;
    if (lost) throw const OnlineError('connection');
    if (expired) throw const OnlineError('invalid_session');
    return {
      'seat': seat, 'seats': seats, 'room': code,
      'members': members, 'names': names, 'target': target,
    };
  }

  @override
  Future<Data> view() async {
    reads++;
    if (lost) throw const OnlineError('connection');
    final state = fixture.state(humans: seats);
    state['game']['tricks'] = List.filled(seats, 0);
    if (allowClaim && seat == 0) {
      state['game']['tricks'] = [1, 0, 0, 0, 0, 2];
      state['game']['actions'].add(<String, dynamic>{'id':'claim','label':'Завершить по согласию'});
    }
    if (seat != 0) {
      state['game']['actions'] = [];
      state['game']['hand'] = <int>[];
    }
    state.addAll({
      'viewer': seat, 'seat': seat, 'names': names, 'mode': 'digital',
      'rules': {'profile': 'sochi', 'target': target},
      'balances': [1440, -1440, 0, 0, 0, 0],
      'ledger': <String, dynamic>{
        'pool': List.filled(seats, 2), 'mountain': List.filled(seats, 0),
        'whists': List.generate(seats, (_) => List.filled(seats, 0)),
      },
      'closed': closed, 'audited': true,
      '_control': {...control},
      'deal': between || closed ? 2 : 1,
      if (between || closed) 'game': null,
    });
    return {'ok': true, 'rev': rev, 'state': state};
  }

  @override
  Future<void> act(int rev, String id) async {
    actions.add('$rev/$id');
    this.rev++;
    between = true;
    if (loseMoveResponse) {
      lost = true;
      throw const OnlineError('connection');
    }
  }

  @override
  Future<void> next(int rev) async {
    nexts.add(rev);
    this.rev++;
    closed = true;
    if (loseNextResponse) {
      lost = true;
      throw const OnlineError('connection');
    }
  }

  @override
  Future<void> propose(int rev, int generation, String kind, {List<int>? tricks}) async {
    proposals.add((rev, generation, kind, tricks));
    ballot(kind, mine: 'yes', tricks: tricks);
  }

  void ballot(String kind, {String mine = '', List<int>? tricks}) {
    control = {
      ...control, 'generation': 1,
      'vote': <String, dynamic>{
        'id': 'ballot1', 'by': mine.isEmpty ? 1 : seat, 'kind': kind,
        'yes': 1, 'no': 0, 'needed': kind == 'pause' ? 4 : seats,
        'mine': mine, 'leftMs': 30000, 'tricks': tricks,
      },
    };
  }

  @override
  Future<void> vote(int rev, String id, bool yes) async {
    votes.add((rev, id, yes));
    control = {...control, 'generation': 2, 'vote': null};
  }

  @override
  Future<void> leave() async {
    cancellations++;
    await forget();
  }

  @override
  Future<void> forget() async { seat = -1; code = ''; }
  @override
  void close() { seat = -1; code = ''; }
}

// A vote without a majority changes the tally, but not the game revision
// or ballot generation. Hold a real pre-vote snapshot across the write.
class _LateBallot extends _Table {
  final delayed = Completer<Data>();
  Data? previous;
  bool holdNextRead = false;

  @override
  Future<Data> view() async {
    final snapshot = await super.view();
    if (!holdNextRead) return snapshot;
    holdNextRead = false;
    previous = snapshot;
    return delayed.future;
  }

  @override
  Future<void> vote(int rev, String id, bool yes) async {
    votes.add((rev, id, yes));
    control = {
      ...control,
      'vote': <String, dynamic>{...control['vote'] as Data, 'mine': 'yes', 'yes': 2},
    };
  }
}

Future<void> _open(WidgetTester t, _Table table) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 800);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => LobbyModes(
        nearby: () {}, manual: () {}, resumeOnline: table.connected,
        online: () async {
          await Navigator.push(context, MaterialPageRoute<void>(
            builder: (_) => OnlineRoom(api: table)));
          if (context.mounted) update(() {});
        },
      ),
    )),
  ));
  expect(find.text('Играть рядом'), findsOneWidget);
  expect(find.text('Игра вживую'), findsOneWidget);
  await _press(t, table.connected ? 'Вернуться за стол' : 'Играть онлайн');
}

Future<void> _press(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

Future<void> _menu(WidgetTester t, String action) async {
  await t.tap(find.byTooltip('Меню стола'));
  await t.pumpAndSettle();
  await _press(t, action);
}

Future<void> _poll(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 650));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('A pause missed entirely in the background has no invented rejection', (t) async {
    final table = _Table()..members = 6..seat = 1;
    table.ballot('pause', mine: 'yes');
    await _open(t, table);
    expect(find.text('Вы за'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    table.control = {'generation': 3, 'used': true, 'pausedMs': 0, 'vote': null};
    await t.pump(const Duration(seconds: 130));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('не принято'), findsNothing);
    expect(find.text('Голосование завершено. Игра продолжается.'), findsOneWidget);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isFalse);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Pause blocks inputs across polls and only the server resumes play', (t) async {
    final table = _Table()..members = 6;
    await table.create(6, 1);
    await _open(t, table);
    await _menu(t, 'Пауза на 90 секунд');
    await _press(t, 'Отмена');
    expect(table.proposals, isEmpty);
    await _menu(t, 'Пауза на 90 секунд');
    await _press(t, 'Предложить');
    expect(table.proposals, [(1, 0, 'pause', null)]);
    expect(find.text('Вы за'), findsOneWidget);
    expect(find.text('За'), findsNothing);
    expect(find.bySemanticsLabel('Осталось 30 с'), findsOneWidget);
    table.control = {'generation': 2, 'used': true, 'pausedMs': 90000, 'vote': null};
    await _poll(t);
    expect(find.text('Игра на паузе'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
    expect(find.byKey(const Key('live-card-9')).hitTestable(), findsNothing);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isTrue);
    table.control['pausedMs'] = 1;
    await _poll(t);
    expect(find.text('0:01'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(find.text('Игра на паузе'), findsOneWidget);
    table.control = {'generation': 3, 'used': true, 'pausedMs': 0, 'vote': null};
    await _poll(t);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isFalse);
    await t.tap(find.byTooltip('Меню стола'));
    await t.pumpAndSettle();
    expect(find.text('Пауза на 90 секунд'), findsNothing);
    expect(find.text('Пауза использована'), findsOneWidget);
    expect(table.actions, isEmpty);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Ballot stays reachable at 320 dp and large text', (t) async {
    final table = _Table()..members = 6..seat = 5;
    table.ballot('round', tricks: [1, 5, 2, 0, 0, 2]);
    await _open(t, table);
    t.view.physicalSize = const Size(320, 560);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('За'));
    await t.pumpAndSettle();
    expect(find.text('За').hitTestable(), findsOneWidget);
    await _press(t, 'За');
    expect(table.votes, [(1, 'ballot1', true)]);
    expect(t.takeException(), isNull);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('A late poll cannot reopen voting on the same revision and ballot', (t) async {
    final table = _LateBallot()..members = 6..seat = 5..ballot('pause');
    await _open(t, table);
    table.holdNextRead = true;
    await _poll(t);
    final before = table.previous!;
    expect(before['state']['_control']['vote']['mine'], '');
    await _press(t, 'За');
    expect(find.text('Вы за'), findsOneWidget);
    expect(table.rev, before['rev']);
    expect(table.control['generation'], before['state']['_control']['generation']);
    final reads = table.reads;
    table.delayed.complete(before);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(table.reads, reads, reason: 'Observe the late response before the next refresh');
    expect(find.text('Вы за'), findsOneWidget);
    expect(find.text('За'), findsNothing);
    expect(find.text('Против'), findsNothing);
    expect(table.votes, [(1, 'ballot1', true)]);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('A fresh ballot interrupts a draft and rapid rejection sends one vote', (t) async {
    final table = _Table()..members = 6;
    await table.create(6, 1);
    await _open(t, table);
    await _menu(t, 'Завершить партию');
    expect(find.textContaining('Текущая сдача не войдёт в счёт'), findsOneWidget);
    table.ballot('pause');
    await _poll(t);
    expect(find.text('Предложить'), findsNothing);
    expect(find.text('Против'), findsOneWidget);
    await t.tap(find.text('Против'));
    await t.tap(find.text('Против'));
    await t.pumpAndSettle();
    expect(table.votes, [(1, 'ballot1', false)]);
    expect(table.proposals, isEmpty);
    expect(table.actions, isEmpty);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isFalse);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Split keeps awarded tricks and allows only complete proposals', (t) async {
    final table = _Table()..members = 6..allowClaim = true;
    await table.create(6, 1);
    await _open(t, table);
    await _menu(t, 'Завершить сдачу');
    expect(find.text('Осталось распределить · 7'), findsOneWidget);
    expect(find.text('Игрок 6 · 2 (уже взято)'), findsOneWidget);
    expect(find.byTooltip('Добавить · Игрок 6'), findsNothing);
    await _press(t, 'Предложить');
    expect(table.proposals, isEmpty);
    await t.tap(find.bySemanticsLabel('Все · Игрок 2'));
    await t.pumpAndSettle();
    expect(find.text('Осталось распределить · 0'), findsOneWidget);
    await _press(t, 'Предложить');
    expect(table.proposals.single.$3, 'round');
    expect(table.proposals.single.$4, [1, 7, 0, 0, 0, 2]);
    expect(find.text('Итог по взяткам'), findsOneWidget);
    expect(table.actions, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Expired seat returns to room entry without claiming a second place', (t) async {
    final table = _Table()..members = 6..expired = true;
    await table.create(6, 1);
    await _open(t, table);
    expect(table.connected, isFalse);
    expect(find.text('Создать комнату'), findsOneWidget);
    expect(table.rooms, 1);
    expect(table.joins, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Guests can vote to end between deals without dealing another hand', (t) async {
    final table = _Table()..members = 6..seat = 5..between = true;
    await _open(t, table);
    await _menu(t, 'Завершить партию');
    expect(find.textContaining('Все сыгранные сдачи'), findsOneWidget);
    await _press(t, 'Предложить');
    expect(table.proposals, [(1, 0, 'end', null)]);
    expect(table.nexts, isEmpty);
    expect(table.actions, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Build configuration gates online play in the actual home screen', (t) async {
    // A widget test has no Android Keystore. Model a successful empty restore.
    const channel = MethodChannel('preferans/online-seat');
    const profile = MethodChannel('preferans/online-profile');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(profile, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(profile, null));
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.reset);
    final probe = _Probe();
    await t.pumpWidget(PreferansApp(engine: _Catalog(), onlineTransport: () => probe));
    await t.pumpAndSettle();
    expect(probe.routes, isEmpty);
    expect(calls, onlineEnabled ? ['restore'] : isEmpty);
    expect(find.text('Продолжить игру').hitTestable(), findsOneWidget);
    expect(find.text('Играть рядом').hitTestable(), findsOneWidget);
    expect(find.text('Игра вживую').hitTestable(), findsOneWidget);
    if (!onlineEnabled) {
      expect(find.text('Играть онлайн'), findsNothing);
      return;
    }
    await _press(t, 'Играть онлайн');
    expect(probe.routes, ['status']);
    expect(find.text('Создать комнату'), findsOneWidget);
    await t.tap(find.byType(BackButton).hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Продолжить игру').hitTestable(), findsOneWidget);
  });

  testWidgets('Unavailable service is anonymous, retryable and never reserves a seat', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 620);
    addTearDown(t.view.reset);
    final messenger = t.binding.defaultBinaryMessenger;
    final methods = <String>[];
    for (final name in ['preferans/online-seat', 'preferans/online-profile']) {
      final channel = MethodChannel(name);
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final probe = _Probe()..available=false;
    await t.pumpWidget(PreferansApp(engine:_Catalog(), onlineTransport:()=>probe));
    await t.pumpAndSettle();
    expect(probe.routes,isEmpty);
    for (var i=0; i<2; i++) {
      await t.ensureVisible(find.text('Играть онлайн'));
      await _press(t,'Играть онлайн');
      expect(find.text('Сервер недоступен'), findsOneWidget);
      expect(find.text('Создать комнату'), findsNothing);
      expect(find.textContaining('Bluetooth'), findsOneWidget);
      if (i==0) {
        await _press(t,'В главное меню');
        expect(find.text('Продолжить игру'), findsOneWidget);
        expect(find.text('Вернуться за стол'), findsNothing);
      }
    }
    probe.available = true;
    probe.failure = 'server_incompatible';
    await _press(t,'Повторить');
    expect(find.text('Версии не совпадают'), findsOneWidget);
    expect(find.text('Сервер недоступен'), findsNothing);
    probe.failure = 'storage';
    await _press(t,'Повторить');
    expect(find.text('Не удалось войти в игру'), findsOneWidget);
    expect(find.text('Сервер недоступен'), findsNothing);
    probe.failure = null;
    await _press(t,'Повторить');
    expect(find.text('Создать комнату'), findsOneWidget);
    expect(find.text('Сервер недоступен'), findsNothing);
    expect(probe.routes,List.filled(5,'status'));
    expect(methods, everyElement('restore'));
    await t.tap(find.byType(BackButton).hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Играть рядом'), findsOneWidget);
  },skip:!onlineEnabled);

  testWidgets('The real profile switch hides and restores only the selected seat', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.reset);
    final catalog = _Catalog();
    catalog.players['items']['other'] = <String, dynamic>{'name': 'Ирина'};
    const seats = MethodChannel('preferans/online-seat');
    const profiles = MethodChannel('preferans/online-profile');
    final messenger = t.binding.defaultBinaryMessenger;
    var restores = 0;
    messenger.setMockMethodCallHandler(seats, (call) async {
      expect(call.method, 'restore');
      restores++;
      return jsonEncode({'owners': {'main': {
        'room': '123456', 'seat': 1, 'root': onlineRoot, 'token': 'a' * 32,
      }}});
    });
    messenger.setMockMethodCallHandler(profiles, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(seats, null);
      messenger.setMockMethodCallHandler(profiles, null);
    });
    await t.pumpWidget(PreferansApp(engine: catalog, onlineTransport: _Probe.new));
    await t.pumpAndSettle();
    Future<void> switchTo(String name) async {
      await t.tap(find.byKey(const Key('player-hub')));
      await t.pumpAndSettle();
      await _press(t, name);
      await t.tap(find.byType(BackButton).hitTestable());
      await t.pumpAndSettle();
    }
    expect(restores, 1);
    expect(find.text('Вернуться за стол'), findsOneWidget);
    await switchTo('Ирина');
    expect(find.text('Вернуться за стол'), findsNothing);
    await _press(t, 'Играть онлайн');
    expect(find.text('Создать комнату'), findsOneWidget);
    await t.tap(find.byType(BackButton).hitTestable());
    await t.pumpAndSettle();
    await switchTo('Игрок 1');
    expect(find.text('Вернуться за стол'), findsOneWidget);
  }, skip: !onlineEnabled);

  testWidgets('No online entry without an enabled transport', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(
      body: LobbyModes(nearby: () {}, manual: () {}))));
    expect(find.text('Играть онлайн'), findsNothing);
    expect(find.text('Играть рядом'), findsOneWidget);
  });

  testWidgets('Create once, retain a seat on back, cancel only after consent', (t) async {
    final table = _Table();
    await _open(t, table);
    await _press(t, 'Создать комнату');
    await t.tap(find.bySemanticsLabel('Мест 6'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Пуля 1'));
    await t.pump();
    await t.tap(find.text('Открыть стол'));
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    expect((table.seats, table.target, table.rooms), (6, 1, 1));
    expect(find.bySemanticsLabel('Код комнаты 012345'), findsOneWidget);
    expect(find.text('Свободно'), findsNWidgets(5));
    table.members++;
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Игрок 2'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(table.connected, isTrue);
    await _press(t, 'Вернуться за стол');
    expect(find.text('За столом 2 из 6'), findsOneWidget);
    for (final leave in [false, true]) {
      await t.tap(find.byTooltip('Меню стола'));
      await t.pumpAndSettle();
      await _press(t, 'Закрыть комнату');
      await _press(t, leave ? 'Закрыть комнату' : 'Остаться');
      expect(table.connected, !leave);
    }
    expect(table.cancellations, 1);
    expect(find.text('Играть онлайн'), findsOneWidget);
  });

  testWidgets('Code validation, explicit rejection and guest waits for the host', (t) async {
    final table = _Table();
    await _open(t, table);
    await _press(t, 'Войти по коду');
    final field = find.byKey(const Key('online-code'));
    await t.enterText(field, '12aa3');
    await _press(t, 'Войти');
    expect(find.textContaining('шесть цифр кода'), findsOneWidget);
    expect(table.joins, isEmpty);
    await t.enterText(field, '123456');
    await _press(t, 'Войти');
    expect(find.textContaining('Комната не найдена'), findsOneWidget);
    expect(table.connected, isFalse);
    await t.enterText(field, '012345');
    await _press(t, 'Войти');
    expect(table.joins.last, '012345');
    expect(find.text('За столом 2 из 6'), findsOneWidget);
    table.members = 6;
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.byType(LiveTable), findsOneWidget);
    expect(find.text('Ходит Игрок 1'), findsOneWidget);
    expect(find.byKey(const Key('live-card-9')), findsNothing);
    table.between = true;
    table.rev++;
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('Следующая сдача'), findsNothing);
    expect(find.textContaining('Ждём, когда ведущий'), findsOneWidget);
    expect(table.nexts, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Waiting guest retains the seat through interrupted lobby and menu', (t) async {
    final table = _Table();
    await table.join('012345');
    await _open(t, table);
    expect(find.text('За столом 2 из 6'), findsOneWidget);
    table.lost = true;
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.textContaining('Связь прервалась'), findsOneWidget);
    await t.tap(find.byTooltip('Меню стола'));
    await t.pumpAndSettle();
    await _press(t, 'В меню · сохранить место');
    expect(table.connected, isTrue);
    table.lost = false;
    await _press(t, 'Вернуться за стол');
    expect(find.text('За столом 2 из 6'), findsOneWidget);
    expect(table.joins, ['012345']);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Seventh player stays outside a full room', (t) async {
    final table = _Table()..members = 6;
    await _open(t, table);
    await _press(t, 'Войти по коду');
    await t.enterText(find.byKey(const Key('online-code')), '012345');
    await _press(t, 'Войти');
    expect(find.text('Все места за столом заняты.'), findsOneWidget);
    expect(find.byType(LiveTable), findsNothing);
    expect(table.connected, isFalse);
    expect(table.reads, 0);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Создать комнату'), findsOneWidget);
  });

  testWidgets('Suspend polling in background, revalidate on resume, decline leaving', (t) async {
    final table = _Table()..members = 6;
    await table.create(6, 1);
    await _open(t, table);
    expect(find.bySemanticsLabel('Сдача 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Ходит Игрок 1'), findsOneWidget);
    final before = table.reads;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 8));
    expect(table.reads, before);
    table.lost = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump();
    expect(table.reads, before + 1);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isTrue);
    table.lost = false;
    await t.tap(find.byTooltip('Обновить'));
    await t.pumpAndSettle();
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isFalse);
    await t.tap(find.byTooltip('Меню стола'));
    await t.pumpAndSettle();
    await _press(t, 'Покинуть стол');
    await _press(t, 'Остаться');
    expect(table.connected, isTrue);
    expect(table.actions, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Next deal is not repeated while the new score is unavailable', (t) async {
    final table = _Table()..members = 6..between = true..loseNextResponse = true;
    await table.create(6, 1);
    await _open(t, table);
    final next = find.text('Следующая сдача');
    await t.tap(next);
    await t.tap(next);
    await t.pump();
    await t.pump();
    expect(table.nexts, [1]);
    expect(find.textContaining('Связь прервалась'), findsOneWidget);
    final reads = table.reads;
    await t.pump(const Duration(seconds: 1));
    expect(table.reads, reads + 1);
    expect(table.nexts, [1]);
    table.lost = false;
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(table.nexts, [1]);
    expect(next, findsNothing);
    expect(find.text('Итоги партии'), findsOneWidget);
    await _press(t, 'В главное меню');
  });

  testWidgets('Lost move response blocks input, retries only reads and shows all six results', (t) async {
    final table = _Table()..members = 6..loseMoveResponse = true;
    await table.create(6, 1);
    await _open(t, table);
    expect(find.text('Сдача 1'), findsOneWidget);
    await t.tap(find.byKey(const Key('live-card-9')));
    await t.pump(const Duration(milliseconds: 800));
    await t.pumpAndSettle();
    await t.tap(find.text('Сыграть'));
    await t.pump();
    await t.pump();
    expect(table.actions, ['1/card:9']);
    expect(find.textContaining('Связь прервалась'), findsOneWidget);
    expect(t.widget<LiveTable>(find.byType(LiveTable)).paused, isTrue);
    final baseline = table.reads;
    await t.pump(const Duration(seconds: 1));
    expect(table.reads, baseline + 1);
    table.lost = false;
    await t.pump(const Duration(seconds: 1));
    expect(table.reads, baseline + 1);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(table.actions, ['1/card:9']);
    expect(find.text('Итог сдачи 1'), findsOneWidget);
    await t.tap(find.text('Следующая сдача'));
    await t.tap(find.text('Следующая сдача'));
    await t.pumpAndSettle();
    expect(table.nexts, [2]);
    expect(find.text('Итоги партии'), findsOneWidget);
    expect(find.bySemanticsLabel('Игрок 1, пуля 1, гора 0, баланс +12'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Игрок [1-6], пуля')), findsNWidgets(6));
    expect(find.text('В главное меню').hitTestable(), findsOneWidget);
    await t.tap(find.byTooltip('Счёт игры'));
    await t.pumpAndSettle();
    expect(find.text('Счёт партии'), findsOneWidget);
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();
    await _press(t, 'В главное меню');
    expect(table.connected, isFalse);
  });
}
