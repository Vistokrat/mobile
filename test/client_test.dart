import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/clay.dart';
import 'package:preferans/clay_switch.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/l10n/strings.dart';
import 'package:preferans/player_hub.dart';
import 'package:preferans/pool_board.dart';
import 'package:preferans/scores.dart';

import 'bid_picker_test.dart' as bids show auction, table, tap;
import 'support/table_fonts.dart';
import 'table_test.dart' show capture, shot;

class _NoGameCommands implements Engine {
  @override
  ClientLog get log => throw StateError('Unexpected engine log access');

  @override
  Future<Data> call(Data command) => throw StateError('Unexpected game command');
}

void _narrow(WidgetTester t, String language) {
  final before = appLanguage.value;
  appLanguage.value = language;
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 600);
  t.platformDispatcher.textScaleFactorTestValue = 1.5;
  addTearDown(() {
    appLanguage.value = before;
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.reset();
  });
}

const _players = <String, dynamic>{
  'selected': 'user7',
  'items': <String, dynamic>{
    'main': <String, dynamic>{'name': 'Пас'},
    'user7': <String, dynamic>{
      'name': 'Ирина',
      'nickname': 'Играть',
      'id': 'M7B42',
      'solved': ['trick-01'],
    },
  },
};

Widget _hub(Future<void> Function(PlayerBook) save) => MaterialApp(
  theme: clayTheme(),
  debugShowCheckedModeBanner: false,
  home: PlayerHub(
    initial: const PlayerBook(_players),
    engine: _NoGameCommands(),
    save: save,
  ),
);

Future<Finder> _languageButton(WidgetTester t, String language) async {
  final field = find.byKey(const Key('language-menu'));
  if (field.evaluate().isEmpty) {
    await t.scrollUntilVisible(field, 150,
      scrollable: find.descendant(
        of: find.byType(ListView), matching: find.byType(Scrollable),
      ).first,
    );
  }
  if (field.hitTestable().evaluate().isEmpty) await t.ensureVisible(field);
  await t.pumpAndSettle();
  await t.tap(field);
  await t.pumpAndSettle();
  final target = find.byKey(Key('language-$language'));
  expect(target.hitTestable(), findsOneWidget);
  return target;
}

