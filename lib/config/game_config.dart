import '../l10n/catalog.dart';
import 'dart:convert';
import '../engine_types.dart';

const gameConfigVersion = 1;

Map<String,String> get ruleOptions =><String,String>{
  'stalingrad':msgText('game_config_001'),
  'whist_ten':msgText('game_config_002'),
  'half':msgText('game_config_003'),
  'gentle':msgText('game_config_004'),
  'return_half':msgText('game_config_005'),
  'second_responsible':msgText('game_config_006'),
  'open_lead':msgText('game_config_007'),
  'kitty_bonus':msgText('game_config_008'),
  'reject_kitty':msgText('game_config_009'),
  'no_kitty_misere':msgText('game_config_010'),
  'shared_misere':msgText('game_config_011'),
  'blind':msgText('game_config_012'),
  'repeat_pass':msgText('game_config_013'),
  'exit_on_loss':msgText('game_config_014'),
  'reveal_pass':msgText('game_config_015'),
  'dealer_zero':msgText('game_config_016'),
  'penalties':msgText('game_config_017'),
};

List<String> get botLevels =>[msgText('game_config_018'),msgText('game_config_019'),msgText('game_config_020'),msgText('game_config_021')];

enum ConfigMode {
  local('Новая игра'), live('Игра вживую'), nearby('Играть рядом');
  final String _source;
  String get label => gameTerm(_source);
  const ConfigMode(this._source);
}

const maxConfigBytes = 8192;
const maxConfigs = 32;
const maxLibraryBytes = 131072;

bool validConfigName(String name) =>
    name == name.trim() && name.isNotEmpty && name.length <= 40 &&
    RegExp(r'^[\p{L}\p{N} ·№_(),.!+–-]+$', unicode: true).hasMatch(name);

void _require(bool condition) {
  if (!condition) throw FormatException(msgText('game_config_023'));
}

// The only container allowed inside this object is a flat list. Check the
// nesting before jsonDecode, which would otherwise collapse duplicate keys.
Data _readObject(String text) {
  _require(text.length <= maxConfigBytes && utf8.encode(text).length <= maxConfigBytes);
  final keys = <String>{};
  var object = false, array = false, start = -1;
  String? previous;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (start >= 0) {
      if (c == r'\') {
        i++;
      } else if (c == '"') {
        previous = text.substring(start, i + 1);
        start = -1;
      }
    } else if (c == '"') {
      start = i;
    } else if (c == '{') {
      _require(!object && !array);
      object = true;
    } else if (c == '}') {
      _require(object && !array);
      object = false;
    } else if (c == '[') {
      _require(object && !array);
      array = true;
    } else if (c == ']') {
      _require(array);
      array = false;
    } else if (c == ':') {
      _require(object && !array && previous != null);
      final key = jsonDecode(previous!);
      _require(key is String && keys.add(key));
      previous = null;
    }
  }
  _require(!object && !array && start == -1);
  final map = jsonDecode(text);
  _require(map is Data && keys.length == map.length);
  return map as Data;
}

bool editableRule(String name, String profile, ConfigMode mode) =>
    ruleOptions.containsKey(name) &&
    !(name == 'penalties' && mode != ConfigMode.live) &&
    !(name == 'whist_ten' && profile == 'gdansk') &&
    !(name == 'reveal_pass' && profile == 'rostov');

/// A portable table setup contains no engine metadata or identity fields.
/// The engine's current preset supplies every non-editable rule.
class GameConfig {
  final ConfigMode mode;
  final int humans, dealer;
  final bool noDummy, timed, peek;
  final List<int> bots;
  final Data rules;
  int get count => humans + bots.length;
  String get profile => rules['profile'] as String;
  String get title => profiles[profile]!;
  bool get club => const {'gdansk','nk'}.contains(profile);
  String get summary => [title, msgText('game_config_024', [count]), if (!club) msgText('game_config_025', [rules['target']])].join('   ');

  GameConfig._(this.mode, this.humans, this.dealer, this.noDummy,
      this.timed, this.peek, this.bots, this.rules);

