import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/deck.dart';
import 'package:preferans/engine.dart' show Data;
import 'package:preferans/l10n/strings.dart';
import 'package:preferans/live_table.dart';

import 'live_table_test.dart' show state;
import 'support/table_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(loadTableFonts);

  testWidgets('The trick winner and the three cards never overlap while held', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 455);
    t.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final sent = <Data>[];
    Widget show(Data snapshot) => MaterialApp(
      theme: ThemeData(fontFamily: 'Manrope'),
      home: Scaffold(body: LiveTable(state: snapshot, busy: false, send: sent.add)),
    );
    await t.pumpWidget(show(state()));
    final data = state();
    (data['game'] as Data).addAll({
      'last': <Data>[
        {'seat':0, 'card':17}, {'seat':1, 'card':18}, {'seat':2, 'card':19},
      ],
      'last_winner': 2, 'tricks': [0,0,1],
    });
    await t.pumpWidget(show(data));
    await t.pump(const Duration(milliseconds: 310));
    final title = t.getRect(find.text('Взятку взял · Игорь'));
    final trick = find.byWidgetPredicate(
      (w) => w is CardModel && w.card.suit == Suit.diamond && w.flip == 0,
    );
    expect(trick, findsNWidgets(3));
    for (final face in [trick.first, trick.at(1), trick.last]) {
      expect(t.getRect(face).overlaps(title), isFalse);
      expect(t.getBottomRight(face).dy,
          lessThanOrEqualTo(t.getTopLeft(find.byKey(const Key('live-card-0'))).dy));
    }
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    expect(t.takeException(), isNull);
  });

  for (final locale in ['ru', 'en']) {
    testWidgets('Both plays and the legal hand stay visible at 320 dp ($locale)', (t) async {
      t.view.devicePixelRatio = 1;
      // 569 dp minus system bars and the deal toolbar.
      t.view.physicalSize = const Size(320, 455);
      t.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() => appLanguage.value = 'ru');
      appLanguage.value = locale;
      final data = state(actions: [
        {'id': 'card:8', 'card': 8, 'label': '7♣'},
        {'id': 'card:9', 'card': 9, 'label': '8♣'},
      ])..['balances'] = [0, 0, 0];
      (data['game'] as Data).addAll({
        'contract': '9 пики', 'trump': 0, 'declarer': 2, 'whist': [0, 1],
        'table': <Data>[{'card': 13, 'seat': 1}, {'card': 21, 'seat': 2}],
      });
      final sent = <Data>[];
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Manrope'),
        home: Scaffold(body: LiveTable(state: data, busy: false, send: sent.add)),
      ));
      await t.pumpAndSettle();
      final trick = find.byWidgetPredicate(
        (w) => w is CardModel && w.card.rank == Rank.queen &&
            (w.card.suit == Suit.club || w.card.suit == Suit.diamond) && w.flip == 0,
      );
      expect(trick, findsNWidgets(2));
      final hand = find.byKey(const Key('live-card-0'));
      for (final face in [trick.first, trick.last]) {
        expect(t.getTopLeft(face).dy, greaterThanOrEqualTo(0));
        expect(t.getBottomRight(face).dy, lessThan(t.getTopLeft(hand).dy));
        expect(face.hitTestable(), findsOneWidget);
      }
      expect(find.byKey(const Key('live-contract')), findsOneWidget);
      final legal = find.byKey(const Key('live-card-9'));
      expect(t.getSize(legal).width, greaterThanOrEqualTo(48));
      expect(legal.hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('legal-mark-0')), findsNothing);
      expect(find.byKey(const Key('legal-mark-9')), findsOneWidget);
      await t.tap(hand);
      await t.pumpAndSettle();
      expect(sent, isEmpty);
      expect(t.widget<FilledButton>(find.byKey(const Key('live-confirm'))).enabled, isFalse);
      expect(find.text(msgText('live_table_067', [gameTerm(Suit.club.label)])).hitTestable(), findsOneWidget);
      await t.tap(legal);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('live-confirm')));
      await t.pumpAndSettle();
      expect(sent, [{'op': 'act', 'id': 'card:9'}]);
      expect(t.takeException(), isNull);
    });
  }
}
