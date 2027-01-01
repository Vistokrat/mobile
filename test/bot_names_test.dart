import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/bot_names.dart';
import 'package:preferans/l10n/catalog.dart';

void main() {
  tearDown(() => displayLanguage = 'ru');
  test('only reviewed names, no nicknames from other profiles', () {
    expect(botFirstNames.keys.join(' '),
        'Анна Лев Нина Миша Вера Иван Лиза Илья Оля Павел Соня Артём Лена Дима Маша Роман');
    expect(botFirstNames.values.join(' '),
        'Anna Lev Nina Misha Vera Ivan Lisa Ilya Olya Pavel Sonya Artem Lena Dima Masha Roman');
    for (final language in ['ru','en']) {
      displayLanguage = language;
      final draw=BotDraw(random:Random(1));
      final picks=draw.forTable(['Anna','  НИНА ','Бот · Лев','Bot · Lev'],5);
      expect(draw.forTable(['Anna','  НИНА ','Бот · Лев','Bot · Lev'],5),picks);
      expect(picks.toSet(),hasLength(5));
      expect(picks.every((n)=>n.startsWith(language=='ru'?'Бот · ':'Bot · ')),isTrue);
      expect(picks.any((n)=>RegExp('Anna|Анна|Нина|Nina|Лев|Lev').hasMatch(n)),isFalse);
      expect(localizedBotName('Guest', 3),language=='ru'?'Бот 3':'Bot 3');
      expect(BotDraw(random:Random(9)).forTable([],5),isNot(picks));
    }
  });
  test('recovered bot identity keeps its marker in either language',(){
    displayLanguage='en';
    expect(localizedBotName('Бот · Анна',1),'Bot · Anna');
    displayLanguage='ru';
    expect(localizedBotName('Bot · Lev',4),'Бот · Лев');
    expect(localizedBotName('Бот · <tag>',2),'Бот 2');
  });
}
