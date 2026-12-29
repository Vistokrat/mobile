import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/table_art.dart';
import 'package:preferans/table_light.dart';

import 'live_table_test.dart' show screen, state;

const _frame = Key('shader-frame');

Widget _surface(Widget child, {bool reduced = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Center(
    child: RepaintBoundary(
      key: _frame,
      child: SizedBox(
        width: 100,
        height: 146,
        child: ColoredBox(color: Colors.black, child: child),
      ),
    ),
  ),
);

Future<Uint8List> _rgba(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData();
      return bytes!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('Real felt shader has green fibres and a soft pool of light', (t) async {
    await t.pumpWidget(_surface(const TableLight.felt()));
    await t.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is Felt), findsNothing);
    final pixels = await _rgba(t);
    final center = (54 * 100 + 40) * 4;
    expect(pixels[center + 1], greaterThan(pixels[center]));
    expect(pixels[center + 1], greaterThan(pixels[1] + 30));
    expect({for (int x = 25; x < 55; x++) pixels[(54 * 100 + x) * 4 + 1]}.length,
        greaterThan(2));
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('A single glint favours the edge and finishes with no tint', (t) async {
    await t.pumpWidget(_surface(const TableLight.glint()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 230));
    final pixels = await _rgba(t);
    expect(pixels[70 * 4], greaterThan(100));
    expect(pixels[(73 * 100 + 50) * 4], inInclusiveRange(1, 34));
    await t.pump(const Duration(milliseconds: 300));
    expect((await _rgba(t))[70 * 4], 0);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('Missing shader keeps the original felt and card artwork', (t) async {
    Future<ui.FragmentProgram> missing(String path) =>
        Future.error(StateError('Missing $path'));
    await t.pumpWidget(_surface(TableLight.felt(load: missing)));
    await t.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is Felt), findsOneWidget);
    expect((await _rgba(t))[1], greaterThan(0));
    await t.pumpWidget(_surface(TableLight.glint(load: missing)));
    await t.pumpAndSettle();
    expect((await _rgba(t))[70 * 4], 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('Only a raised card can glint and reduced motion skips it', (t) async {
    final sent = <Map<String, dynamic>>[];
    final deal = state();
    await t.pumpWidget(screen(deal, sent));
    final card = find.byKey(const Key('live-card-9'));
    await t.ensureVisible(card);
    await t.pumpAndSettle();
    final light = find.descendant(of: card, matching: find.byType(TableLight));
    expect(light, findsNothing);
    await t.tap(card);
    await t.pump();
    expect(light, findsOneWidget);
    await t.pumpWidget(screen(deal, sent, reduced: true));
    await t.pumpAndSettle();
    expect(light, findsNothing);
    expect(find.text('Восьмёрка треф'), findsOneWidget);
    expect(sent, isEmpty);
    expect(t.takeException(), isNull);
  });
}
