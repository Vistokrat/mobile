import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/pool_board.dart';
import 'package:preferans/scores.dart';
import 'package:preferans/l10n/strings.dart';

import 'support/table_fonts.dart';

Data _table(int count) {
  final zeros = List.filled(count, 0);
  return {
    'names': ['Лев', 'Анна', 'Иван', 'Георгий', 'Софья', 'Александр']
        .take(count).toList(),
    'mode': 'digital', 'humans': count, 'dealer': 0, 'deal': 1,
    'active': [for (int i=1;i<=(count==2 ? 2 : 3);i++) i%count],
    'history': [], 'segments': [], 'closed': false, 'audited': true,
    'balances': zeros, 'total': zeros,
    'rules': <String, dynamic>{
      'profile': 'sochi', 'target': 20, 'gentle': false, 'half': false,
      'whist_ten': false, 'stalingrad': true, 'progress': [1], 'starts': [6],
    },
    'ledger': <String, dynamic>{
      'stage': 0, 'pool': zeros, 'mountain': zeros, 'whists': List.filled(count, zeros),
    },
  };
}

Future<void> _open(WidgetTester t, Data data) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 600);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Manrope'),
    home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showGameScore(context, data), child: const Text('Открыть'),
    ))),
  ));
  await t.tap(find.text('Открыть'));
  await t.pumpAndSettle();
  expect(find.text(msgText('scores_001')), findsOneWidget);
  expect(find.byKey(const Key('score-simple')), findsOneWidget);
  expect(find.byType(PoolBoard), findsNothing);
  expect(find.text(msgText('scores_003')).hitTestable(), findsOneWidget);
  expect(t.takeException(), isNull);
}