Data _score() => {
  'names': ['Пас', 'Ирина', 'Сочи'],
  'mode': 'digital', 'humans': 3, 'dealer': 0, 'deal': 1,
  'active': [1, 2, 0], 'viewer': 1,
  'history': [], 'segments': [], 'closed': false, 'audited': true,
  'balances': [1680, -720, -960], 'total': [1680, -720, -960],
  'rules': <String, dynamic>{'profile': 'sochi', 'target': 10},
  'ledger': <String, dynamic>{
    'stage': 0, 'pool': [16, 12, 12], 'mountain': [0, 4, 8],
    'whists': [[0, 4, 6], [8, 0, 10], [12, 14, 0]],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Load before a RenderObject can subscribe to font change notifications.
  setUp(loadTableFonts);

  test('Unknown language from a later build leaves profile data untouched', () {
    final old = {..._players, 'language': 'unknown-locale'};
    final before = jsonEncode(old);
    final restored = PlayerBook.onDevice(old, 'en');
    expect(languageNames.containsKey(old['language']), isFalse);
    expect(restored.language, 'ru');
    expect(restored.withLanguage('en').items, _players['items']);
    expect(jsonEncode(old), before);
  });
  testWidgets('Profile language selection can be dismissed or reselected without writing', (t) async {
    _narrow(t, 'ru');
    final saved = <PlayerBook>[];
    await t.pumpWidget(RepaintBoundary(
      key: shot,
      child: _hub((book) async => saved.add(book)),
    ));
    final field = find.byKey(const Key('language-menu'));
    expect(t.getSemantics(field), isSemantics(
      label: 'Язык', value: 'Русский', isButton: true, hasTapAction: true, isExpanded: false,
    ));
    expect(find.text('English'), findsNothing);
    final active = await _languageButton(t, 'ru');
    expect(find.descendant(of: active, matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    expect(t.getSemantics(active), isSemantics(label: 'Русский', isSelected: true));
    expect(find.text('English').hitTestable(), findsOneWidget);
    await capture(t, 'language-profile-320');
    await t.tap(active);
    await t.pumpAndSettle();
    expect(find.text('English'), findsNothing);
    await _languageButton(t, 'en');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('English'), findsNothing);
    expect(saved, isEmpty);
    expect(appLanguage.value, 'ru');
    expect(find.text('Профиль'), findsOneWidget);
  });

  testWidgets('Profile commits language only after save and preserves identities', (t) async {
    _narrow(t, 'ru');
    final pending = Completer<void>();
    final saved = <PlayerBook>[];
    await t.pumpWidget(_hub((book) async {
      saved.add(book);
      await pending.future;
    }));
    expect(find.text('Профиль'), findsOneWidget);
    final english = await _languageButton(t, 'en');
    await t.tap(english);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSemantics(find.byKey(const Key('language-menu'))), isSemantics(
      value: 'Русский', isEnabled: false, hasTapAction: false,
    ));
    expect(saved, hasLength(1));
    expect(appLanguage.value, 'ru');
    expect(find.text('Профиль'), findsOneWidget);
    pending.complete();
    await t.pumpAndSettle();
    expect(appLanguage.value, 'en');
    expect(find.text('Profile'), findsOneWidget);
    expect(saved.single.book['language'], 'en');
    final restored = PlayerBook(jsonDecode(jsonEncode(saved.single.book)) as Data);
    expect(restored.language, 'en');
    expect(restored.owner, 'user7');
    expect(restored.items, _players['items']);
    expect(restored.select('main').language, 'en');
    expect(restored.update({'solved': <String>[]}).language, 'en');
    await t.tap(await _languageButton(t, 'ru'));
    await t.pumpAndSettle();
    expect(saved, hasLength(2));
    expect(saved.last.language, 'ru');
    expect(saved.last.items, _players['items']);
    expect(appLanguage.value, 'ru');
    expect(find.text('Профиль'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Failed profile write keeps Russian and allows a clean retry', (t) async {
    _narrow(t, 'ru');
    var attempts = 0;
    await t.pumpWidget(_hub((book) async {
      attempts++;
      if (attempts == 1) throw const EngineFailure('Нет места');
      expect(book.language, 'en');
      expect(book.items, _players['items']);
    }));
    await t.ensureVisible(find.byKey(const Key('language-menu')));
    await t.pumpAndSettle();
    await t.tap(await _languageButton(t, 'en'));
    await t.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('Нет места').hitTestable(), findsOneWidget);
    expect(appLanguage.value, 'ru');
    expect(find.text('Профиль'), findsOneWidget);
    await t.tap(await _languageButton(t, 'en'));
    await t.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Нет места'), findsNothing);
    expect(appLanguage.value, 'en');
    expect(find.text('Profile'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('English bids preserve Russian engine labels and the original action ID', (t) async {
    _narrow(t, 'en');
    final sent = <Data>[];
    final data = bids.auction();
    final actions = jsonEncode(data['game']['actions']);
    await t.pumpWidget(bids.table(data, sent, scale: 1.5));
    await bids.tap(t, 'live-more');
    await bids.tap(t, 'bid-level-7');
    expect(find.text('Bid 7♠'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('bid-pass')),
        matching: find.text('Pass')), findsOneWidget);
    expect(sent, isEmpty);
    await bids.tap(t, 'live-action-bid:5');
    expect(sent, [{'op': 'act', 'id': 'bid:5'}]);
    expect(jsonEncode(data['game']['actions']), actions);
    expect(t.takeException(), isNull);
  });

  testWidgets('Cancelled English bid sends nothing and Pass submits only its own ID', (t) async {
    _narrow(t, 'en');
    final sent = <Data>[];
    await t.pumpWidget(bids.table(bids.auction(), sent, scale: 1.5));
    await bids.tap(t, 'live-more');
    await bids.tap(t, 'bid-level-7');
    final submit = find.byKey(const Key('live-action-bid:5'));
    await t.ensureVisible(submit);
    await t.pumpAndSettle();
    final pointer = await t.startGesture(t.getCenter(submit));
    await pointer.cancel();
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text('Bid 7♠'), findsOneWidget);
    await bids.tap(t, 'bid-pass');
    expect(sent, [{'op': 'act', 'id': 'pass'}]);
    expect(t.takeException(), isNull);
  });

  for (final en in [false, true]) {
    testWidgets('Pool labels preserve seats and directed whists in ${en ? "English" : "Russian"}', (t) async {
      _narrow(t, en ? 'en' : 'ru');
      final data = _score();
      final original = jsonEncode(data);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (context) => TextButton(
          onPressed: () => showGameScore(context, data), child: const Text('Open'),
        ))),
      ));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(find.text(en ? 'Game score' : 'Счёт партии'), findsOneWidget);
      expect(find.text(en ? 'Simple' : 'Просто'), findsOneWidget);
      expect(find.text(en ? 'Pool' : 'Пуля'), findsOneWidget);
      expect(find.text('Пас'), findsOneWidget);
      expect(find.text('Сочи'), findsOneWidget);
      expect(find.text('+14'), findsOneWidget);
      expect(find.text('-6'), findsOneWidget);
      expect(find.text('-8'), findsOneWidget);
      await bids.tap(t, 'score-pool');
      final control = find.byKey(const Key('pool-labels'));
      final board = find.byType(PoolBoard);
      void checkBoard(bool labels) {
        expect(t.widget<ClaySwitchTile>(control).value, labels);
        final paper = t.widget<PoolBoard>(board);
        expect(paper.showLabels, labels);
        expect(paper.viewer, 1);
        expect(paper.target, '10');
        expect(paper.names, data['names']);
        expect(paper.pool, ['8','6','6']);
        expect(paper.mountain, ['0','2','4']);
        expect(paper.whists, [['0','2','3'],['4','0','5'],['6','7','0']]);
        expect(jsonEncode(data), original);
      }

      checkBoard(true);
      await t.ensureVisible(control);
      await t.pumpAndSettle();
      final pointer = await t.startGesture(t.getCenter(control));
      await pointer.cancel();
      await t.pumpAndSettle();
      checkBoard(true);
      await bids.tap(t, 'pool-labels');
      checkBoard(false);
      await bids.tap(t, 'pool-labels');
      checkBoard(true);
      await bids.tap(t, 'score-simple');
      expect(board, findsNothing);
      expect(find.text('+14'), findsOneWidget);
      final done = find.text(en ? 'Done' : 'Готово');
      expect(done.hitTestable(), findsOneWidget);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(find.text('Open').hitTestable(), findsOneWidget);
      expect(jsonEncode(data), original);
      expect(t.takeException(), isNull);
    });
  }
}
