part of 'nearby.dart';

/// A vote belongs to one table revision. Only the authenticated radio link
/// supplies the seat. A decline or a disconnect invalidates the proposal.
class ClubBallot {
  String? _id;
  int? _revision;
  String? _room;
  final _yes = <int>{};
  bool get active => _id != null;

  void open(String id, String room, int revision) {
    if (active || !RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
      throw const FormatException();
    }
    _id = id;
    _room = room;
    _revision = revision;
    _yes.add(0);
  }

  void clear() {
    _id = null;
    _yes.clear();
    _revision = null;
    _room = null;
  }

  Data frame(String type) => {
    'type': type, 'ballot': _id, 'room': _room, 'rev': _revision,
  };

  bool matches(Data f) => active && f['rev'] is int && f['rev'] == _revision &&
      f['room'] == _room && f['ballot'] == _id;

  bool? register(Data frame, int seat, Set<int> roster) {
    if (!matches(frame) || frame.length != 5 || frame['type'] != 'end_vote' ||
        frame['yes'] is! bool || !roster.contains(seat) || _yes.contains(seat)) {
      return null;
    }
    if (!frame['yes']) return false;
    _yes.add(seat);
    return _yes.containsAll(roster) ? true : null;
  }
}

extension _ClubCompletion on _NearbyState {
  bool get _canEnd => state != null && state!['game'] == null &&
      state!['closed'] == false && (state!['history'] as List).isNotEmpty &&
      const {'nk','gdansk'}.contains(_rules['profile']);

  void _broadcastEnd(String kind) {
    final message = _endVote.frame(kind);
    for (final peer in joined.where(seats.containsKey)) {
      unawaited(send(peer, message));
    }
  }

  void _proposeEnd() {
    if (!host || !_canEnd || paused || working || _endVote.active || needsPublish) return;
    _endVote.open(uniqueId(), room!, revision);
    _broadcastEnd('end_proposal');
    refresh();
  }

  void _cancelEnd() {
    if (!_endVote.active || working) return;
    _broadcastEnd('end_cancel');
    _endVote.clear();
    refresh();
  }

  Future<void> _guestVote(Data frame, int seat) async {
    final roster = {0, ...seats.values};
    if (roster.length != _count) return;
    final result = _endVote.register(frame, seat, roster);
    if (result == null) {
      if (_endVote.matches(frame) && _endVote._yes.contains(seat)) {
        final peer=seats.keys.firstWhere((id)=>seats[id]==seat);
        await send(peer,_endVote.frame('end_ack'));
      }
      return;
    }
    if (!result) {
      _cancelEnd();
      return;
    }
    _finalBallot = _endVote._id;
    final before = revision;
    _endVote.clear();
    await apply({
      'op':'close',
      'close_agreement':{
        'deals':(state!['history'] as List).length,
        'seats':roster.toList()..sort(),
      },
    });
    if (mounted && revision == before) {
      for (final peer in joined.where(seats.containsKey)) {
        unawaited(send(peer, {'type':'end_cancel','room':room,'rev':revision,'ballot':_finalBallot}));
      }
      _finalBallot = null;
    }
  }

  void _receiveProposal(Data frame) {
    if (!connected || !_canEnd || frame['room'] != room || frame['rev'] is! int ||
        frame['rev'] != revision || frame.length != 4 || frame['ballot'] is! String) {
      return;
    }
    if (frame['type'] == 'end_ack') {
      if (_endVote.matches(frame) && _acceptedEnd != null) timeout?.cancel();
    } else if (frame['type'] == 'end_cancel') {
      if (_endVote.matches(frame)) {
        timeout?.cancel();
        _endVote.clear();
        _acceptedEnd = null;
      }
    } else if (!_endVote.active) {
      _acceptedEnd = null;
      _endVote.open(frame['ballot'], room!, revision);
    }
  }

  void _submitVote(bool yes) {
    if (host || !_endVote.active || !connected || _remoteHold ||
        _endVote._yes.contains(_place) || working || !_canEnd) {
      return;
    }
    final vote = {..._endVote.frame('end_vote'), 'yes':yes};
    if (yes) _acceptedEnd = _endVote._id;
    _endVote._yes.add(_place);
    final link = _guestLink;
    timeout?.cancel();
    timeout = Timer(const Duration(seconds:15),(){
      if (!mounted || link != _guestLink || !_endVote.matches(vote)) return;
      _revokeGuestLink();
      unawaited(command('drop',{'peer':server}));
      problem(msgText('nearby_025'));
    });
    unawaited(send(server!, vote));
    refresh();
  }

  // A correct ledger alone cannot prove that this phone accepted a close.
  void _checkClosure(Data frame, Data view) {
    if (state?['closed'] == true &&
        (frame['rev'] != revision || view['closed'] != true ||
            view['deal'] != state!['deal'] || view['game'] != null ||
            view.containsKey('close_agreement') != state!.containsKey('close_agreement'))) {
      throw const FormatException();
    }
    if (view.containsKey('close_agreement')) {
      if (_acceptedEnd == null || frame['ballot'] != _acceptedEnd ||
          state == null || state!['game'] != null || view['closed'] != true ||
          view['game'] != null || view['deal'] != state!['deal'] ||
          view['history'].length != state!['history'].length) {
        throw const FormatException();
      }
    } else if (frame.containsKey('ballot')) {
      throw const FormatException();
    }
  }

  List<Widget> _voteControls() {
    final waiting = host || _endVote._yes.contains(_place);
    return [
      Text(msgText(waiting ? 'club_wait' : 'club_question'), style:header),
      if (!waiting)
        button(msgText('club_yes'),Icons.done,paused || _remoteHold ? null : ()=>_submitVote(true)),
      if (!waiting || host)
        button(msgText('club_no'),Icons.play_arrow,working || paused || _remoteHold
            ? null : host ? _cancelEnd : ()=>_submitVote(false)),
    ];
  }
}
