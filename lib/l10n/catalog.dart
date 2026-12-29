// UI text only. Never pass a nickname, room code, or a saved note as a key.
import 'ru.dart';
import 'en.dart';

const catalogs = {'ru': ru, 'en': en};
const languageNames = {'ru': 'Русский', 'en': 'English'};
String displayLanguage = 'ru';

String supportedLanguage(Object? code) =>
    code is String && catalogs.containsKey(code) ? code : 'ru';

final _field = RegExp(r'\{p([1-9]\d*)\}');

String msgText(String key, [List<Object?> args = const []]) {
  final template = catalogs[displayLanguage]?[key] ?? ru[key];
  if (template == null) throw StateError('Unknown translation key $key');
  return template.replaceAllMapped(_field, (match) {
    final index = int.parse(match[1]!) - 1;
    if (index >= args.length) throw ArgumentError('Missing parameter for $key');
    return args[index].toString();
  });
}

void validateCatalog(Map<String, String> reference, Map<String, String> translation) {
  if (translation.length != reference.length) throw FormatException('Key count');
  List<String> fields(String s) =>
      _field.allMatches(s).map((m) => m[0]!).toList()..sort();
  for (final entry in reference.entries) {
    final value = translation[entry.key];
    if (value == null || value.trim().isEmpty ||
        fields(value).join() != fields(entry.value).join() ||
        value.replaceAll(_field, '').contains(RegExp(r'[{}]'))) {
      throw FormatException('Invalid translation ${entry.key}');
    }
  }
}

