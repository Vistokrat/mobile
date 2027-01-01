import 'dart:convert';
import 'dart:math';

import 'online_contract.dart';
import 'online_version.dart';
import 'platform/online_io.dart';

export 'online_contract.dart';
export 'online_version.dart';

typedef _Json = Map<String, dynamic>;

class OnlineApi {
  OnlineApi({this._store, OnlineTransport? transport, Future<ClientBuild> Function()? readBuild})
      : _transport = transport ?? LocalTlsTransport(readBuild: readBuild),
        _social = transport ?? LocalTlsTransport(readBuild: readBuild);
  final OnlineTransport _transport;
  // A chat timeout may reset its own socket pool, never an in-flight turn.
  final OnlineTransport _social;
  RoomCompatibility? get compatibility =>
      _transport is LocalTlsTransport ? _transport.compatibility : null;
  final OnlineStore? _store;
  String? _storageWarning;
  String? get storageWarning => _storageWarning;
  int _generation = 0;
  int _revision = 0;
  String? _bearer;
  String _room = '';
  int _seat = -1;
  int _epoch = 0;
  bool _closed = false;
  bool _writing = false;
  int? _capacity;
  int? _target;
  _Json? _pending;
  bool get hasPendingAdmission => _pending != null;

  bool get connected => _bearer != null;
  // Reachability is independent of admission. Never persist an identity or
  // a room request just to find out if a server is running.
  Future<void> checkService() async {
    final reply = await _post('status', {}, auth: false);
    _expect(reply['ok'] == true);
  }
  int get seat => _seat;
  String get code => _room;

  Future<void> restore() async {
    final store = _store;
    if (store == null || connected || _closed) return;
    final epoch = _epoch;
    try {
      final saved = await store.read();
      if (saved == null || _closed || _epoch != epoch || connected) return;
      final seat = jsonDecode(saved);
      if (seat is! _Json || seat['root'] != onlineRoot) {
        await forget();
        return;
      }
      if (seat.containsKey('pending')) {
        final attempt = seat['pending'];
        _expect(_validAttempt(attempt));
        _pending = attempt as _Json;
      } else {
        _admit(seat);
      }
    } on FormatException {
      await forget();
    } on OnlineError catch (error) {
      if (error.code == 'invalid_response') {
        await forget();
      } else {
        rethrow;
      }
    }
  }

  Future<void> _remember() async {
    final store = _store;
    if (store == null) return;
    try {
      await store.save(jsonEncode({
        'room': _room, 'seat': _seat, 'token': _bearer, 'root': onlineRoot,
      }));
      _storageWarning = null;
    } on OnlineError {
      _storageWarning = 'Место не сохранено на телефоне. Не закрывайте приложение до конца игры.';
    }
  }

  Future<_Json> _post(String route, _Json body, {bool auth = true}) async {
    final epoch = _epoch;
    final session = auth ? _bearer : null;
    if (_closed || (auth && session == null)) throw const OnlineError('invalid_session');
    bool current() => !_closed && epoch == _epoch;
    final service = const {'friends', 'messages', 'pulse'}.contains(route)
        ? _social : _transport;
    final result = await service.post(route, body, session: session, current: current);
    if (!current()) throw const OnlineError('invalid_session');
    return result;
  }

  Future<void> _write(Future<void> Function() task) async {
    if (_writing) throw const OnlineError('stale_revision');
    _writing = true;
    try {
      await task();
    } finally {
      _writing = false;
    }
  }

  Future<void> retryAdmission() => _write(() async {
    final pending = _pending;
    if (pending == null || connected) throw const OnlineError('invalid_session');
    await _enter(pending['route'], pending['args']);
  });

