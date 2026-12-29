import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/bridge/frb_generated.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/main.dart';
import 'package:preferans/player_hub.dart';
import 'package:preferans/practice.dart';
import 'journey_probe.dart';

void main() {
  testWidgets('A timed deal survives practice and a profile switch at 320 dp',
      (t) async {
    t.platformDispatcher.localeTestValue=const Locale('ru');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.reset);
    final folder = Directory('build/test_native/${uniqueId()}')
      ..createSync(recursive: true);
    final engine = (await t.runAsync(() => Engine.start(
      testFolder: folder,
      library: File('../engine/target/debug/preferans_engine.dll').absolute.path,
    )))!;
    addTearDown(() async {
      await engine.log.flush();
      RustLib.dispose();
      for (final file in folder.listSync().whereType<File>()) {
        file.deleteSync();
      }
      folder.deleteSync();
    });

    final game = uniqueId();
    final positions = <Data>[];
    Future<Data> native(Data command) async =>
        (await t.runAsync(() => engine.call(command)))!;
    Future<Data> original() => native({'op': 'load', 'game': game});
    Future<Data> catalog() => native({'op': 'catalog'});
    // The highest bid guarantees the human receives the kitty and gets to
    // discard. This keeps the scenario independent of the shuffled deck.
    final before = (await t.runAsync(() async {
      var turn = await engine.call({
        'op': 'new', 'owner': 'main', 'game': game, 'rev': 0,
        'names': ['Игрок 1', 'Бот 1', 'Бот 2'], 'manual': false, 'humans': 1,
        'dealer': 2, 'timed': true, 'ai_v1': [2, 3],
        'rules': {'profile': 'sochi', 'target': 100},
      });
      for (var i = 0; i < 110 && turn['state']['game'] != null; i++) {
        final Data state = turn['state'];
        final Data position = state['game'];
        final bool bot = state['bot'];
        if (!bot) positions.add(position);
        turn = await engine.call({
          'game': game, 'rev': turn['rev'], 'op': bot ? 'bot' : 'act',
          if (!bot) ...{
            'elapsed_ms': 21000,
            'id': i == 0 ? 'bid:31' : position['actions'].first['id'],
          },
        });
      }
      return engine.call({'op': 'load', 'game': game});
    }))!;
    expect(before['state']['game'], isNull);
    expect(before['state']['history'], hasLength(1));
    expect(before['state']['reserves'].single, lessThan(300000));
    expect(positions.last['phase'], 'play');
    final discard = positions.indexWhere((g) => g['phase'] == 'discard');
    expect(discard, greaterThan(0));
    final revision = before['rev'];
    Future<void> checkOriginal() async {
      final saved = await original();
      expect(saved['rev'], revision);
      expect(saved['state'], before['state']);
      expect((await native({'op': 'replay', 'game': game}))['verified'], revision);
      expect((await native({'op': 'statistics', 'owner': 'main'}))['rows'],
          hasLength(1));
    }

    Finder key(String value) => find.byKey(Key(value));
    final probe=JourneyProbe(engine,'journey');
    Future<void> waitFor(Finder target)=>probe.wait(t,target);
    Future<void> tap(Finder target) async {
      await waitFor(target);
      await t.ensureVisible(target);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
    }
    Future<void> practiceAt(int index) async {
      await tap(key('review-deal'));
      await waitFor(key('practice-start'));
      final item = key('decision-$index');
      await t.scrollUntilVisible(item, 260, scrollable: find.descendant(
        of: find.byType(Practice), matching: find.byType(Scrollable),
      ));
      await tap(item);
      await waitFor(find.byType(LiveTable));
      final table = t.widget<LiveTable>(find.byType(LiveTable));
      expect(table.state['game'], positions[index]);
      expect(table.state['reserves'], isNull);
      expect(table.clock, isNull);
    }

    await t.pumpWidget(PreferansApp(engine: engine));
    await waitFor(find.text('Сочи  ·  Итог сдачи 1'));
    expect(find.text('Сочи  ·  Сдача 2'),findsNothing);
    await tap(find.text('Продолжить игру'));
    await practiceAt(discard);
    await tap(find.byTooltip('Вернуться в партию'));
    await waitFor(key('review-deal'));
    await checkOriginal();

    await practiceAt(positions.length - 1);
    final lastCard = positions.last['actions'].first['card'];
    await tap(key('live-card-$lastCard'));
    await tap(key('live-confirm'));
    await waitFor(find.text('Сравнение'));
    expect(find.text('По вистам поровну'), findsOneWidget);
    expect(find.text('Вы повторили исходные решения.'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Вернуться в партию'), 140,
        scrollable: find.descendant(
          of: find.byType(Practice), matching: find.byType(Scrollable),
        ));
    await tap(find.text('Вернуться в партию'));
    await waitFor(key('review-deal'));
    await checkOriginal();

    await tap(find.byTooltip('Меню партии'));
    await tap(find.text('Запомнить стол'));
    await waitFor(find.text('Любимый стол сохранён в профиле.'));
    await t.tap(find.byType(BackButton).hitTestable());
    await tap(key('player-hub'));
    await waitFor(find.byType(PlayerHub));
    final Data favorite = (await catalog())['players']['items']['main']['favorite'];
    expect(favorite.keys, unorderedEquals([
      'op', 'rules', 'names', 'humans', 'manual', 'dealer', 'timed', 'ai_v1',
    ]));
    expect(favorite['timed'], isTrue);
    expect(favorite['ai_v1'], [2, 3]);
    expect(favorite['op'], 'new');
    expect(freshTable({...favorite, 'game': game, 'token': 'old', 'rev': 100,
      'owner': 'old', 'reserves': [1], 'history': ['old']}), favorite);
    await tap(find.text('Добавить'));
    await t.enterText(find.byType(TextField), 'игрок 1');
    await t.pump();
    final add = find.widgetWithText(FilledButton, 'Добавить');
    expect(t.widget<FilledButton>(add).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Ирина');
    final beforeAdd=probe.mark;
    await tap(add);
    await probe.wait(t,find.text('Ирина'),operation:'players',after:beforeAdd);
    final second = await catalog();
    final String selected = second['players']['selected'];
    expect(selected, isNot('main'));
    expect(second['players']['items'][selected], {'name': 'Ирина'});
    expect(second['games'], isEmpty);
    Finder profileList() => find.descendant(
      of: find.byType(PlayerHub), matching: find.byType(Scrollable),
    ).first;
    final emptyFavorite = find.textContaining('чтобы сохранить любимые правила');
    await t.scrollUntilVisible(emptyFavorite, 160, scrollable: profileList(), maxScrolls: 10);
    expect(emptyFavorite, findsOneWidget);
    expect(find.text('Любимый стол'), findsNothing);
    await t.scrollUntilVisible(find.text('Игрок 1'), -160, scrollable: profileList(), maxScrolls: 10);
    await tap(find.text('Игрок 1'));
    // The online profile tile can push quick start outside the lazy viewport.
    await waitFor(find.byType(PlayerHub));
    await t.scrollUntilVisible(
      find.text('Любимый стол'), 160,
      scrollable: profileList(),
      maxScrolls: 10,
    );
    await waitFor(find.text('Любимый стол'));
    await tap(find.text('Любимый стол'));
    await waitFor(find.byType(LiveTable));
    final reopened = await catalog();
    expect(reopened['games'], hasLength(2));
    final fresh = (reopened['games'] as List).singleWhere((g) => g['id'] != game);
    final copy = await native({'op': 'load', 'game': fresh['id']});
    expect(copy['state']['history'], isEmpty);
    expect(copy['state']['balances'], [0, 0, 0]);
    expect(copy['state']['reserves'], [300000]);
    expect(reopened['players']['items']['main']['last'], favorite);
    await checkOriginal();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    // Let the queued opening animation finish after leaving the table. The
    // detached bot must not append a move to the new game.
    await t.pump(const Duration(seconds: 3));
    final abandoned = await native({'op': 'load', 'game': fresh['id']});
    expect(abandoned['rev'], copy['rev']);
  }, skip: !Platform.isWindows);
}
