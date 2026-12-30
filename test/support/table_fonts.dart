import 'package:flutter/services.dart';

/// Real glyph metrics, loaded once per suite and awaited by each test. A font
/// error belongs to the test that needs it and must fail its setup.
Future<void> loadTableFonts() => _fonts;

final _fonts = _load();

Future<void> _load() async {
  for (final font in ['Manrope', 'Lora', 'MaterialIcons']) {
    final path = font == 'MaterialIcons'
        ? 'fonts/MaterialIcons-Regular.otf'
        : 'assets/fonts/$font.ttf';
    await (FontLoader(font)..addFont(rootBundle.load(path))).load();
  }
}