  // The pending request and confirmed seat share one atomic protected record.
  // Never replace an uncertain attempt with a different admission silently.
  Future<void> _enter(String route, _Json args) async {
    final epoch = _epoch;
    final pending = _pending;
    if (pending != null && (pending['route'] != route ||
        jsonEncode(pending['args']) != jsonEncode(args))) {
      throw const OnlineError('admission_pending');
    }
    if (pending == null) {
      if (_transport is LocalTlsTransport && compatibility == null) {
        await checkService();
      }
      if (_closed || _epoch != epoch) throw const OnlineError('invalid_session');
      final random = Random.secure();
      final attempt = {
        'route': route, 'args': args,
        'request': List.generate(16, (_) => random.nextInt(256)
            .toRadixString(16).padLeft(2, '0')).join(),
      };
      await _store?.save(jsonEncode({'root': onlineRoot, 'pending': attempt}));
      if (_closed || _epoch != epoch) throw const OnlineError('invalid_session');
      _pending = attempt;
    }
    late final _Json result;
    try {
      result = await _post(route, {...args, 'request': _pending!['request']}, auth: false);
    } on OnlineError catch (error) {
      // Only a definitive refusal releases the reservation. A timeout or
      // malformed reply can follow an already committed final seat.
      if (!_closed && epoch == _epoch && const {
        'unknown_room', 'full', 'expired_invite', 'bad_capacity', 'bad_target',
        'bad_bots', 'room_limit', 'invalid_profile', 'profile_missing',
        'active_room', 'queued', 'request_conflict', 'invalid_json',
      }.contains(error.code)) {
        await forget();
      }
      rethrow;
    }
    _expect(route == 'create' ? result['seat'] == 0 :
        (args['room'] == null || result['room'] == args['room']) && result['seat'] != 0);
    _admit(result);
    _capacity = args['seats'];
    _target = args['target'];
    await _remember();
  }

  Future<void> create(int seats, int target) => _write(() async {
    if (seats < 2 || seats > 6) throw const OnlineError('bad_capacity');
    if (target < 1 || target > 100) throw const OnlineError('bad_target');
    if (connected) throw const OnlineError('invalid_session');
    await _enter('create', {'seats': seats, 'target': target});
  });

  Future<void> join(String code) => _write(() async {
    if (!_code.hasMatch(code)) throw const OnlineError('unknown_room');
    if (connected) throw const OnlineError('invalid_session');
    await _enter('join', {'room': code});
  });

  Future<Map<String, dynamic>> profile(String key, {String? nick}) =>
      _post('profile', {'profileKey': key, 'nick': ?nick}, auth: false);

  // The key stays with the profile. A seat bearer must never accompany
  // a contact, presence or direct-message request.
  Future<Map<String, dynamic>> contacts(String key, String action, String? peer) =>
      _post('friends', {'profileKey':key,'action':action,'peer':?peer},auth:false);

  Future<void> presence(String key, bool active) async {
    final reply = await _post('pulse', {'profileKey':key,'active':active},auth:false);
    _expect(reply.length==1 && reply['ok']==true);
  }

  Future<Map<String, dynamic>> thread(String key,String peer,String channel,
      {String? request,String? text,String? seen}) =>
      _post('messages',{
        'profileKey':key, 'peer':peer, 'channel':channel,
        'request':?request,'text':?text,'seen':?seen,
      },auth:false);

  Future<void> resumeProfile(String key) => _write(() async {
    if (connected || hasPendingAdmission) return;
    final data = await _post('resume', {'profileKey': key}, auth: false);
    if (data['active'] == false) return;
    _admit(data);
    await _remember();
  });

  Future<void> openTable(String key, int seats, int target, List<int> bots) =>
      _write(() async {
    if (connected) throw const OnlineError('active_room');
    if (seats < 2 || seats > 6 || target < 1 || target > 100 ||
        bots.length >= seats || bots.any((v) => v < -1 || v > 3)) {
      throw const OnlineError('bad_bots');
    }
    await _enter('create', {
      'profileKey': key, 'seats': seats, 'target': target,
      if (bots.isNotEmpty) 'bots': List<int>.of(bots),
    });
  });

