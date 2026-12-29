import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/bridge/frb_generated.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/player_stats.dart';

class _Engine implements Engine {
  _Engine(this.responses);
  final List<Future<Data> Function()> responses;
  final calls = <Data>[];
  @override
  ClientLog get log => throw StateError('Unexpected log access');

  @override
  Future<Data> call(Data command) {
    calls.add(command);
    return responses.removeAt(0)();
  }
}

Data _deal({
  String profile = 'sochi',
  String kind = 'play',
  String finish = 'played',
  int level = 6,
  int tricks = 0,
  bool mine = true,
  bool whist = false,
}) => {
  'profile': profile,
  'kind': kind,
  'finish': finish,
  'level': kind == 'play' ? level : 0,
  'tricks': tricks,
  'mine': mine,
  'whist': whist,
};

Widget _app(_Engine engine, {String owner = 'first', double scale = 1}) =>
    MaterialApp(home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: PlayerStats(
        engine: engine, owner: owner, name: 'ОченьДлинноеИмяИгрока',
      ),
    ));

void _metric(String label, String value) {
  final row = find.ancestor(of: find.text(label), matching: find.byType(Wrap));
  expect(find.descendant(of: row, matching: find.text(value)), findsOneWidget,
      reason: label);
}

void main() {
  test('Rust statistics agree with the solo journal and exclude other profiles', () async {
    final folder = Directory('build/test_native/${uniqueId()}')
      ..createSync(recursive: true);
    final engine = await Engine.start(
      testFolder: folder,
      library: File('../engine/target/debug/preferans_engine.dll').absolute.path,
    );
    addTearDown(() async {
      await engine.log.flush();
      RustLib.dispose();
      for (final file in folder.listSync().whereType<File>()) {
        file.deleteSync();
      }
      folder.deleteSync();
    });
    final presets = (await engine.call({'op': 'catalog'}))['profiles'] as List;
    final game = uniqueId();
    Future<List> rows(String owner) async =>
        (await engine.call({'op': 'statistics', 'owner': owner}))['rows'] as List;
    var session = await engine.call({
      'op': 'new', 'owner': 'first', 'game': game, 'rev': 0,
      'names': ['Вы', 'Бот 1', 'Бот 2'], 'manual': false, 'humans': 1,
      'dealer': 2, 'rules': presets.first,
    });
    expect(await rows('first'), isEmpty);
    for (var i = 0; i < 100 && session['state']['game'] != null; i++) {
      final state = session['state'];
      session = await engine.call({
        'game': game, 'rev': session['rev'],
        if (state['bot']) 'op': 'bot'
        else ...{'op': 'act', 'id': state['game']['actions'].first['id']},
      });
    }
    final result = session['state']['history'].single['result'];
    expect(await rows('first'), [
      {
        'profile': presets.first['profile'],
        'kind': result['kind'], 'level': result['level'],
        'mine': result['declarer'] == 0, 'tricks': result['tricks'][0],
        'whist': result['whist'].contains(0), 'finish': result['finish'],
      },
    ]);
    expect(await rows('second'), isEmpty);
  }, skip: !Platform.isWindows);

  testWidgets('Contract credit follows the scorer and the rules filter', (tester) async {
    final engine = _Engine([() async => {'rows': [
      _deal(finish: 'conceded'),
      _deal(finish: 'half', level: 7),
      _deal(finish: 'escape', level: 7),
      _deal(level: 8, tricks: 7),
      _deal(level: 9, tricks: 10),
      _deal(level: 10, tricks: 10, finish: 'agreed'),
      _deal(level: 10, tricks: 9, finish: 'agreed'),
      _deal(profile: 'peter', tricks: 4),
    ]}]);
    await tester.pumpWidget(_app(engine));
    await tester.pumpAndSettle();
    expect(find.text('Завершено сдач с ботами · 8'), findsOneWidget);
    _metric('Выполнено заказов', '4 из 8');
    _metric('Заказ 6', '1 из 2');
    _metric('Заказ 7', '1 из 2');
    _metric('Заказ 8', '0 из 1');
    _metric('Заказ 9', '1 из 1');
    _metric('Заказ 10', '1 из 2');
    _metric('Соперники спасовали', '1');
    _metric('Соперник взял полвиста', '1');
    _metric('Вы ушли без игры', '1');
    await tester.tap(find.text('Питер'));
    await tester.pumpAndSettle();
    expect(find.text('Завершено сдач с ботами · 1'), findsOneWidget);
    _metric('Выполнено заказов', '0 из 1');
    _metric('Заказ 6', '0 из 1');
    expect(find.text('Заказ 7'), findsNothing);
    await tester.tap(find.text('Сочи'));
    await tester.pumpAndSettle();
    _metric('Выполнено заказов', '4 из 7');
    expect(engine.calls, [{'op': 'statistics', 'owner': 'first'}]);
  });

  testWidgets('Whist, own misere and pass averages stay separate at 320 dp', (tester) async {
    tester.view.physicalSize = const Size(320, 570);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engine = _Engine([() async => {'rows': [
      _deal(mine: false, whist: true, tricks: 3),
      _deal(mine: false, whist: true, tricks: 2, finish: 'agreed'),
      _deal(mine: false, whist: true, finish: 'half'),
      _deal(mine: false, tricks: 4),
      _deal(kind: 'misere', mine: false),
      _deal(kind: 'misere'),
      _deal(kind: 'misere', tricks: 1),
      _deal(kind: 'pass'),
      _deal(kind: 'pass', tricks: 3, finish: 'agreed'),
      _deal(kind: 'pass', profile: 'nk', tricks: 6),
    ]}]);
    await tester.pumpWidget(_app(engine, scale: 1.8));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Сочи'));
    await tester.tap(find.text('Сочи'));
    await tester.pumpAndSettle();
    _metric('Выполнено заказов', '—');
    _metric('Сдач на висте', '2');
    _metric('Ваши взятки на висте', '5');
    _metric('Отдельно за полвиста', '1');
    expect(find.text('1 из 2'), findsOneWidget);
    _metric('Сдач', '2');
    _metric('Взяток в среднем', '1,50');
    await tester.ensureVisible(find.text('1,50'));
    expect(find.text('1,50').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Broken data is not displayed as zero and retry loads the owner', (tester) async {
    final engine = _Engine([
      () async => throw const EngineFailure('test offline'),
      () async => {'rows': [_deal(finish: 'unknown')]},
      () async => {'rows': [_deal(level: 7, tricks: 8)]},
    ]);
    await tester.pumpWidget(_app(engine));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      expect(find.text('Не удалось загрузить статистику.'), findsOneWidget);
      expect(find.text('Заказ 7'), findsNothing);
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
    }
    _metric('Заказ 7', '1 из 1');
    expect(engine.calls.length, 3);
  });

  testWidgets('Previous profile is hidden immediately when owner changes', (tester) async {
    final second = Completer<Data>();
    final engine = _Engine([
      () async => {'rows': [_deal(profile: 'rostov', level: 8, tricks: 9)]},
      () => second.future,
    ]);
    await tester.pumpWidget(_app(engine));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ростов'));
    await tester.pumpAndSettle();
    _metric('Заказ 8', '1 из 1');
    await tester.pumpWidget(_app(engine, owner: 'second'));
    expect(find.text('Заказ 8'), findsNothing);
    second.complete({'rows': []});
    await tester.pumpAndSettle();
    expect(find.textContaining('Завершите первую сдачу'), findsOneWidget);
    expect(engine.calls.last, {'op': 'statistics', 'owner': 'second'});
  });
}
