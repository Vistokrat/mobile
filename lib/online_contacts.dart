part of 'online.dart';

String _presenceText(String? status) => msgText(switch (status) {
  'online' => 'presenceOnline',
  'offline' => 'presenceOffline',
  'recent' => 'presenceRecent',
  'hour' => 'presenceHour',
  'day' => 'presenceDay',
  _ => 'presencePrivate',
});

String _socialProblem(OnlineError error) => switch (error.code) {
  'invalid_peer' => msgText('friendsBadID'),
  'contact_unavailable' => msgText('friendsUnavailable'),
  'no_request' || 'contact_changed' => msgText('friendsChanged'),
  'server_incompatible' || 'feature_mismatch' => msgText('friendsVersion'),
  'social_limit' || 'chat_limit' => msgText('friendsRate'),
  'chat_inbox_full' => msgText('chatFull'),
  'chat_unavailable' => msgText('chatRevoked'),
  'bad_message' => msgText('chatPlain'),
  'message_conflict' => msgText('chatRefused'),
  'connection' => msgText('chatUnavailable'),
  'certificate' || 'invalid_profile' || 'profile_missing' || 'storage'
    || 'update_required' || 'engine_incompatible' => gameTerm(error.message),
  _ => msgText('friendsErrors'),
};

/// Lives only on online routes. One instance for a room, its profile and
/// its subpages. A local profile switch cannot reuse a previous user's list.
class _Contacts extends ChangeNotifier with WidgetsBindingObserver {
  _Contacts(this.player) {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    active = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
  }

  final OnlinePlayer player;
  FriendBook? book;
  OnlineError? error;
  String? myId;
  Timer? _timer;
  bool active = true;
  bool changing = false;
  bool _closed = false;
  int _revision = 0;
  bool _loading = false;
  bool _advertised = false;
  Object? _heartbeat;

  void start(PlayerSummary? owner) {
    if (_closed || owner == null || !validPublicId(owner.id) || myId != null) return;
    myId = owner.id;
    if (active) unawaited(refresh());
  }

  Future<void> _pulse(bool online) async {
    if (online && _heartbeat != null) return;
    final ticket = Object();
    _heartbeat = online ? ticket : null;
    _advertised = online;
    try {
      await player.pulse(online, stillActive: () =>
          !_closed && active && _heartbeat == ticket && book?.visible == true);
    } on OnlineError catch (fault) {
      // The server expires missing heartbeats. Never interrupt a move to
      // report a presence failure, and never retry in the background.
      if (!_closed && active && online && _heartbeat == ticket) {
        error = fault;
        notifyListeners();
      }
    } finally {
      if (_heartbeat == ticket) _heartbeat = null;
    }
  }

  Future<bool> refresh({String action = 'list', String? peer}) async {
    final write = action != 'list';
    if (_closed || !active || myId == null || changing ||
        (_loading && !write)) {
      return false;
    }
    _timer?.cancel();
    final revision = ++_revision;
    _loading = true;
    changing = write;
    if (write) notifyListeners();
    try {
      final result = await player.friends(action:action, peer:peer);
      if (_closed || !active || _revision != revision) return false;
      if (result.find(myId!) != null) throw const OnlineError('invalid_response');
      book = result;
      error = null;
      if (result.visible) {
        unawaited(_pulse(true));
      } else {
        _heartbeat = null;
        _advertised = false;
      }
      return true;
    } on OnlineError catch (fault) {
      if (_closed || !active || _revision != revision) return false;
      error = fault;
      // Do not display stale contacts after an ambiguous relationship change.
      if (!write || fault.transient ||
          const {'contact_changed','no_request','invalid_response',
            'invalid_profile','profile_missing','invalid_session','unavailable'}
              .contains(fault.code)) {
        book = null;
      }
      return false;
    } finally {
      if (!_closed && _revision == revision) {
        changing = false;
        _loading = false;
        if (active && error?.code != 'server_incompatible' &&
            error?.code != 'feature_mismatch' &&
            error?.code != 'profile_missing') {
          _timer = Timer(const Duration(seconds: 12), refresh);
        }
        notifyListeners();
      }
    }
  }

  void _stop() {
    ++_revision;
    _timer?.cancel();
    changing = _loading = false;
    if (_advertised) unawaited(_pulse(false));
    book = null;
    error = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == active || _closed) return;
    active = resumed;
    if (!active) {
      _stop();
    } else {
      unawaited(refresh());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closed = true;
    _stop();
    super.dispose();
  }
}

Future<void> _showFriends(BuildContext context, _Contacts contacts,
    {PlayerSummary? target}) async {
  if (contacts.myId == null) return;
  await Navigator.push<void>(context, MaterialPageRoute(
      builder: (_) => _FriendsPage(contacts, target:target)));
}

class _FriendsButton extends StatelessWidget {
  const _FriendsButton(this.contacts);
  final _Contacts contacts;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: contacts,
    builder: (context, _) => OutlinedButton(
      key: const Key('friends-open'),
      onPressed: () => _showFriends(context, contacts),
      child: Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        const Icon(Icons.people_alt_outlined,color:brass),
        const SizedBox(width:10),
        Flexible(child:Text(msgText('friendsTitle'))),
        if (contacts.book?.hasNews == true) ...[
          const SizedBox(width:10),
          Icon(Icons.circle,size:10,color:brass,semanticLabel:msgText('friendsNotice')),
        ],
      ]),
    ),
  );
}
