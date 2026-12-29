import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/main.dart';

const _surface = Key('lab-table');

// Sample a fixed patch of the real frame at 1 pixel per logical unit. Keep
// the original screen coordinates even when the ace rises above the fan.
Future<Uint8List> _cardPixels(WidgetTester t, Rect patch) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_surface));
  final pixels = await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final width = patch.width.toInt();
      final height = patch.height.toInt();
      final bytes = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        final row = (patch.top.toInt() + y) * image.width + patch.left.toInt();
        final offset = y * width * 4;
        bytes.setRange(offset, offset + width * 4, data.buffer.asUint8List(),
            data.offsetInBytes + row * 4);
      }
      return bytes;
    } finally {
      image.dispose();
    }
  });
  return pixels!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['Manrope', 'Lora', 'MaterialIcons']) {
      final path = family == 'MaterialIcons'
          ? 'fonts/MaterialIcons-Regular.otf'
          : 'assets/fonts/$family.ttf';
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    final width = size.width.toInt();
    testWidgets('Training table $width, rejected suit, selection and trick', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      await t.pumpWidget(const RepaintBoundary(
        key: _surface,
        child: PreferansApp(training: true),
      ));
      await t.pumpAndSettle();
      final frame = find.byKey(_surface);
      final play = find.byKey(const Key('play'));
      expect(find.text('Выберите пику'), findsOneWidget);
      await expectLater(frame, matchesGoldenFile('goldens/table-$width.png'));

      // Only the uncovered rank and suit of the ace, without the changing
      // message above the hand or the action button below it.
      final ace = t.getRect(find.byKey(const Key('ace-spade')));
      final index = Rect.fromLTWH(ace.left + 2, ace.top + 2, 14, 23);
      expect(ace.contains(index.bottomRight), isTrue);
      final initial = await _cardPixels(t, index);

      final wrong = t.getRect(find.byKey(const Key('queen-diamond')));
      await t.tapAt(wrong.topLeft + Offset(14, wrong.height / 3));
      await t.pumpAndSettle();
      expect(find.text('Сначала нужно ответить в масть'), findsOneWidget);
      expect(t.widget<FilledButton>(play).onPressed, isNull);
      await expectLater(frame, matchesGoldenFile('goldens/invalid-$width.png'));
      expect(listEquals(initial, await _cardPixels(t, index)), isTrue,
          reason: 'Rejected suit must leave the ace unchanged');

      // Cards overlap. The exposed index is a stable target in either layout.
      await t.tapAt(ace.topLeft + Offset(14, ace.height / 3));
      await t.pumpAndSettle();
      expect(find.text('Туз пик'), findsOneWidget);
      expect(t.widget<FilledButton>(play).onPressed, isNotNull);
      await expectLater(frame, matchesGoldenFile('goldens/selected-$width.png'));

      expect(listEquals(initial, await _cardPixels(t, index)), isFalse,
          reason: 'Selection must visibly change the ace itself');

      await t.tap(play);
      await t.pumpAndSettle();
      expect(find.text('Ваша взятка'), findsOneWidget);
      await expectLater(frame, matchesGoldenFile('goldens/won-$width.png'));
      expect(t.takeException(), isNull);
    });
  }
}
