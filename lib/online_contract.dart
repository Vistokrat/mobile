const onlineRoot = String.fromEnvironment('PREF_ONLINE_ROOT');
const onlineEnabled = onlineRoot != '';

class OnlineError implements Exception {
  const OnlineError(this.code);
  final String code;

  bool get transient => const {
    'connection', 'engine_unavailable', 'view_unavailable', 'refresh_view',
    'waiting', 'stale_revision',
  }.contains(code);

  String get message => switch (code) {
    'update_required' => 'Обновите Vistokrat, чтобы играть онлайн.',
    'protocol_mismatch' => 'Версии сетевой игры не совпадают. Проверьте обновления приложения и сервера.',
    'rules_mismatch' => 'В этой комнате другая версия правил. Выберите другой стол или обновите игру.',
    'engine_incompatible' => 'Эта версия игры не подходит для стола. Обновите Vistokrat.',
    'build_unavailable' => 'Не удалось проверить версию игры. Перезапустите приложение.',
    'server_incompatible' => 'Эта версия сервера не подходит для игры. Обратитесь к ведущему.',
    'feature_mismatch' => 'Для этой функции нужна совместимая версия сервера.',
    'connection' => 'Нет связи со столом. Проверьте подключение.',
    'certificate' => 'Не удалось подтвердить сервер. Проверьте сборку игры.',
    'storage' => 'Телефону не удалось открыть сохранённое место за столом.',
    'clear_failed' => 'Не удалось удалить сохранённое место. Повторите выход.',
    'vote_cooldown' => 'Дайте столу сыграть ход или подождите 30 секунд.',
    'invalid_session' => 'Место больше недоступно. Войдите в другую комнату.',
    'unknown_room' => 'Комната не найдена. Проверьте код.',
    'lobby_changed' => 'К столу присоединился игрок. Проверьте состав.',
    'cannot_fill' => 'Заполнить свободные места может только ведущий.',
    'profile_missing' => 'Создайте игровой профиль для входа.',
    'invalid_profile' => 'Не удалось подтвердить профиль на этом устройстве.',
    'invalid_nick' => 'Введите ник до 16 знаков с буквами или цифрами.',
    'expired_invite' => 'Приглашение больше не действует. Попросите новую ссылку.',
    'bad_bots' => 'Оставьте за столом хотя бы одно место для человека.',
    'invite_limit' => 'Для всех свободных мест уже есть ссылки. Отзовите их, чтобы создать новые.',
    'active_room' => 'У вас уже есть место за столом. Сначала завершите партию.',
    'admission_pending' => 'Сначала повторите или отмените незавершённый вход.',
    'queued' => 'Идёт поиск. Вернитесь в «Быструю игру».',
    'unavailable' => 'Сервер временно недоступен. Попробуйте ещё раз.',
    'full' => 'Все места за столом заняты.',
    'room_limit' => 'Свободных столов пока нет.',
    'waiting' => 'Ждём остальных игроков.',
    'cannot_leave' => 'Игра уже началась. Обновите стол.',
    'cannot_deal' => 'Следующую сдачу начинает ведущий.',
    'wrong_turn' => 'Сейчас ход другого игрока.',
    'illegal_action' => 'Этот ход недоступен.',
    'stale_revision' || 'refresh_view' => 'Ход уже учтён или стол изменился.',
    'bad_target' => 'Проверьте размер пули.',
    'bad_capacity' => 'За столом могут играть от 2 до 6 человек.',
    'paused' => 'Игра на паузе. Дождитесь продолжения.',
    'voting' => 'Сначала завершите голосование.',
    'pause_used' => 'Вы уже использовали паузу в этой партии.',
    'vote_expired' => 'Голосование уже завершилось.',
    'already_voted' => 'Ваш голос уже учтён.',
    'bad_split' => 'Проверьте распределение оставшихся взяток.',
    'bad_vote' => 'Этот вариант сейчас недоступен.',
    'engine_unavailable' || 'view_unavailable' => 'Обновляем стол…',
    _ => 'Не удалось прочитать ответ стола. Проверьте версию игры.',
  };
}

// The VM test client is stateless. Only Android supplies a protected store.
abstract interface class OnlineStore {
  Future<String?> read();
  Future<void> save(String? value);
}

/// A transport instance belongs to a single online session.
abstract interface class OnlineTransport {
  Future<Map<String, dynamic>> post(
    String route,
    Map<String, dynamic> body, {
    required String? session,
    required bool Function() current,
  });

  void disconnect();
}

final _nick = RegExp(r'^[A-Za-zА-Яа-яЁё0-9._ -]{1,16}$');
final _identifier = RegExp(r'^[A-Za-z0-9_-]{6,24}$');
bool validNickname(String s) => _nick.hasMatch(s) && s == s.trim() &&
    RegExp(r'[A-Za-zА-Яа-яЁё0-9]').hasMatch(s);

final class PlayerSummary {
  PlayerSummary._(this.id, this.nick, this.ranked, this.practice, this.friendly);
  final String id, nick;
  final PlayerResults ranked, practice, friendly;

  factory PlayerSummary.parse(dynamic source) {
    if (source is! Map<String, dynamic>) throw const OnlineError('invalid_response');
    final id = source['id'], name = source['nick'];
    if (id is! String || !_identifier.hasMatch(id) || name is! String ||
        !validNickname(name)) {
      throw const OnlineError('invalid_response');
    }
    PlayerResults group(String kind, String games, String won) {
      final points = source[kind], played = source[games], wins = source[won];
      if (points is! int || points < 100 || points > 3000 ||
          played is! int || played < 0 || wins is! int || wins < 0 || wins > played) {
        throw const OnlineError('invalid_response');
      }
      return PlayerResults(points, played, wins);
    }
    return PlayerSummary._(id, name,
        group('rating','played','wins'),
        group('practice','botPlayed','botWins'),
        group('friendly','friendPlayed','friendWins'));
  }
}

final class PlayerResults {
  const PlayerResults(this.points, this.played, this.wins);
  final int points, played, wins;
}

/// Use the validated seat view for a full table. Only a lobby can be partial.
({List<PlayerSummary?> players, List<int> levels, bool rated}) onlineMembers(
    Map<String, dynamic> reply) {
  if (!reply.containsKey('players') && !reply.containsKey('levels') &&
      !reply.containsKey('rated')) {
    return (players: const [], levels: const [], rated: false);
  }
  final state = reply['state'];
  final names = state is Map<String, dynamic> ? state['names'] : null;
  final length = state == null ? reply['members'] : names is List ? names.length : null;
  final seats = state == null ? reply['seats'] : length;
  final humans = state is Map<String, dynamic> ? state['humans'] : reply['humans'];
  final raw = reply['players'], levels = reply['levels'];
  if (seats is! int || seats < 2 || seats > 6 ||
      length is! int || length < 1 || length > seats ||
      raw is! List || raw.length != length || levels is! List ||
      humans is! int || humans < 1 || humans + levels.length != seats ||
      !levels.every((v) => v is int && v >= 0 && v <= 3) ||
      (reply.containsKey('rated') && reply['rated'] is! bool)) {
    throw const OnlineError('invalid_response');
  }
  return (
    players: [for (final p in raw) p == null ? null : PlayerSummary.parse(p)],
    levels: List<int>.from(levels),
    rated: reply['rated'] == true,
  );
}