// Only for canonical messages supplied by the rules and transport adapters.
// Unknown values stay intact. Free-form text never goes through this function.
final _canonical = {for (final e in ru.entries) e.value: e.key};
String gameTerm(String text) {
  if (displayLanguage == 'ru') return text;
  final token = _canonical[text];
  if (token != null && !text.contains('{')) return msgText(token);
  for (final (pattern, key) in [
    (RegExp(r'^Снос · осталось (\d+)$'), 'phaseDiscard'),
    (RegExp(r'^Принять итог по местам: (.+)\?$'), 'phaseVote'),
    (RegExp(r'^Рука №(\d+)$'), 'inspect'),
    (RegExp(r'^Уйти без (\d+)$'), 'escape'),
  ]) {
    final hit = pattern.firstMatch(text);
    if (hit != null) return msgText(key, [hit[1]]);
  }
  // study.rs uses the same canonical labels for original and alternative moves.
  // Never send chat, player names or manually entered notes here.
  const rank = r'(?:10|[789ВДКТ])';
  const suit = r'(?:пики|трефы|бубны|червы)';
  const card = '$rank $suit';
  final cardName = RegExp('^($rank) ($suit)\$');
  String atom(String value) => msgText(_canonical[value]!);
  String? action(String raw) {
    final match = cardName.firstMatch(raw);
    if (match != null) {
      final face = RegExp('[ВДКТ]').hasMatch(match[1]!) ? atom(match[1]!) : match[1]!;
      return '$face ${atom(match[2]!)}';
    }
    final assigned = RegExp(r'^Месту ([1-6]) · осталось (\d{1,2})$').firstMatch(raw);
    if (assigned != null) return msgText('coachGive', [assigned[1], assigned[2]]);
    final bid = RegExp(
      r'^(Здесь · )?(?:(6|7|8|9|10) (пики|трефы|бубны|червы|БК)|(Мизер))( без прикупа)?( втёмную)?$',
    ).firstMatch(raw);
    if (bid != null) {
      var label = bid[4] != null ? atom('Мизер') : '${bid[2]} ${atom(bid[3]!)}';
      if (bid[5] != null) label = msgText('bidNoTalon', [label]);
      if (bid[6] != null) label = msgText('bidBlind', [label]);
      return bid[1] == null ? label : msgText('bidHold', [label]);
    }
    final special = RegExp(r'^(Рука №|Уйти без )(\d{1,2})$').firstMatch(raw);
    if (special != null) return msgText(special[1] == 'Рука №' ? 'inspect' : 'escape', [special[2]]);
    final key = _canonical[raw];
    return key == null || raw.contains('{') ? null : msgText(key);
  }
  final single = action(text);
  if (single != null) return single;
  final pair = RegExp('^($card), ($card)\$').firstMatch(text);
  if (pair != null) return '${action(pair[1]!)}, ${action(pair[2]!)}';
  final stage = RegExp(r'^Взятка (\d{1,2})$').firstMatch(text);
  if (stage != null) return msgText('coachStage', [stage[1]]);
  final trick = RegExp(r'^Взятка (\d{1,2}) · (.{1,120})$').firstMatch(text);
  if (trick != null) {
    final plays = <String>[];
    final entry = RegExp('^(№[1-6]|Болван|Прикуп) ($card)\$');
    for (final item in trick[2]!.split(', ')) {
      final hit = entry.firstMatch(item);
      if (hit == null) return text;
      final seat = hit[1]!;
      plays.add('${seat.startsWith('№') ? seat : atom(seat)} ${action(hit[2]!)}');
    }
    return msgText('coachTrick', [trick[1], plays.join(', ')]);
  }
  // bot.rs can append one comparison or two separate forecasts to a cue.
  if (!text.endsWith('.') || text.length > 960) return text;
  final parts = text.split(RegExp(
    r' (?=Во всех \d+ пробах |По числу взяток ход |Заказ «|Обе карты одной масти\. |Остаток в масти после сноса )',
  ));
  if (parts.length > 3) return text;
  const patterns = {
    'coachOnly':'a', 'coachLook':'', 'coachPass':'', 'coachConcede':'', 'coachMisere':'',
    'coachBidSuit':'ann', 'coachBidPlain':'an', 'coachDiscardLow':'c',
    'coachDiscardVoid':'c', 'coachDiscardTry':'c', 'coachAvoid':'c',
    'coachCatch':'c', 'coachOver':'cc', 'coachPartner':'c', 'coachUnder':'cc',
    'coachTrump':'c', 'coachLead':'cn', 'coachDefense':'an', 'coachAlternative':'a',
    'coachSame':'ncc', 'coachTrials':'ccnnnn', 'coachMade':'ann',
    'coachKeep':'c', 'coachLeft':'cncn',
  };
  String? cue(String value) {
    for (final entry in patterns.entries) {
      final source = ru[entry.key]!;
      final literals = source.split(_field);
      if (!value.startsWith(literals.first) || !value.endsWith(literals.last)) continue;
      final pattern = StringBuffer('^')..write(RegExp.escape(literals.first));
      for (final (i, kind) in entry.value.split('').indexed) {
        pattern.write(switch (kind) {
          'c' => '($card)',
          'n' => r'(\d{1,3})',
          _ => r'([^«»\r\n]{1,70})',
        });
        pattern.write(RegExp.escape(literals[i+1]));
      }
      final match = RegExp((pattern..write(r'$')).toString()).firstMatch(value);
      if (match == null) continue;
      final args = <String>[];
      for (final (i, kind) in entry.value.split('').indexed) {
        final field = match[i+1]!;
        final formatted = kind == 'n' ? field : action(field);
        if (formatted == null) return null;
        args.add(formatted);
      }
      return msgText(entry.key, args);
    }
    return null;
  }
  final translated = parts.map(cue).toList();
  if (!translated.contains(null)) return translated.join(' ');

  return text;
}

String cardMark(String value) => value.isEmpty ? value : gameTerm(value[0]) + value.substring(1);

String displayDecimal(String formatted) =>
    formatted.replaceFirst('.', msgText('decimalMark'));

String actionLabel(String raw) {
  if (displayLanguage == 'ru') return raw;
  for (final tag in const ['Пас','Здесь','Мизер','Вист','Полвиста','В светлую','Втёмную','Распасы','Взят','Отказ']) {
    if (gameTerm(tag).toLowerCase() == raw.toLowerCase()) return tag;
  }
  return raw;
}
