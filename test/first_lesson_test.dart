import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/guide.dart';

class _Session {
  _Session(this.t);

  final WidgetTester t;
  Map<String, dynamic> saved = {};
  int starts = 0, skips = 0, writes = 0;
  bool failSave = false, failStart = false;
  Completer<void>? hold;

  Future<void> open({double scale = 1}) async {
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: FirstLesson(
        key: UniqueKey(),
        progress: saved,
        onSave: (value) async {
          writes++;
          await hold?.future;
          if (failSave) throw StateError('write failed');
          saved = jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
        },
        onSkip: () async { skips++; },
        onStart: () async {
          if (failStart) throw StateError('start failed');
          starts++;
        },
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<void> tap(Finder target) async {
    expect(target, findsOneWidget);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<void> text(String label) => tap(find.text(label));
  Future<void> card(String id) => tap(find.byKey(ValueKey('lesson-$id')));
}

void main() {
  testWidgets('A wrong trump cannot advance and the answer survives a restart', (t) async {
    final session = _Session(t);
    await session.open();
    await session.card('7♥');
    expect(find.textContaining('сначала нужно ответить в масть'), findsOneWidget);
    expect(find.text('Дальше'), findsNothing);
    expect(session.saved['attempts'], isEmpty);
    await session.open();
    expect(find.text('Попробуйте ещё раз'), findsOneWidget);
    await session.card('Т♠');
    expect(find.textContaining('Туз старше короля'), findsOneWidget);
    expect(session.saved['attempts'], isEmpty);
    await session.text('Дальше');
    expect(find.text('Сколько нужно взять?'), findsOneWidget);
    await session.text('К меню');
    expect(session.skips, 1);
    expect(session.starts, 0);
  });

  testWidgets('Corrupt checkpoints never skip questions or create a score', (t) async {
    final session = _Session(t);
    const base = <String, dynamic>{
      'version': 1, 'step': 10, 'answer': null, 'retry': false, 'attempts': [],
    };
    for (final invalid in <Map<String, dynamic>>[
      {...base, 'step': -1},
      {...base, 'step': 999},
      {...base, 'step': '10'},
      {...base, 'answer': 3},
      {...base, 'answer': 1},
      {...base, 'answer': 0, 'retry': false},
      {...base, 'step': 11, 'attempts': ['1']},
      {...base, 'step': 11, 'attempts': [0]},
      {...base, 'step': 15, 'attempts': [1, 1, 1, 1]},
      {...base, 'step': 15, 'answer': 0, 'attempts': [1, 1, 1, 1, 1]},
    ]) {
      session.saved = invalid;
      await session.open();
      expect(find.text('Ваша первая взятка'), findsOneWidget, reason: '$invalid');
      expect(find.textContaining('Не удалось прочитать'), findsOneWidget);
      expect(find.text('Играть с ботами'), findsNothing);
    }
    expect(session.writes, 0);
    await session.text('Я уже умею');
    expect(session.skips, 1);
    expect(session.starts, 0);
  });

  testWidgets('A pending save ignores double taps, a failed save can retry or exit', (t) async {
    final session = _Session(t)
      ..hold = Completer<void>()
      ..failSave = true;
    await session.open();
    final wrong = find.byKey(const ValueKey('lesson-7♥'));
    await t.ensureVisible(wrong);
    await t.pumpAndSettle();
    await t.tap(wrong);
    await t.tap(wrong);
    await t.pump();
    expect(session.writes, 1);
    session.hold!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    expect(session.saved, isEmpty);
    await session.card('Т♠');
    expect(session.writes, 1);
    expect(find.text('Дальше'), findsNothing);
    session.failSave = false;
    await session.text('Сохранить ещё раз');
    expect(session.saved['retry'], true);
    expect(find.textContaining('Не удалось сохранить'), findsNothing);
    session.failSave = true;
    await session.card('Т♠');
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    await session.text('Я уже умею');
    expect(session.skips, 1);
    expect(session.starts, 0);
  });

  testWidgets('320dp at large type, full lesson, five fresh decisions, restart and play', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.reset);
    final session = _Session(t);
    await session.open(scale: 1.6);
    for (final move in <Future<void> Function()>[
      () => session.card('Т♠'),
      () => session.text('Да, семи хватит'),
      () => session.card('7♦'),
      () => session.text('6 червей'),
      () => session.text('Добавлю к своим картам'),
      () => session.text('Обе семёрки'),
      () => session.text('Вист'),
      () => session.card('7♣'),
      () => session.text('Избегать новых взяток'),
    ]) {
      await move();
      expect(find.text('Верно!'), findsOneWidget);
      await session.text('Дальше');
    }
    await session.text('В пулю');
    expect(session.saved['attempts'], isEmpty);
    await session.text('Начать мини-тест');
    expect(find.text('Мини-тест · 1 из 5'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    await session.card('К♠');
    expect(find.textContaining('Козырем нельзя бить'), findsOneWidget);
    expect(session.saved['attempts'], isEmpty);
    await session.open(scale: 1.6);
    await session.card('Т♥');
    expect(find.textContaining('Даже туза нельзя сбросить'), findsOneWidget);
    await session.card('8♦');
    expect(session.saved['attempts'], [2]);
    await session.open(scale: 1.6);
    expect(find.text('Верно!'), findsOneWidget);
    await session.text('Дальше');
    expect(session.saved['attempts'], [2]);
    await session.card('9♣');
    await session.text('Дальше');
    await session.text('7 червей');
    await session.text('Дальше');
    await session.card('7♥');
    await session.text('Дальше');
    expect(find.text('Мини-тест · 5 из 5'), findsOneWidget);
    await session.text('В гору');
    expect(session.saved['attempts'], [2, 1, 1, 1, 1]);
    await session.text('Показать итог');
    await session.open(scale: 1.6);
    expect(find.text('С первой попытки — 4 из 5'), findsOneWidget);
    expect(session.starts, 0);
    session.failStart = true;
    await session.text('Играть с ботами');
    expect(find.textContaining('Не удалось начать игру'), findsOneWidget);
    expect(session.starts, 0);
    session.failStart = false;
    await session.text('Играть с ботами');
    expect(session.starts, 1);
    expect(session.skips, 0);
  });

  testWidgets('Replay clears the previous quiz, including earlier first tries', (t) async {
    final session = _Session(t)
      ..saved = {
        'version': 1, 'step': 15, 'answer': null, 'retry': false, 'attempts': [1, 1, 1, 1, 1],
      };
    await session.open();
    expect(find.text('С первой попытки — 5 из 5'), findsOneWidget);
    await session.text('Повторить мини-тест');
    expect(session.saved['attempts'], isEmpty);
    await session.open();
    expect(find.text('Мини-тест · 1 из 5'), findsOneWidget);
    expect(find.text('Показать итог'), findsNothing);
    await session.card('8♦');
    expect(session.saved['attempts'], [1]);
    expect(session.starts, 0);
  });
}