  Future<void> takeSeat(String key, {String? room, String? invite}) =>
      _write(() async {
    if (connected) throw const OnlineError('active_room');
    if ((room == null) == (invite == null) ||
        (room != null && !_code.hasMatch(room)) ||
        (invite != null && !_invite.hasMatch(invite))) {
      throw const OnlineError('expired_invite');
    }
    await _enter('join', {
      'profileKey': key, 'room': ?room, 'invite': ?invite,
    });
  });

  Future<String> invitation() async {
    final data = await _post('invite', {});
    final ticket = data['invite'];
    _expect(ticket is String && _invite.hasMatch(ticket));
    return ticket as String;
  }

  Future<void> revokeInvites() async {
    _expect((await _post('revoke', {}))['ok'] == true);
  }

  // The same request follows a search across timeouts and process restarts.
  // A cancellation racing admission can itself return the reserved seat.
  Future<void> search(String key, String request, int seats, bool bots,
      {bool cancel = false}) => _write(() async {
    if (connected) throw const OnlineError('active_room');
    if (hasPendingAdmission) throw const OnlineError('admission_pending');
    final data = await _post(cancel ? 'cancel' : 'match', {
      'profileKey': key, 'request': request,
      if (!cancel) ...{'seats': seats, 'bots': bots},
    }, auth: false);
    if (data['token'] == null &&
        (cancel ? data['ok'] == true : data['waiting'] == true)) {
      return;
    }
    _expect(_index(data['seat'], seats));
    _admit(data);
    _capacity = seats;
    _target = 10;
    await _remember();
  });

  void _admit(_Json data) {
    final token = data['token'];
    final room = data['room'];
    _expect(room is String && _code.hasMatch(room) && _index(data['seat'], 6) &&
        token is String && RegExp(r'^[A-Za-z0-9_-]{20,128}$').hasMatch(token));
    _seat = data['seat'] as int;
    _room = room as String;
    _bearer = token as String;
    _pending = null;
  }

  Future<Map<String, dynamic>> lobby() async {
    final data = await _post('lobby', {});
    final n = data['seats'];
    final m = data['members'];
    final goal = data['target'];
    _expect(n is int && n >= 2 && n <= 6 && m is int && m > seat && m <= n &&
        goal is int && goal >= 1 && goal <= 100 && (_capacity == null || n == _capacity) &&
        (_target == null || goal == _target) && data['room'] == code && data['seat'] == seat &&
        _names(data['names'], m));
    _expect(!data.containsKey('state'));
    final players = onlineMembers(data);
    _expect(!data.containsKey('canFill') || data['canFill'] is bool);
    if (data['canFill'] == true) {
      _expect(seat == 0 && players.players.isNotEmpty &&
          players.players.first != null && m < data['humans']);
    }
    if (data.containsKey('botNames')) {
      _expect(_names(data['botNames'], players.levels.length));
    }
    _capacity = n as int;
    _target = goal as int;
    return data;
  }

  Future<Map<String, dynamic>> view() async {
    final data = await _post('view', {});
    final state = data['state'];
    _expect(data['ok'] == true && data['rev'] is int && data['rev'] > 0 && state is _Json);
    final rev = data['rev'] as int;
    if (rev < _revision) throw const OnlineError('stale_revision');
    final members = onlineMembers(data);
    validateSeatView(state as _Json, seat, _capacity, _target, bots: members.levels.length);
    final control = data['control'];
    validateControl(control, state);
    final generation = control['generation'] as int;
    if (generation < _generation) throw const OnlineError('stale_revision');
    // Both cursors describe one fully validated reply. A rejected poll must
    // never make a correct retry appear stale.
    final view = {...state, '_control': control, '_rev': rev,
      'history': <_Json>[], 'segments': <_Json>[]};
    _revision = rev;
    _generation = generation;
    return {...data, 'state': view};
  }