  static Data _fields(ConfigMode mode, int humans, int dealer, bool noDummy,
      bool timed, bool peek, List<int> bots, Data rules) => {
        'format':'vistokrat.setup','version':gameConfigVersion,'mode':mode.name,
        'humans':humans,'dealer':dealer + 1,'bots':bots,
        'timer':timed,'peek':peek,'no_dummy':noDummy,
        'profile':rules['profile'],'target':rules['target'],
        'hard':rules['hard'] ?? false,
        'progress':rules['progress'],'starts':rules['starts'],
        'zero':rules['zero'],'escape':rules['escape'],
        'enabled':[for (final k in ruleOptions.keys)
          if (editableRule(k, rules['profile'], mode) && rules[k] == true) k],
      };

  factory GameConfig.capture({required ConfigMode mode, required List presets,
    required int humans, required int dealer, required bool noDummy,
    required bool timed, required bool peek, required List<int> bots,
    required Data rules}) => GameConfig.parse(jsonEncode(_fields(
      mode, humans, dealer, noDummy, timed, peek, bots, rules)), mode, presets);

  String encode() => jsonEncode(_fields(mode, humans, dealer, noDummy,
      timed, peek, bots, rules));

  factory GameConfig.parse(String text, ConfigMode mode, List presets) {
    final map = _readObject(text);
    const fields = {'format','version','mode','humans','dealer','bots','timer',
      'peek','no_dummy','profile','target','hard','progress','starts','zero',
      'escape','enabled'};
    _require(map.length == fields.length && fields.every(map.containsKey));
    _require(map['format'] == 'vistokrat.setup' && map['version'] is int &&
      map['version'] == gameConfigVersion && map['mode'] == mode.name);
    final profile = map['profile'];
    _require(profile is String && profiles.containsKey(profile));
    final defaults = presets.whereType<Data>().where((s)=>s['profile']==profile);
    _require(defaults.length == 1);
    final preset = defaults.single;
    final humans = map['humans'], dealer = map['dealer'];
    final bots = map['bots'];
    _require(humans is int && humans >= (mode == ConfigMode.local ? 1 : 2) && humans <= 6);
    _require(bots is List && bots.length <= 2 &&
      bots.every((b)=>b is int && b >= 0 && b <= 3));
    final levels = List<int>.unmodifiable(bots as List);
    final count = (humans as int) + levels.length;
    _require(dealer is int && dealer >= 1 && dealer <= count);
    _require(mode == ConfigMode.local && humans == 1 ? count == 3 :
      mode == ConfigMode.local && humans == 2 ? count == 2 || count == 3 :
      levels.isEmpty);
    for(final key in ['no_dummy','timer','peek','hard']){
      _require(map[key] is bool);
    }
    _require(count == 2 || !map['no_dummy']);
    _require(mode != ConfigMode.live || !map['timer']);
    _require(mode == ConfigMode.nearby || humans == 1 || !map['peek']);
    _require(profile == 'peter' || !map['hard']);
    final target = map['target'];
    _require(target is int && target >= 1 && target <= 100);
    if (profile == 'gdansk' || profile == 'nk') {
      _require(target == preset['target']);
    }
    _require(map['escape'] is int && const {0,2,3}.contains(map['escape']));
    _require(const {'pool','mountain','none'}.contains(map['zero']));
    List<int> steps(String key, int min, int max) {
      final values = map[key];
      _require(values is List && values.isNotEmpty && values.length <= 12 &&
        values.every((v)=>v is int && v >= min && v <= max));
      return List<int>.unmodifiable(values as List);
    }
    final enabled = map['enabled'];
    _require(enabled is List && enabled.length <= ruleOptions.length &&
      enabled.every((k)=>k is String && editableRule(k, profile, mode)) &&
      enabled.toSet().length == enabled.length);
    final rules = <String,dynamic>{
      ...preset,
      'target':target,'progress':steps('progress',1,100),'starts':steps('starts',6,10),
      'escape':map['escape'],'zero':map['zero'],'hard':map['hard'],
      for (final k in ruleOptions.keys) if(editableRule(k, profile, mode))
        k:enabled.contains(k),
    }..remove('no_dummy');
    return GameConfig._(mode, humans, (dealer as int)-1, map['no_dummy'],
      map['timer'],map['peek'],levels,Map<String,dynamic>.unmodifiable(rules));
  }
}