Future<void> _detail(WidgetTester t) async {
  await t.tap(find.byKey(const Key('score-pool')));
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(loadTableFonts);

  for (final locale in ['ru', 'en']) {
    testWidgets('Three balances fit without scrolling at large type ($locale)', (t) async {
      addTearDown(() => appLanguage.value = 'ru');
      appLanguage.value = locale;
      t.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final data = _table(3)
        ..['names'] = ['Игрок 1', 'Бот 1', 'Бот 2']
        ..['viewer'] = 0
        ..['balances'] = [84, -36, -48];
      await _open(t, data);
      final mine = find.byKey(const Key('viewer-balance'));
      expect(t.getCenter(mine).dx, greaterThan(230));
      expect(find.text('Бот 2').hitTestable(), findsOneWidget);
      expect(t.getBottomLeft(find.text('Бот 2')).dy,
          lessThan(t.getTopLeft(find.text(msgText('scores_003'))).dy));
      expect(find.byKey(const Key('score-pool')).hitTestable(), findsOneWidget);
      await _detail(t);
      expect(find.byType(PoolBoard), findsOneWidget);
    });
  }

  testWidgets('Narrow score names wrap and each seat has readable directional whists',(t)async{
    t.platformDispatcher.textScaleFactorTestValue=1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final game=_table(3)..['viewer']=0;
    game['names'][0]='Александр Александрович';
    game['ledger']['whists']=[[0,8,2],[4,0,6],[8,0,0]];
    await _open(t,game);
    expect(find.text('Баланс в вистах'),findsOneWidget);
    await _detail(t);
    final name=find.text('№1 · Александр Александрович');
    expect(t.widget<Text>(name).maxLines,isNull);
    expect(t.getTopLeft(find.byKey(const Key('viewer-balance'))).dy,greaterThan(t.getBottomLeft(name).dy));
    expect(find.text('Висты на игрока «Анна» · 4'),findsOneWidget);
    await t.ensureVisible(find.byType(PoolBoard));
    await t.pumpAndSettle();
    for(final n in ['Александр Александрович','Анна','Иван']){
      expect(find.semantics.byLabel(RegExp('^\\d · $n\\.')),findsOne);
    }
    expect(t.takeException(),isNull);
  });

  testWidgets('Summary reflects Rust balances, exact half points, viewer and active deal', (t) async {
    final data = _table(3);
    data['deal'] = 4;
    data['game'] = <String, dynamic>{};
    data['viewer'] = 1;
    data['rules']['target'] = 10;
    data['ledger']['pool'] = [16, 13, 0];
    data['balances'] = [1680, -720, -960];
    await _open(t, data);
    expect(find.text('Сдача 4'), findsOneWidget);
    expect(find.text('Лев'), findsOneWidget);
    expect(find.text('Анна · Вы'), findsOneWidget);
    expect(find.text('Пуля 8 из 10'), findsOneWidget);
    expect(find.text('Пуля 6,5 из 10'), findsOneWidget);
    expect(find.text('+14'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('viewer-balance'))).data, '-6');
    expect(find.text('-8'), findsOneWidget);
    expect(t.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .map((bar) => bar.value), [0.8, 0.65, 0.0]);
    await _detail(t);
    expect(find.byType(PoolBoard), findsOneWidget);
    await t.tap(find.byKey(const Key('score-simple')));
    await t.pumpAndSettle();
    expect(find.byType(PoolBoard), findsNothing);
    expect(find.text('Пуля 6,5 из 10'), findsOneWidget);
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();
    expect(find.text('Открыть').hitTestable(), findsOneWidget);
    expect(data['ledger']['pool'], [16, 13, 0]);
    expect(data['balances'], [1680, -720, -960]);
  });

  testWidgets('Petersburg shared goal does not imply a personal finish line', (t) async {
    final data = _table(3);
    data['rules']['profile'] = 'peter';
    data['ledger']['pool'] = [50, 0, 0];
    await _open(t, data);
    expect(find.textContaining('Общая цель — 60'), findsOneWidget);
    expect(find.text('Пуля 25'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Открыть').hitTestable(), findsOneWidget);
  });

  testWidgets('A short landscape screen can close the score with magnified text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final data = _table(6);
    await _open(t, data);
    t.view.physicalSize = const Size(640, 320);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.byKey(const Key('score-pool')));
    await _detail(t);
    await t.ensureVisible(find.text('6 · Александр'));
    await t.pumpAndSettle();
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Открыть').hitTestable(), findsOneWidget);
  });

  testWidgets('Dismissing the score outside the panel keeps the table unchanged', (t) async {
    final table = _table(2);
    await _open(t, table);
    await t.tapAt(const Offset(20, 10));
    await t.pumpAndSettle();
    expect(find.text('Открыть').hitTestable(), findsOneWidget);
    expect(table['history'], isEmpty);
    expect(table['balances'], [0, 0]);
    expect(table['closed'], isFalse);
  });

  testWidgets('Six seats keep large text and long names separate from balances', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final data = _table(6);
    const name = 'Александр Александрович';
    data['names'][0] = name;
    data['balances'] = [640, -640, 0, 0, 0, 0];
    await _open(t, data);
    expect(find.text(name), findsOneWidget);
    expect(find.text('+5 1/3'), findsOneWidget);
    expect(find.text('−5 1/3'), findsOneWidget);
    await t.ensureVisible(find.text('Александр'));
    await t.pumpAndSettle();
    expect(find.text('Готово').hitTestable(), findsOneWidget);
    await _detail(t);
    final first = find.text('1 · $name');
    final amount = find.text('+5 1/3');
    expect(first, findsOneWidget);
    expect(amount, findsOneWidget);
    expect(t.getBottomLeft(first).dy, lessThan(t.getTopLeft(amount).dy));
    await t.ensureVisible(find.text('6 · Александр'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Bluetooth score keeps the guest seat and original postings', (t) async {
    final guest = peerView({
      ..._table(3), 'viewer': 1, 'deal': 3,
      'balances': [640, -320, -320],
      'ledger': <String, dynamic>{
        'stage': 0, 'pool': [4, 0, 0], 'mountain': [0, 0, 0],
        'whists': [[0, 0, 0], [8, 0, 0], [8, 0, 0]],
      },
      'history': [
        <String, dynamic>{
          'dealer': 0, 'notes': ['Пересдача по решению стола'], 'actions': [],
          'result': <String, dynamic>{'kind': 'redeal', 'level': 0, 'suit': 0, 'whist': []},
        },
        <String, dynamic>{
          'dealer': 0, 'actions': [],
          'notes': ['№1 · пуля 2 (игра)', '№2 → №1 · 4 вистов (за взятки)'],
          'result': <String, dynamic>{
            'kind': 'play', 'level': 6, 'suit': 0, 'whist': [1, 2],
            'declarer': 0, 'tricks': [6, 2, 2],
          },
        },
      ],
    }, 1);
    expect(validTable(guest), isTrue);
    expect(guest.containsKey('total'), isFalse);
    await _open(t, guest);
    expect(find.text('Сдача 2'), findsOneWidget);
    expect(find.text('Анна · Вы'), findsOneWidget);
    await _detail(t);
    final board = t.widget<PoolBoard>(find.byType(PoolBoard));
    expect(board.felt, isTrue);
    expect(board.viewer, 1);
    expect(board.target, '20');
    expect(board.whists[1][0], '4');
    expect(board.pool[0], '2');
    await t.ensureVisible(find.byType(PoolBoard));
    expect(t.getBottomLeft(find.byType(PoolBoard)).dy,
        lessThanOrEqualTo(t.getTopLeft(find.text('Готово')).dy));
    expect(t.widget<Text>(find.byKey(const Key('viewer-balance'))).data, '−2 2/3');
    expect(find.text('+5 1/3'), findsOneWidget);
    expect(find.text('Счёт проверен'), findsOneWidget);
    final postings = find.text('Начисления по сдачам');
    await t.ensureVisible(postings);
    await t.tap(postings);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Пересдача по решению стола')).dy,
        lessThan(t.getTopLeft(find.text('Анна → Лев · 4 вистов (за взятки)')).dy));
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();
    expect(find.text('Открыть'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Four seats show a full sheet, shared play has no personal balance', (t) async {
    final table = _table(4);
    table['rules']['profile'] = 'nk';
    await _open(t, table);
    expect(find.byKey(const Key('viewer-balance')), findsNothing);
    expect(find.textContaining('по договорённости'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _detail(t);
    expect(t.widget<PoolBoard>(find.byType(PoolBoard)).target, '∞');
    expect(find.text('Ваш баланс'), findsNothing);
    expect(find.text('Первые записи появятся после сдачи.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(t.getBottomLeft(find.byType(PoolBoard)).dy, lessThan(600));
  });

  for (final n in [2, 5, 6]) {
    testWidgets('$n seats use the list at 320 x 600', (t) async {
      final table = _table(n);
      await _open(t, table);
      expect(find.text(table['names'].last), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(n));
      await _detail(t);
      expect(find.byType(PoolBoard), findsNothing);
      expect(find.text('$n · ${table['names'].last}'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(n));
      final help = find.text('Как читать счёт');
      await t.ensureVisible(help);
      await t.tap(help);
      await t.pumpAndSettle();
      expect(find.textContaining('Висты пишут на соперника'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Segment without total shows only available results', (t) async {
    final table = _table(3)..remove('total');
    table['humans'] = 1;
    table['segments'] = [
      {'rules': {'profile': 'peter'}, 'balances': [120, -120, 0], 'history': []},
    ];
    await _open(t, table);
    expect(find.text('Лев · Вы'), findsOneWidget);
    await _detail(t);
    expect(t.widget<PoolBoard>(find.byType(PoolBoard)).viewer, 0);
    expect(find.text('За весь вечер'), findsNothing);
    final segment = find.text('Питер · завершено');
    await t.ensureVisible(segment);
    await t.tap(segment);
    await t.pumpAndSettle();
    expect(find.text('-1'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Rules change retains supplied total and deal numbering', (t) async {
    final table = _table(3);
    table['deal'] = 3;
    table['total'] = [640, -320, -320];
    table['audited'] = false;
    table['segments'] = [
      {'rules': {'profile': 'peter'}, 'balances': [640, -320, -320], 'history': []},
    ];
    table['history'] = [
      <String, dynamic>{
        'dealer': 1, 'notes': [], 'actions': [],
        'result': <String, dynamic>{'kind': 'redeal', 'whist': []},
      },
    ];
    await _open(t, table);
    await _detail(t);
    expect(find.text('Счёт проверен'), findsNothing);
    expect(find.text('За весь вечер'), findsOneWidget);
    expect(find.text('5 1/3'), findsOneWidget);
    final postings = find.text('Начисления по сдачам');
    await t.ensureVisible(postings);
    await t.tap(postings);
    await t.pumpAndSettle();
    expect(find.text('Сдача 2 · Пересдача'), findsOneWidget);
    expect(find.text('Без начислений'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