  Future<void> act(int rev, String id) => _move('act', rev, {'id': id});
  Future<void> fillBots(int members) => _write(() async {
    if (seat != 0 || members < 1 || members >= (_capacity ?? 0)) {
      throw const OnlineError('cannot_fill');
    }
    final reply = await _post('fill', {'members': members});
    _expect(reply['ok'] == true);
  });
  Future<void> next(int rev) => _move('next', rev, {});

  // An acknowledgement may beat the next view or trail a newer poll.
  // Only fully validated replies can advance the room cursor.
  void _requireCurrent(int rev) {
    if (rev < _revision) throw const OnlineError('stale_revision');
  }

  Future<void> _move(String op, int rev, _Json args) => _write(() async {
    _requireCurrent(rev);
    final data = await _post(op, {'rev': rev, 'generation': _generation, ...args});
    final accepted = data['rev'];
    _expect(data['ok'] == true && accepted is int && accepted == rev + 1);
    if (accepted > _revision) _revision = accepted;
  });

  Future<void> propose(int rev, int generation, String kind, {List<int>? tricks}) => _write(() async {
    _requireCurrent(rev);
    final data = await _post('propose', {
      'rev':rev, 'generation':generation, 'kind':kind, 'tricks': ?tricks,
    });
    final accepted = data['rev'];
    _expect(data['ok'] == true && accepted is int &&
        (accepted == rev || kind == 'end' && accepted == rev + 1));
    if (accepted > _revision) _revision = accepted;
  });

  Future<void> vote(int rev, String id, bool yes) => _write(() async {
    _requireCurrent(rev);
    final data = await _post('vote', {'rev':rev, 'id':id, 'yes':yes});
    final accepted = data['rev'];
    _expect(data['ok'] == true && accepted is int &&
        (accepted == rev || yes && accepted == rev + 1));
    if (accepted > _revision) _revision = accepted;
  });

  Future<void> leave() => _write(() async {
    final data = await _post('leave', {});
    _expect(data['ok'] == true);
    await forget();
  });

  Future<void> forget() async {
    // Cancel any read already in flight, but retain the seat for a retry if
    // persistent deletion fails. Disposal alone must never delete the record.
    _epoch++;
    try {
      await _store?.save(null);
    } on OnlineError {
      throw const OnlineError('clear_failed');
    }
    _reset();
  }

  void _reset() {
    _epoch++;
    _generation = 0;
    _revision = 0;
    _storageWarning = null;
    _pending = null;
    _bearer = null;
    _room = '';
    _seat = -1;
    _capacity = null;
    _target = null;
    _transport.disconnect();
  }

  void close() {
    _closed = true;
    if (!identical(_social, _transport)) _social.disconnect();
    _reset();
  }
}

final _code = RegExp(r'^[0-9]{6}$');
final _invite = RegExp(r'^[A-Za-z0-9_-]{20,128}$');
bool _validAttempt(dynamic value) {
  if (value is! _Json || value['request'] is! String ||
      !RegExp(r'^[0-9a-f]{32}$').hasMatch(value['request'])) {
    return false;
  }
  final args = value['args'];
  if (args is! _Json) return false;
  final key = args['profileKey'];
  if (args.containsKey('profileKey') &&
      !(key is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(key))) {
    return false;
  }
  if (value['route'] == 'join') {
    final room = args['room'], invite = args['invite'];
    return args.length == (key == null ? 1 : 2) &&
        ((room is String && _code.hasMatch(room)) ||
         (key != null && invite is String && _invite.hasMatch(invite)));
  }
  final seats = args['seats'], target = args['target'], bots = args['bots'];
  return value['route'] == 'create' &&
      args.keys.every(const {'seats', 'target', 'profileKey', 'bots'}.contains) &&
      seats is int && seats >= 2 && seats <= 6 &&
      target is int && target >= 1 && target <= 100 &&
      (!args.containsKey('bots') || (key != null && bots is List &&
          bots.length < seats && bots.every((v) => v is int && v >= -1 && v <= 3)));
}

