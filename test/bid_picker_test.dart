import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/decision_clock.dart';
import 'package:preferans/engine.dart' show Data;
import 'package:preferans/live_table.dart';

import 'live_table_test.dart' show state;
import 'package:preferans/l10n/strings.dart';

import 'support/table_fonts.dart';

Finder key(String name) => find.byKey(Key(name));

Future<void> tap(WidgetTester t, String name) async {
  final target = key(name);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Widget table(Data data, List<Data> sent, {DecisionClock? clock, double scale = 1}) =>
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: LiveTable(state: data, send: sent.add, busy: false, clock: clock)),
    );

Data auction() => state(phase: 'bid', actions: [
  {'id': 'pass', 'label': 'Пас'},
  {'id': 'bid:3', 'label': '6 червы'},
  {'id': 'bid:4', 'label': '6 БК'},
  {'id': 'bid:5', 'label': '7 пики'},
  {'id': 'bid:6', 'label': '7 трефы'},
  {'id': 'bid:15', 'label': 'Мизер'},
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(loadTableFonts);

  for (final locale in ['ru', 'en']) {
    testWidgets('A short auction keeps seats reachable without a clipped row above the hand ($locale)', (t) async {
      addTearDown(() => appLanguage.value = 'ru');
      appLanguage.value = locale;
      await t.binding.setSurfaceSize(const Size(320, 455));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final hand = auction();
      hand['game']['declarer'] = 1;
      hand['game']['contract'] = '6 червы';
      hand['game']['bids'] = [
        {'seat': 1, 'label': '6 червы'},
        {'seat': 2, 'label': 'Пас'},
      ];
      final sent = <Data>[];
      await t.pumpWidget(table(hand, sent, scale: 1.45));
      await t.pumpAndSettle();
      expect(find.text(msgText('live_table_101', ['Анна'])).hitTestable(), findsOneWidget);
      expect(find.text('Игорь'), findsNothing);
      expect(key('live-more').hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip(msgText('live_table_062')));
      await t.pumpAndSettle();
      final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
      for (final label in ['Игорь', locale == 'en' ? 'Игорь  ·  Pass' : 'Игорь  ·  Пас']) {
        final row = find.text(label);
        await t.scrollUntilVisible(row, 90, scrollable: list);
        await t.pumpAndSettle();
        final sheet = t.getRect(find.byType(ListView));
        expect(t.getRect(row).top, greaterThanOrEqualTo(sheet.top));
        expect(t.getRect(row).bottom, lessThanOrEqualTo(sheet.bottom));
      }
      expect(sent, isEmpty);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Each level has a 48 dp target on a narrow phone', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 569));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(table(auction(), []));
    await tap(t, 'live-more');
    final size = t.getSize(key('bid-level-7'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('The first frame of a new bid highlights the submitted level', (t) async {
    final sent = <Data>[];
    await t.pumpWidget(table(auction(), sent));
    await tap(t, 'live-more');
    Decoration face(String level) => t.widget<DecoratedBox>(
      find.ancestor(of:key('bid-level-$level'),matching:find.byType(DecoratedBox)).first,
    ).decoration;
    final selected = face('6');
    final idle = face('7');
    expect(idle, isNot(selected));
    await t.tap(key('bid-level-7'));
    await t.pump();
    expect(find.text('Заявить 7♠'), findsOneWidget);
    expect(face('7'), selected);
    expect(face('6'), idle);
    expect(sent, isEmpty);
    await t.pumpAndSettle();
  });

  testWidgets('A player following two passes is not called the opening bidder', (t) async {
    final data = auction();
    data['game']['contract'] = '';
    data['game']['bids'] = [
      {'seat':1,'label':'Пас'}, {'seat':2,'label':'Пас'},
    ];
    await t.pumpWidget(table(data, []));
    await t.pumpAndSettle();
    expect(find.text('Первое слово'), findsNothing);
    expect(find.text('Пока все пасовали'), findsOneWidget);
  });

  for (final locale in ['ru', 'en']) {
    testWidgets('The current bid stays visible and a disabled level cannot replace it ($locale)', (t) async {
      addTearDown(() => appLanguage.value = 'ru');
      appLanguage.value = locale;
      await t.binding.setSurfaceSize(const Size(320, 455));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final hand = auction();
      hand['game']['declarer'] = 1;
      hand['game']['contract'] = '6 бубны';
      final sent = <Data>[];
      await t.pumpWidget(table(hand, sent, scale: 1.45));
      await t.pumpAndSettle();
      expect(find.text(msgText('live_table_087')).hitTestable(), findsOneWidget);
      await t.tap(key('live-more').hitTestable());
      await t.pumpAndSettle();
      expect(key('bid-pass').hitTestable(), findsOneWidget);
      expect(key('live-action-bid:3').hitTestable(), findsOneWidget);
      final lead = find.text(msgText('live_table_101', ['Анна'])).hitTestable();
      expect(lead, findsOneWidget);
      expect(t.widget<FilledButton>(key('bid-level-8')).enabled, isFalse);
      await tap(t, 'bid-level-8');
      expect(find.text(locale == 'en' ? 'Bid 6♥' : 'Заявить 6♥'), findsOneWidget);
      expect(sent, isEmpty);
      await tap(t, 'live-action-bid:3');
      expect(sent, [{'op': 'act', 'id': 'bid:3'}]);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Only a current legal combination is sent, once', (t) async {
    final sent = <Data>[];
    await t.pumpWidget(table(auction(), sent));
    await tap(t, 'live-more');
    expect(find.text('Заявить 6♥'), findsOneWidget);
    final stale = t.widget<FilledButton>(key('live-action-bid:3')).onPressed!;
    expect(t.widget<FilledButton>(key('bid-level-8')).onPressed, isNull);
    expect(t.widget<FilledButton>(key('bid-strain-пики')).onPressed, isNull);
    await tap(t, 'bid-strain-БК');
    expect(find.text('Заявить 6БК'), findsOneWidget);
    await tap(t, 'bid-level-7');
    expect(find.text('Заявить 7♠'), findsOneWidget);
    expect(find.descendant(of: key('bid-strain-трефы'),
        matching: find.byType(CustomPaint)), findsWidgets);
    expect(find.descendant(of: key('bid-strain-трефы'),
        matching: find.text('♣')), findsNothing);
    stale();
    expect(sent, isEmpty);
    await tap(t, 'bid-strain-трефы');
    expect(find.text('Заявить 7♣'), findsOneWidget);
    await t.tap(key('live-action-bid:6'));
    await t.tap(key('live-action-bid:6'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(sent, [{'op': 'act', 'id': 'bid:6'}]);
  });

  testWidgets('Small screen and large type keep misère and pass accessible', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final sent = <Data>[];
    await t.pumpWidget(table(auction(), sent, scale: 1.5));
    await tap(t, 'live-more');
    await tap(t, 'bid-level-Мизер');
    expect(find.text('Заявить мизер'), findsOneWidget);
    expect(t.widget<FilledButton>(key('bid-strain-БК')).onPressed, isNull);
    expect(sent, isEmpty);
    await tap(t, 'bid-pass');
    expect(sent, [{'op': 'act', 'id': 'pass'}]);
    expect(t.takeException(), isNull);
  });

  testWidgets('Only special auction commands still offer pass and the original bid ID', (t) async {
    final sent = <Data>[];
    final data = state(phase: 'bid', actions: [
      {'id': 'look', 'label': 'Открыть руку'},
      {'id': 'pass', 'label': 'Пас втёмную'},
      {'id': 'bid:22', 'label': '9 пики без прикупа втёмную'},
    ]);
    data['game']['hand'] = <int>[];
    await t.pumpWidget(table(data, sent));
    await tap(t, 'live-more');
    expect(key('bid-level-6'), findsNothing);
    expect(key('live-action-pass').hitTestable(), findsOneWidget);
    await tap(t, 'live-action-bid:22');
    expect(sent, [{'op': 'act', 'id': 'bid:22'}]);
    expect(t.takeException(), isNull);
  });

  testWidgets('In a very short split screen the entire bid sheet can scroll', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 238));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final sent = <Data>[];
    await t.pumpWidget(table(auction(), sent));
    await tap(t, 'live-more');
    final sheet = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(key('bid-pass'), 80, scrollable: sheet);
    await t.pumpAndSettle();
    expect(key('bid-pass').hitTestable(), findsOneWidget);
    await t.tap(key('bid-pass'));
    await t.pumpAndSettle();
    expect(sent, [{'op': 'act', 'id': 'pass'}]);
    expect(t.takeException(), isNull);
  });

  testWidgets('Dark bids keep no-kitty offers distinct from ordinary bids', (t) async {
    final sent = <Data>[];
    final data = state(phase: 'bid', actions: [
      {'id': 'look', 'label': 'Открыть руку'},
      {'id': 'pass', 'label': 'Пас втёмную'},
      {'id': 'bid:16', 'label': '9 пики втёмную'},
      {'id': 'bid:22', 'label': '9 пики без прикупа втёмную'},
    ]);
    data['game']['hand'] = <int>[];
    await t.pumpWidget(table(data, sent));
    await tap(t, 'live-more');
    expect(find.text('Заявка втёмную'), findsOneWidget);
    expect(find.text('Пас втёмную'), findsOneWidget);
    expect(find.text('Заявить 9♠'), findsOneWidget);
    await tap(t, 'live-action-bid:22');
    expect(sent, [{'op': 'act', 'id': 'bid:22'}]);
  });

  testWidgets('Final order uses the order ID and keeps escape available', (t) async {
    final sent = <Data>[];
    await t.pumpWidget(table(state(phase: 'order', actions: [
      {'id': 'order:3', 'label': '6 червы'},
      {'id': 'order:4', 'label': '6 БК'},
      {'id': 'escape', 'label': 'Уйти без 2'},
    ]), sent));
    await tap(t, 'live-more');
    expect(key('bid-pass'), findsNothing);
    expect(key('live-action-escape'), findsOneWidget);
    await tap(t, 'bid-strain-БК');
    expect(find.text('Заказать 6БК'), findsOneWidget);
    await tap(t, 'live-action-order:4');
    expect(sent, [{'op': 'act', 'id': 'order:4'}]);
  });

  testWidgets('Expiry while choosing a level prevents the pending bid', (t) async {
    var now = 0;
    final sent = <Data>[], expired = <int>[];
    final clock = DecisionClock(now: () => now, onExpire: expired.add);
    addTearDown(clock.dispose);
    final data = auction()..addAll({'_rev': 4, 'reserves': [0, 0, 0]});
    await t.pumpWidget(table(data, sent, clock: clock));
    await tap(t, 'live-more');
    await tap(t, 'bid-level-7');
    expect(clock.running, isTrue);
    now = graceMs;
    await t.tap(key('live-action-bid:5'));
    await t.pumpAndSettle();
    clock.sample();
    expect(sent, isEmpty);
    expect(expired, [4]);
  });
}
