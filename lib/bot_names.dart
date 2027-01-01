import 'dart:math';

import 'l10n/catalog.dart';

// Only complete, reviewed first names. Neither the device's contacts nor
// user-supplied nicknames are a source of bot names.
const botFirstNames = <String, String>{
  'Анна': 'Anna', 'Лев': 'Lev', 'Нина': 'Nina', 'Миша': 'Misha',
  'Вера': 'Vera', 'Иван': 'Ivan', 'Лиза': 'Lisa', 'Илья': 'Ilya',
  'Оля': 'Olya', 'Павел': 'Pavel', 'Соня': 'Sonya', 'Артём': 'Artem',
  'Лена': 'Lena', 'Дима': 'Dima', 'Маша': 'Masha', 'Роман': 'Roman',
};

String _label(String name) => msgText('botLabel',
    [displayLanguage == 'en' ? botFirstNames[name]! : name]);

// Keep the marker first so an ellipsis can never make a bot look human.
String localizedBotName(String wire, int number) {
  for (final entry in botFirstNames.entries) {
    if (wire == 'Бот · ${entry.key}' || wire == 'Bot · ${entry.value}') {
      return _label(entry.key);
    }
  }
  return msgText('online_match_024', [number]);
}

/// The setup screen holds this draw through all rebuilds. Persist the final
/// labels with the new game. No names are ever redrawn while loading a save.
final class BotDraw {
  BotDraw({Random? random}) : _order = botFirstNames.keys.toList()..shuffle(random);
  final List<String> _order;

  List<String> forTable(Iterable<String> people, int count) {
    final used = people.map((name) => name.trim().toLowerCase()).toSet();
    bool available(String name) => !used.contains(name.toLowerCase()) &&
        !used.contains(botFirstNames[name]!.toLowerCase()) &&
        !used.contains(_label(name).toLowerCase());
    return _order.where(available).take(count).map(_label).toList(growable:false);
  }
}