void _expect(bool ok) {
  if (!ok) throw const OnlineError('invalid_response');
}

bool _index(dynamic v, int bound) => v is int && v >= 0 && v < bound;
bool _names(dynamic v, int n) => v is List && v.length == n &&
    v.every((e) => e is String && e.isNotEmpty && e.length <= 24);
bool _ints(dynamic v, int n) => v is List && v.length == n && v.every((x) => x is int);
bool _cards(dynamic list, int limit) => list is List && list.length <= limit &&
    list.every((e) => _index(e, 32)) && list.toSet().length == list.length;

void validateControl(dynamic c, Map<String, dynamic> state) {
  final n = state['humans'] as int;
  _expect(c is _Json && c['generation'] is int && c['generation'] >= 0 &&
      c['used'] is bool && _index(c['pausedMs'], 90001) &&
      (state['closed'] != true || (c['vote'] == null && c['pausedMs'] == 0)));
  final v = c['vote'];
  if (v == null) return;
  _expect(c['pausedMs'] == 0 && v is _Json && v['id'] is String &&
      RegExp(r'^[A-Za-z0-9_-]{20,128}$').hasMatch(v['id']) &&
      const {'pause','end','round'}.contains(v['kind']) && _index(v['by'], n) &&
      _index(v['yes'], n + 1) && v['yes'] > 0 && _index(v['no'], n + 1) &&
      v['yes'] + v['no'] <= n && const {'yes','no',''}.contains(v['mine']) &&
      _index(v['leftMs'],30001) && v['leftMs'] > 0 &&
      v['needed'] == (v['kind'] == 'pause' ? n ~/ 2 + 1 : n));
  if (v['kind'] == 'round') {
    final totals = v['tricks'];
    final game = state['game'];
    _expect(game is _Json && game['phase'] == 'play' && game['actor'] == v['by'] &&
        _ints(totals,n) && (totals as List).every((x) => _index(x,11)) &&
        totals.cast<int>().reduce((a,b) => a+b) == 10);
    for (var i = 0; i < n; i++) {
      final current = game['tricks'][i] as int;
      _expect(totals[i] == current || (state['active'].contains(i) && totals[i] > current));
    }
  }
}

