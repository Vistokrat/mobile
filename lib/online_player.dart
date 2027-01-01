import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'online_api.dart';
import 'social.dart';

export 'online_contract.dart' show PlayerSummary, PlayerResults, validNickname;

typedef _Map = Map<String, dynamic>;

String _randomId(int bytes) {
  final rng = Random.secure();
  return List.generate(bytes, (_) => rng.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
}

/// One identity per local profile. A queue reservation survives process death,
/// independently of the already encrypted seat used to rejoin a live table.
class OnlinePlayer {
  OnlinePlayer(this.api, this._store);
  final OnlineApi api;
  final OnlineStore _store;
  PlayerSummary? summary;
  String? _key;
  _Map? _queue;
  Future<void>? _ready;
  Future<void>? _cancellation;
  Future<void>? _checkpoint;

  bool get searching => _queue != null;
  bool get cancelPending => _queue?['cancelling'] == true;
  bool get allowBots => _queue?['bots'] == true;
  int get capacity => _queue?['seats'] ?? 3;

  Future<void> restore() async {
    final work = _ready ??= _read();
    try {
      await work;
    } catch (_) {
      if (_ready == work) _ready = null;
      rethrow;
    }
  }

  Future<void> _read() async {
    final text = await _store.read();
    if (text == null) return;
    try {
      final value = jsonDecode(text);
      if (value is _Map && value['key'] is String &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(value['key'])) {
        final q = value['search'];
        if (q != null && !(q is _Map && q['request'] is String &&
            RegExp(r'^[0-9a-f]{32}$').hasMatch(q['request']) &&
            q['seats'] is int && q['seats'] >= 2 && q['seats'] <= 6 &&
            q['bots'] is bool &&
            (!q.containsKey('inFlight') || q['inFlight'] is bool) &&
            (!q.containsKey('cancelling') || q['cancelling'] is bool))) {
          throw const OnlineError('storage');
        }
        _key = value['key'];
        // The process may have stopped between assignment and saving the
        // seat. Only reconcile the old request after an ambiguous response.
        _queue = q?['inFlight'] == true ? {...(q as _Map), 'cancelling':true} : q;
        return;
      }
    } on FormatException {
      throw const OnlineError('storage');
    }
    throw const OnlineError('storage');
  }

  Future<void> _persist(String key, _Map? q) async {
    await _store.save(jsonEncode({'key':key, 'search':?q}));
    _key = key;
    _queue = q;
  }

  Future<PlayerSummary?> refresh({String? nick, bool guest = false}) async {
    await restore();
    if (nick != null && !validNickname(nick)) throw const OnlineError('invalid_nick');
    if (_key == null && nick == null && !guest) return null;
    if (_key == null) await _persist(_randomId(32), null);
    try {
      return summary = PlayerSummary.parse(await api.profile(_key!, nick:nick));
    } on OnlineError catch (e) {
      if (e.code != 'profile_missing' || nick != null) rethrow;
      summary = null;
      if (!guest) return null;
      final generated = 'Гость ${1000 + Random.secure().nextInt(9000)}';
      return summary = PlayerSummary.parse(await api.profile(_key!, nick:generated));
    }
  }

  Future<String> _existingProfile() async {
    await restore();
    return _key ?? (throw const OnlineError('profile_missing'));
  }

  Future<FriendBook> friends({String action='list',String? peer}) async {
    if(const {'list','show','hide'}.contains(action)){
      if(peer!=null) throw const OnlineError('invalid_peer');
    }else if(!const {'request','accept','decline','cancel','block','unblock','remove'}.contains(action) ||
        peer==null || !validPublicId(peer) || peer==summary?.id){
      throw const OnlineError('invalid_peer');
    }
    return FriendBook.parse(await api.contacts(await _existingProfile(),action,peer));
  }

  Future<void> _pulseQueue = Future<void>.value();

  // Keep the order across navigation and activity transitions. In particular
  // an older "online" response may never be applied after a completed leave.
  Future<void> pulse(bool active, {bool Function()? stillActive}) async {
    final previous = _pulseQueue;
    final barrier = Completer<void>();
    _pulseQueue = barrier.future;
    try {
      await previous;
      final key = await _existingProfile();
      if (active && stillActive?.call() == false) return;
      await api.presence(key, active);
    } finally {
      barrier.complete();
    }
  }

  Future<ChatPage> messages(FriendContact person,{ChatDraft? draft,String? seen}) async {
    final channel=person.channel;
    if(channel==null||!person.mutual||draft!=null&&seen!=null){
      throw const OnlineError('chat_unavailable');
    }
    final reply=await api.thread(await _existingProfile(),person.id,channel,
        request:draft?.request,text:draft?.text,seen:seen);
    return ChatPage.parse(reply,channel,sent:draft?.text);
  }

  Future<void> recover() async {
    await restore();
    if (_key == null || api.connected || searching) return;
    try {
      await api.resumeProfile(_key!);
    } on OnlineError catch (e) {
      if (e.code != 'profile_missing') rethrow;
      summary = null;
    }
  }

  Future<void> _ensurePlayer() async {
    await restore();
    if (api.connected) throw const OnlineError('active_room');
    if (searching) throw const OnlineError('queued');
    if (summary == null) await refresh(guest:true);
  }

  Future<void> create(int seats, int target, List<int> bots) async {
    await _ensurePlayer();
    await api.openTable(_key!, seats, target, bots);
  }

  Future<void> join({String? room, String? invite}) async {
    await _ensurePlayer();
    await api.takeSeat(_key!, room:room, invite:invite);
  }

  Future<void> start(int seats, bool bots) async {
    if (api.hasPendingAdmission) throw const OnlineError('admission_pending');
    await _ensurePlayer();
    await _persist(_key!, {'request': _randomId(16),'seats':seats,'bots':bots});
  }

  // Persist the tap even while a match request is waiting for its reply.
  // A concurrent admission must finish writing the seat before clearing it.
  Future<void> requestCancellation() async {
    if (_checkpoint != null) await _checkpoint;
    if (!searching || cancelPending || api.connected) return;
    final write = _cancellation ??=
        _persist(_key!, {..._queue!, 'cancelling': true});
    try {
      await write;
    } finally {
      if (_cancellation == write) _cancellation = null;
    }
  }

  Future<void> _markInFlight(bool active) async {
    if (_cancellation != null || cancelPending || !searching ||
        (_queue!['inFlight'] == true) == active) {
      return;
    }
    final write = _checkpoint = _persist(_key!, {..._queue!, 'inFlight':active});
    try {
      await write;
    } finally {
      if (_checkpoint == write) _checkpoint = null;
    }
  }

  Future<void> poll({bool cancel = false}) async {
    if (!searching) return;
    if (cancel) await requestCancellation();
    if (!searching) return;
    cancel = cancel || cancelPending;
    if (!api.connected) {
      try {
        if (!cancel) await _markInFlight(true);
        await api.search(_key!, _queue!['request'], capacity, allowBots, cancel:cancel);
        if (!api.connected && !cancel) await _markInFlight(false);
      } on OnlineError catch (e) {
        if (const {'cancelled','invalid_profile','profile_missing','search_expired','request_conflict','invalid_session'}.contains(e.code)) {
          await clearFinishedSearch();
        }
        rethrow;
      }
    }
    if (api.connected && api.storageWarning != null) {
      // The server already assigned this request. A retry of /cancel can
      // recover that exact seat, but cannot enrol us after the room expires.
      await _cancellation;
      if (searching && !cancelPending) {
        await _persist(_key!, {..._queue!, 'cancelling': true});
      }
    } else if (api.connected || cancel) {
      await clearFinishedSearch();
    }
  }

  Future<void> clearFinishedSearch() async {
    await _cancellation;
    if (searching) await _persist(_key!, null);
  }
}
