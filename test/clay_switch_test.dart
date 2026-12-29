import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/clay_switch.dart';

const _title = 'Таймер на ход';
const _row = Key('test-setting');

Widget _settings(List<bool> changes, {
  bool enabled = true,
  bool reduced = false,
  double scale = 1,
  bool initial = false,
}) {
  var checked = initial;
  return MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced, textScaler: TextScaler.linear(scale)),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SizedBox(height: 36),
            StatefulBuilder(builder: (context, update) => ClaySwitchTile(
              key: _row,
              title: const Text(_title),
              subtitle: const Text('20 секунд на ход и 5 минут запаса на партию.'),
              value: checked,
              onChanged: !enabled ? null : (next) {
                changes.add(next);
                update(() => checked = next);
              },
            )),
            const SizedBox(height: 960),
          ],
        ),
      ),
    ),
  );
}

Finder _grip() => find.descendant(of: find.byKey(_row), matching: find.byType(AnimatedScale));

void main() {
  testWidgets('a tap on the label or the relief changes the setting once and exposes its state',
      (t) async {
    final changes = <bool>[];
    await t.pumpWidget(_settings(changes));
    final control = find.bySemanticsLabel(RegExp(_title));
    expect(t.getSemantics(control), isSemantics(
      hasToggledState: true, isToggled: false, hasTapAction: true,
    ));
    await t.tap(find.text(_title));
    await t.pumpAndSettle();
    expect(changes, [true]);
    expect(t.getSemantics(control), isSemantics(
      hasToggledState: true, isToggled: true, hasTapAction: true,
    ));
    await t.tap(_grip());
    await t.pumpAndSettle();
    expect(changes, [true, false]);
  });

  testWidgets('drag only commits on release and never repeats the current state', (t) async {
    final changes = <bool>[];
    await t.pumpWidget(_settings(changes));
    final finger = await t.startGesture(t.getCenter(_grip()) - const Offset(16, 0));
    await finger.moveBy(const Offset(34, 0));
    await t.pump();
    expect(changes, isEmpty);
    await finger.up();
    await t.pumpAndSettle();
    expect(changes, [true]);
    await t.drag(_grip(), const Offset(38, 0));
    await t.pumpAndSettle();
    expect(changes, [true]);
    await t.drag(_grip(), const Offset(-38, 0));
    await t.pumpAndSettle();
    expect(changes, [true, false]);
  });

  testWidgets('cancellation and a second finger outside the tile return the grip', (t) async {
    final changes = <bool>[];
    await t.pumpWidget(_settings(changes));
    final cancelled = await t.startGesture(t.getCenter(_grip()));
    await cancelled.moveBy(const Offset(36, 0));
    await cancelled.cancel();
    await t.pumpAndSettle();
    expect(changes, isEmpty);
    final first = await t.startGesture(t.getCenter(_grip()));
    await first.moveBy(const Offset(30, 0));
    final second = await t.startGesture(const Offset(100, 350));
    await t.pump();
    await second.up();
    await first.up();
    await t.pumpAndSettle();
    expect(changes, isEmpty);
    await t.tap(find.text(_title));
    await t.pumpAndSettle();
    expect(changes, [true]);
  });

  testWidgets('a vertical swipe scrolls and a locked switch ignores both input paths', (t) async {
    final changes = <bool>[];
    await t.pumpWidget(_settings(changes));
    await t.drag(_grip(), const Offset(0, -55));
    await t.pumpAndSettle();
    expect(t.state<ScrollableState>(find.byType(Scrollable)).position.pixels, greaterThan(0));
    expect(changes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(_settings(changes, enabled: false));
    await t.tap(find.text(_title));
    await t.drag(_grip(), const Offset(38, 0));
    await t.pumpAndSettle();
    expect(changes, isEmpty);
  });

  testWidgets('320 dp large text and reduced motion stay usable', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 620);
    addTearDown(t.view.reset);
    final changes = <bool>[];
    await t.pumpWidget(_settings(changes, scale: 1.8, reduced: true));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byKey(_row)).height, greaterThanOrEqualTo(48));
    expect(t.widget<AnimatedScale>(_grip()).duration, Duration.zero);
    await t.tap(_grip());
    await t.pump();
    expect(changes, [true]);
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
  });
}