void validateSeatView(Map<String, dynamic> s, int seat, int? capacity, int? target, {int bots = 0}) {
  // Match the room binary's seat projection. Device-local session fields
  // (including solo_hand, peek state and journals) never belong in this view.
  _expect(s.keys.every(const {
    'seat', 'viewer', 'game', 'names', 'humans', 'mode', 'active', 'deal', 'dealer',
    'rules', 'ledger', 'balances', 'total', 'audited', 'closed', 'final_trick',
  }.contains));
  final count = s['humans'];
  _expect(count is int && count >= 1 && count <= 6 && _index(seat,count) && _index(bots,6));
  final n = (count as int) + bots;
  _expect(n >= 2 && n <= 6 && (capacity == null || n == capacity));
  final a = s['active'];
  final rules = s['rules'];
  final ledger = s['ledger'];
  _expect(s['mode'] == 'digital' && s['viewer'] is int && s['viewer'] == seat &&
      s['seat'] is int && s['seat'] == seat &&
      _index(seat, n) && _index(s['dealer'], n) && _names(s['names'], n) &&
      a is List && a.length == (n == 2 ? 2 : 3) && a.every((v) => _index(v,n)) &&
      a.toSet().length == a.length && s['deal'] is int && s['deal'] > 0 &&
      s['audited'] == true && s['closed'] is bool && rules is _Json &&
      rules['profile'] == 'sochi' && rules['target'] is int &&
      rules['target'] >= 1 && rules['target'] <= 100 && (target == null || rules['target'] == target) &&
      _ints(s['balances'], n) && _ints(s['total'], n) && ledger is _Json &&
      _ints(ledger['pool'], n) && _ints(ledger['mountain'], n) && ledger['whists'] is List &&
      ledger['whists'].length == n && (ledger['whists'] as List).every((e) => _ints(e,n)));
  _expect(s.containsKey('game'));
  final g = s['game'];
  if (g == null) return;
  // Two players can control the open dummy. In all-pass, the first two
  // tricks may include a fourth card (a suit marker at a three-seat table).
  final hands = n == 2 && rules['no_dummy'] != true ? 3 : n;
  _expect(g is _Json && s['closed'] == false && _index(g['actor'], count) && _index(g['playing'], hands) &&
      g['title'] is String && g['contract'] is String &&
      (g['declarer'] == null || _index(g['declarer'], n)) &&
      (g['last_winner'] == null || _index(g['last_winner'], hands)) &&
      (g['trump'] == null || _index(g['trump'], 4)) &&
      (g['lead'] == null || _index(g['lead'], 4)) &&
      g['bids'] is List && (g['bids'] as List).every((bid) =>
          bid is _Json && _index(bid['seat'], n) && bid['label'] is String) &&
      g['whist'] is List && (g['whist'] as List).every((seat) => _index(seat, n)) &&
      _cards(g['hand'],12) && _cards(g['kitty'],2) &&
      _ints(g['tricks'], n) && (g['tricks'] as List).every((v) => _index(v, 11)) &&
      g['actions'] is List && (g['actions'] as List).length <= 64 &&
      (g['actor'] == seat || g['actions'].isEmpty == true) &&
      g.keys.every(const {
        'phase', 'title', 'actor', 'playing', 'actions', 'hand', 'tricks', 'table',
        'last', 'last_winner', 'open', 'kitty', 'trump', 'contract', 'declarer',
        'bids', 'whist', 'lead', 'proposed',
      }.contains) &&
      (g['phase'] != 'bid' || g['kitty'].isEmpty == true) &&
      const {'bid','kitty','discard','order','ten','whist','half','dealer','style',
        'invite','share','play','claim','vote'}.contains(g['phase']));
  // Online rooms use the standard Sochi auction. Only active seats get
  // cards there. A controlling player may see another hand later in play.
  final active = (a as List).contains(seat);
  if (g['phase'] == 'bid') {
    _expect(a.contains(g['actor']) && g['hand'].length == (active ? 10 : 0));
  }
  if ((!active && g['actor'] != seat) ||
      g['phase'] == 'claim' || g['phase'] == 'vote') {
    _expect(g['hand'].isEmpty == true);
  }
  final offered = <String>{};
  for (final action in g['actions']) {
    _expect(action is _Json && action['id'] is String && action['label'] is String &&
        offered.add(action['id']));
    if (action.containsKey('card') || action['id'].startsWith('card:')) {
      _expect((g['phase'] == 'play' || g['phase'] == 'discard') &&
          _index(action['card'], 32) && action['id'] == 'card:${action['card']}' &&
          g['hand'].contains(action['card']) == true);
    }
  }
  for (final key in ['table','last']) {
    final row = g[key];
    final indicator = n >= 3 && g['contract'] == 'Распасы';
    final seen = <int>{};
    _expect(row is List && row.length <= (indicator ? 4 : 3) &&
        row.every((p) => p is _Json && _index(p['card'],32) &&
            seen.add(p['card']) &&
            (_index(p['seat'],hands) ||
             (indicator && n == 3 && identical(p, row.first) &&
                 p['seat'] is int && p['seat'] == n))));
  }
  final open = g['open'];
  final visible = <int>{};
  _expect(open is List && open.length <= 2 &&
      (open.isEmpty || g['phase'] == 'play' && g['declarer'] != null && g['contract'] != 'Распасы') &&
      open.every((p) => p is _Json && _index(p['seat'],hands) &&
          (a.contains(p['seat']) || n == 2 && p['seat'] == 2) &&
          p['seat'] != g['declarer'] && visible.add(p['seat']) && _cards(p['cards'],10)));
}
