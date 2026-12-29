import 'package:flutter/foundation.dart';
import 'catalog.dart';
export 'catalog.dart' hide displayLanguage;

final ValueNotifier<String> appLanguage = _AppLanguage();

class _AppLanguage extends ValueNotifier<String> {
  _AppLanguage() : super('ru');

  @override
  set value(String next) {
    displayLanguage = supportedLanguage(next);
    super.value = displayLanguage;
  }
}
