import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/l10n/strings.dart';
import 'package:preferans/player_hub.dart';

void main() {
  test('Every locale preserves all keys and substitution fields', () {
    final source = catalogs['ru']!;
    expect(catalogs.keys, unorderedEquals(languageNames.keys));
    for (final messages in catalogs.values) {
      validateCatalog(source, messages);
    }
    expect(catalogs['en']!.values.where((s) => RegExp('[а-яА-ЯёЁ]').hasMatch(s)), isEmpty);
  });
  test('Missing, surplus and malformed translations are refused', () {
    const source = {'a': '{p1} {p2}'};
    for(final invalid in <Map<String,String>>[
      {}, {'b':'{p1} {p2}'}, {...source,'x':'x'}, {'a':'{p1}'},
      {'a':'{p1} {p1}'}, {'a':'{p1} {p2} {new}'}, {'a':''},
    ]) {
      expect(() => validateCatalog(source, invalid), throwsFormatException);
    }
    validateCatalog(source, {'a':'{p2} · {p1}'});
    expect(() => msgText('bad-key'), throwsStateError);
    expect(() => msgText('bidHold'), throwsArgumentError);
  });
  test('Unsupported settings fall back to Russian and substitutions stay literal', () {
    addTearDown(() => appLanguage.value='ru');
    expect(const PlayerBook({'language':42}).language,'ru');
    appLanguage.value = 'en';
    expect(gameTerm('7 пики'), '7 spades');
    expect(gameTerm('Здесь · 7 пики'), 'Hold · 7 spades');
    expect(gameTerm('7 пики без прикупа'), '7 spades without talon');
    expect(gameTerm('Рука №3'),'Hand #3');
    expect(gameTerm('Заявка должна быть выше предыдущей'),'Bid higher than the previous bid');
    expect(gameTerm('Для закрытия пули нужно согласие всех участников после сдачи'),
        'All players must agree to end the game after the deal');
    expect(gameTerm('Т пики'),'A spades');
    expect(cardMark('Д♥'),'Q♥');
    expect(actionLabel('Pass'),'Пас');
    expect(actionLabel('Пас 2'),'Пас 2');
    expect(gameTerm('Карты Ирины'),'Карты Ирины');
    expect(gameTerm('Здесь · Ирина'), 'Здесь · Ирина');
    expect(gameTerm('Ирина без прикупа'), 'Ирина без прикупа');
    expect(displayDecimal('0.5'), '0.5');
    expect(gameTerm('Bluetooth отключён'), 'Bluetooth is off');
    expect(gameTerm('Сопряжение отменено. Выберите стол ещё раз.'),
        'Pairing was cancelled. Select the table again.');
    expect(msgText('poolYou'), 'You');
    expect(gameTerm('Возможный прикуп не гарантирует нужных взяток. Пас снижает риск недобора.'),isNot(matches(RegExp('[а-яА-Я]'))));
    expect(msgText('bidHold',['{p1} · Сочи']),contains('{p1} · Сочи'));
    appLanguage.value = 'unknown';
    expect(appLanguage.value,'ru');
    expect(msgText('poolYou'), 'Вы');
    expect(displayDecimal('0.5'), '0,5');
    expect(gameTerm('7 пики'), '7 пики');
  });
}
