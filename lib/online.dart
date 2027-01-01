import 'l10n/catalog.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'clay.dart';
import 'clay_plate.dart';
import 'clay_switch.dart';
import 'package:flutter/services.dart';

import 'deck.dart';
import 'engine.dart';
import 'live_table.dart';
import 'online_api.dart';
import 'online_player.dart';
import 'social.dart';
import 'online_vacancies.dart';
import 'bot_names.dart';
import 'platform/android/android_room_invites.dart';
import 'reference.dart';
import 'scores.dart';
import 'setup.dart';
import 'table_art.dart' show Felt;
import 'table_preferences.dart';

part 'online_controls.dart';
part 'online_profile.dart';
part 'online_contacts.dart';
part 'online_friends.dart';
part 'online_chat.dart';
part 'online_match.dart';

enum _Page { start, create, join, quick }

const _small = TextStyle(color: Color(0xffc7e0d5), fontSize: 14, height: 1.4);
const _panel = Color(0xff103f36);

/// Closing the route pauses polling. Explicitly leaving forgets the seat.
class OnlineRoom extends StatefulWidget {
  const OnlineRoom({
    super.key,
    required this.api,
    this.player,
    this.invites,
    this.preferences = const TablePreferences(),
  });

  final OnlineApi api;
  final OnlinePlayer? player;
  final RoomInvites? invites;
  final TablePreferences preferences;

  @override
  State<OnlineRoom> createState() => _OnlineRoomState();
}

class _OnlineRoomState extends State<OnlineRoom> with WidgetsBindingObserver {
  OnlineApi get api => widget.api;
  _Contacts? _contacts;
  void _update(VoidCallback apply) {
    if (mounted) setState(apply);
  }
  final _code = TextEditingController();
  _Page _page = _Page.start;
  int _seats = 3;
  int _target = 10;
  final _bots = <int>[];
  bool _withBots = false;
  bool _polling = false;
  bool _cancelling = false;
  bool _sharing = false;
  bool _linkIssued = false;
  bool _rated = false;
  bool _preparing = false;
  bool _profileUnavailable = false;
  OnlineError? _entryFailure;
  String? _pendingInvite;
  Timer? _searchTimer;
  List<PlayerSummary?> _people = const [];
  List<int> _levels = const [];
  bool get _searching => widget.player?.searching == true && !api.connected;
  bool _sending = false;
  bool _foreground = true;
  bool _resuming = false;
  String? _formError;
  OnlineError? _fault;
  Data? _lobby;
  Data? _state;
  // Voting and pause clocks can change without advancing the Rust revision.
  Data? _control;
  String? _draft;
  String? _storageNotice;
  bool _updateDismissed = false;
  Timer? _timer;
  Object? _owner;
  static const _backoff = [1, 2, 4, 8];
  int _retry = 0;

  bool get _blocked => _sending || !_foreground || _resuming || _fault != null;
  bool get _finished => _state?['closed'] == true;
  Data? get _vote => _control?['vote'] as Data?;
  bool get _paused => (_control?['pausedMs'] as int? ?? 0) > 0;
  bool get _held => _vote != null || _paused || _draft != null;
  bool get _canClaim {
    final game = _state?['game'];
    return !_rated && _levels.isEmpty && game != null && game['actor'] == api.seat &&
        (game['actions'] as List).any((a) => a['id'] == 'claim');
  }
  bool get _canCancel => _state == null && api.seat == 0 && _lobby != null;
  bool get _saveSeat => _waitingGuest ||
      (widget.player != null && !_finished && (!_canCancel || _fault != null));
  bool get _waitingGuest => _state == null && api.seat > 0 &&
      (_fault == null || _fault!.transient);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.invites?.addListener(_onInvitation);
    if (widget.player != null) {
      _contacts = _Contacts(widget.player!);
      _preparing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted) _bootstrap(); });
    }
    if (api.connected) unawaited(_read());
  }

  void _stopReading() {
    _timer?.cancel();
    _owner = null;
  }

  @override
  void dispose() {
    widget.invites?.removeListener(_onInvitation);
    _contacts?.dispose();
    _searchTimer?.cancel();
    _stopReading();
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_foreground == active) return;
    _foreground = active;
    if (active && _searching) _poll();
    if (active) _onInvitation();
    if (!api.connected || _finished) return;
    _stopReading();
    setState(() => _resuming = true);
    if (active && !_sending) unawaited(_read());
  }

  void _schedule() {
    _timer?.cancel();
    if (!_foreground || _finished || !api.connected || _sending) return;
    final fault = _fault;
    if (fault != null && !fault.transient) return;
    Duration delay;
    if (fault != null) {
      delay = Duration(seconds: _backoff[_retry]);
      if (_retry < _backoff.length - 1) _retry++;
    } else {
      delay = _state == null
          ? const Duration(seconds: 1)
          : const Duration(milliseconds: 600);
    }
    _timer = Timer(delay, _read);
  }

  Future<void> _read() async {
    if (!mounted || !_foreground || _sending || !api.connected || _owner != null) return;
    _timer?.cancel();
    final owner = _owner = Object();
    try {
      if (_state == null) {
        final lobby = await api.lobby();
        if (_owner != owner || !mounted) return;
        _members(lobby);
        if (lobby['members'] != lobby['seats']) {
          if (_lobby?['members'] != lobby['members'] || _fault != null || _resuming) {
            setState(() {
              _lobby = lobby;
              _recovered();
            });
          }
          return;
        }
      }
      final response = await api.view();
      if (_owner != owner || !mounted) return;
      final rev = response['rev'] as int;
      final previous = _state?['_rev'] as int?;
      if (previous != null && rev < previous) throw OnlineError('stale_revision');
      final incoming = response['state'] as Data;
      _members(response);
      if (_levels.isNotEmpty) {
        final names = List<String>.from(incoming['names'] as List);
        final firstBot = names.length - _levels.length;
        for (var i = firstBot; i < names.length; i++) {
          names[i] = localizedBotName(names[i], i - firstBot + 1);
        }
        incoming['names'] = names;
      }
      if ((_rated || _levels.isNotEmpty) && incoming['game'] is Data) {
        final game = incoming['game'] as Data;
        incoming['game'] = {...game, 'actions': [
          for (final action in game['actions'] as List)
            if (action['id'] != 'claim') action,
        ]};
      }
      final control = incoming['_control'] as Data?;
      final hadVote = _vote;
      final changedControl = control?['generation'] != _control?['generation'];
      final hadDraft = _draft != null;
      // Keep widget identity for a repeated revision. Recreating the map on
      // every poll would dismiss the bidding panel and clear card selections.
      if (previous != rev || changedControl || _vote != null || _paused ||
          control?['vote'] != null || (control?['pausedMs'] ?? 0) != 0 ||
          _fault != null || _resuming) {
        setState(() {
          if (previous != rev) {
            _state = {
              'segments': const [],
              'history': const [],
              ...incoming,
              '_rev': rev,
            };
          }
          _control = control;
          if (previous != rev || changedControl || _vote != null || _paused) {
            _draft = null;
          }
          _recovered();
        });
        if (hadVote == null && (_vote != null || _paused)) {
          _dismissPanels();
        } else if (hadVote != null && _vote == null && !_paused && previous == rev) {
          _notice(hadVote['kind'] == 'pause'
              ? msgText('online_001')
              : msgText('online_002'));
        } else if (hadDraft && _draft == null && !_finished && !_held) {
          _notice(msgText('online_003'));
        }
      }
    } on OnlineError catch (error) {
      if (_owner == owner && mounted) {
        if (error.code == 'invalid_session') {
          await _expired(error);
        } else {
          setState(() => _fault = error);
        }
      }
    } finally {
      if (_owner == owner && mounted) {
        _owner = null;
        _schedule();
      }
    }
  }

  void _recovered() {
    _fault = null;
    _retry = 0;
    _resuming = false;
    final warning = api.storageWarning;
    if (warning != null && _storageNotice != warning) {
      _storageNotice = warning;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notice(gameTerm(warning));
      });
    }
  }

  // A chat or roster can be several routes above the table. Stop at this
  // exact table so a short ballot can never pop the caller's menu.
  void _dismissPanels() {
    final room = ModalRoute.of(context);
    if (room != null && room.isActive && !room.isCurrent) {
      Navigator.of(context).popUntil((route) => route == room);
    }
  }

  Future<void> _expired(OnlineError error) async {
    _stopReading();
    _dismissPanels();
    try {
      await api.forget();
    } on OnlineError catch (fault) {
      if (mounted) {
        setState(() {
          _fault = fault;
          _resuming = false;
        });
        _notice(gameTerm(fault.message));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _state = _lobby = _control = null;
      _draft = null;
      _fault = null;
      _resuming = false;
      _page = _Page.start;
      _updateDismissed = false;
      _code.clear();
    });
    _notice(gameTerm(error.message));
    // Room tokens expire independently of the persistent profile. A cold
    // launch with a saved seat skips the usual profile fetch in _bootstrap.
    final player = widget.player;
    if (player != null && !api.connected) {
      _update(() { _preparing = true; });
      try {
        // Once the assigned seat expires this request must never requeue.
        await player.clearFinishedSearch();
        await player.refresh();
        if (mounted) _contacts?.start(player.summary);
      } on OnlineError catch (fault) {
        _formError = gameTerm(fault.message);
      } finally {
        _update(() { _preparing = false; });
      }
    }
  }

  void _switch(_Page page) {
    if (_sending || _searching || _preparing) return;
    setState(() {
      _page = page;
      _formError = null;
    });
  }

  Future<void> _enter() async {
    if (_sending || api.connected || !_foreground) return;
    final create = _page == _Page.create;
    if (!create && _code.text.length != 6) {
      setState(() => _formError = msgText('online_004'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _formError = null;
    });
    try {
      final player = widget.player;
      if (player != null) {
        if (create) {
          await player.create(_seats, _target, List.of(_bots));
        } else {
          await player.join(room: _code.text);
        }
      } else if (create) {
        await api.create(_seats, _target);
      } else {
        await api.join(_code.text);
      }
    } on OnlineError catch (error) {
      if (mounted) setState(() => _formError = gameTerm(error.message));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (mounted && api.connected) await _read();
  }

  Future<void> _move(Data action) async {
    final state = _state;
    if (_blocked || _held || state == null || _finished || !api.connected) return;
    final game = state['game'];
    final next = action['op'] == 'next';
    if (next) {
      if (game != null || api.seat != 0) return;
    } else if (action['op'] != 'act' || game?['actor'] != api.seat || action['id'] is! String) {
      return;
    }
    if (!next && action['id'] == 'claim') {
      _prepare('round');
      return;
    }
    final revision = state['_rev'] as int;
    await _write(() async {
      if (next) {
        await api.next(revision);
      } else {
        await api.act(revision, action['id'] as String);
      }
    });
  }

  void _prepare(String kind) {
    if (_blocked || _held || _control == null || _finished || !api.connected ||
        (kind == 'round' && !_canClaim) ||
        (kind == 'pause' && _control!['used'] == true)) {
      return;
    }
    setState(() => _draft = kind);
  }

  Future<void> _propose(String kind, int rev, int generation, List<int>? tricks) async {
    if (_draft != kind || _state?['_rev'] != rev ||
        _control?['generation'] != generation || _blocked) {
      return;
    }
    setState(() => _draft = null);
    await _write(() => api.propose(rev, generation, kind, tricks: tricks));
  }

  Future<void> _cast(String id, bool yes) async {
    if (_vote?['id'] != id || _vote?['mine'] != '' || _blocked) return;
    await _write(() => api.vote(_state!['_rev'] as int, id, yes));
  }

  Future<void> _write(Future<void> Function() send) async {
    if (_blocked || _finished || !api.connected) return;
    _stopReading();
    setState(() => _sending = true);
    try {
      await send();
    } on OnlineError catch (error) {
      if (!mounted) return;
      if (error.code == 'invalid_session') {
        await _expired(error);
        return;
      } else if (error.transient) {
        setState(() => _fault = error);
      } else {
        _notice(gameTerm(error.message));
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _resuming = api.connected;
        });
      }
    }
    // A lost response may follow a committed move. Only fetch the current
    // snapshot, never replay the write on reconnect.
    if (!mounted) return;
    if (_fault == null) {
      await _read();
    } else {
      _schedule();
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _leave() async {
    if (_sending) return;
    if (_saveSeat) {
      _back();
      return;
    }
    final cancel = _canCancel && _fault == null;
    if (!_finished) {
      final label = cancel ? msgText('online_005') : msgText('online_006');
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$label?', style: header),
          content: Text(cancel
              ? msgText('online_007')
              : msgText('online_008')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(msgText('online_009'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(label)),
          ],
        ),
      );
      if (!mounted || confirmed != true || _sending) return;
    }
    _stopReading();
    if (cancel) {
      setState(() => _sending = true);
      try {
        await api.leave();
      } on OnlineError catch (error) {
        if (mounted) {
          setState(() => _sending = false);
          _notice(gameTerm(error.message));
          await _read();
        }
        return;
      }
    } else {
      setState(() => _sending = true);
      try {
        if (_finished) await widget.player?.clearFinishedSearch();
        await api.forget();
      } on OnlineError catch (error) {
        if (mounted) {
          setState(() => _sending = false);
          _notice(gameTerm(error.message));
          _schedule();
        }
        return;
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _back() {
    if (_sending) return;
    if (_searching) {
      if (_formError != null && !_polling && !_cancelling) {
        Navigator.of(context).pop();
        return;
      }
      _cancelSearch();
      return;
    }
    if (_finished) {
      unawaited(_leave());
      return;
    }
    if (_draft != null) {
      setState(() => _draft = null);
      return;
    } else if (!api.connected && _page != _Page.start) {
      _switch(_Page.start);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final connected = api.connected;
    final game = state?['game'];
    final title = _finished
        ? msgText('online_010')
        : state != null
            ? (game == null ? msgText('application_063', [state['deal'] - 1]) : msgText('application_036', [state['deal']]))
            : connected
                ? msgText('online_011')
                : switch (_page) {
                    _Page.start => msgText('menu_002'),
                    _Page.create => msgText('online_012'),
                    _Page.join => msgText('online_013'),
                    _Page.quick => msgText('online_014'),
                  };
    return PopScope(
      canPop: !_finished && !_sending && !_searching && _draft == null && (connected || _page == _Page.start),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_sending) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _back),
          titleSpacing: 0,
          title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(container: true, header: true,
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18))),
            if (state != null && game != null && !_held)
              Semantics(container: true, child: Text(msgText('online_015', [state['names'][game['actor']]]),
                style: TextStyle(fontSize: 13, color: game['actor'] == api.seat ? brass : ivory))),
          ])),
          actions: [
            if (state != null && _people.isNotEmpty)
              IconButton(tooltip:msgText('online_016'),icon:const Icon(Icons.group_outlined),
                onPressed:_held ? null : ()=>_showPlayers(state)),
            if (state != null) ...[
              Text(msgText('nearby_043', [api.seat + 1]), style: const TextStyle(fontSize: 14, color: brass)),
              IconButton(tooltip: msgText('application_067'), icon: const Icon(Icons.table_chart_outlined),
                onPressed: () => showGameScore(context, state)),
            ],
            if (connected && !_finished && _draft == null)
              PopupMenuButton<String>(
                tooltip: msgText('online_017'),
                enabled: !_sending,
                onSelected: (choice) {
                  if (choice == 'about') {
                    _aboutRoom();
                  } else if (choice == 'help' && state != null) {
                    showReference(context, state);
                  } else if (choice == 'leave') {
                    _leave();
                  } else {
                    _prepare(choice);
                  }
                },
                itemBuilder: (_) => [
                  if (state != null && _control != null && !_held) ...[
                    PopupMenuItem(value: 'pause', enabled: !_blocked && _control!['used'] != true,
                      child: Text(_control!['used'] == true ? msgText('online_018') : msgText('online_019'))),
                    if (_canClaim) PopupMenuItem(value: 'round', enabled: !_blocked,
                        child: Text(msgText('online_020'))),
                    PopupMenuItem(value: 'end', enabled: !_blocked, child: Text(msgText('online_021'))),
                    const PopupMenuDivider(),
                  ],
                  if (api.compatibility != null)
                    PopupMenuItem(value: 'about', child: Text(msgText('online_022'))),
                  if (game != null) PopupMenuItem(value: 'help', child: Text(msgText('application_066'))),
                  PopupMenuItem(value: 'leave', child: Text(
                    _saveSeat ? msgText('online_023') :
                    _canCancel && _fault == null ? msgText('online_005') : msgText('online_006'))),
                ],
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Stack(fit: StackFit.expand, children: [
            if (game == null)
              const RepaintBoundary(child: CustomPaint(painter: Felt(ornament: false))),
            if (!connected) _entry() else Column(children: [
              if (_fault != null) _warning(_fault!)
              else if (!_updateDismissed && api.compatibility?.recommended == true)
                _updateHint(),
              Expanded(child: state == null ? _waiting() : Stack(fit: StackFit.expand, children: [
                ExcludeSemantics(excluding: _held, child: IgnorePointer(ignoring: _held,
                  child: game != null
                    ? LiveTable(
                        state: state,
                        send: _move,
                        playerAction: _playerAction,
                        busy: _sending,
                        paused: _held || _fault != null || _resuming || !_foreground,
                        dealIn: true,
                        mirror: true,
                        preferences: widget.preferences,
                      )
                    : _summary(state))),
                if (_held) _controlPanel(state),
              ])),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _controlPanel(Data state) {
    final control = _control!;
    final draft = _draft;
    final rev = state['_rev'] as int;
    final generation = control['generation'] as int;
    final vote = _vote;
    return _TablePanel(
      child: draft != null
          ? _Proposal(
              key: ValueKey((rev, generation, draft)),
              kind: draft,
              state: state,
              onCancel: _back,
              onConfirm: _blocked ? null : (tricks) => _propose(draft, rev, generation, tricks),
            )
          : vote != null
              ? _Ballot(
                  key: ValueKey(vote['id']),
                  vote: vote,
                  state: state,
                  onCast: _blocked ? null : (yes) => _cast(vote['id'] as String, yes),
                )
              : _PauseNotice(milliseconds: control['pausedMs'] as int),
    );
  }

  void _aboutRoom() {
    final info = api.compatibility;
    if (info == null) return;
    final target = _lobby?['target'] ?? _state?['rules']?['target'];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: _panel,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(msgText('online_022'), style: header),
            const SizedBox(height: 12),
            Text(target == null ? msgText('online_024') : msgText('online_025', [target]),
                style: const TextStyle(color: ivory, fontSize: 17)),
            Text(msgText('online_026', [info.client.rules]), style: _small),
            Text(msgText('online_027'), style: _small),
            const Divider(height: 32),
            Text('Vistokrat ${info.client.app}', style: _small),
            Text(msgText('online_028', [info.client.engine]), style: _small),
            Text(msgText('serverRelease', [info.server]), style: _small),
            Text(msgText('online_029', [info.engineBuild]), style: _small),
            Text(msgText('online_030', [onlineProtocol]), style: _small),
            const SizedBox(height: 16),
            Text(info.recommended
                ? msgText('online_031')
                : msgText('online_032'), style: const TextStyle(color: brass)),
          ]),
        ),
      ),
    );
  }

  Widget _updateHint() => Material(
    color: _panel,
    child: Row(children: [
      const SizedBox(width: 14),
      const Icon(Icons.info_outline, size: 18, color: brass),
      const SizedBox(width: 10),
      Expanded(child: InkWell(onTap: _aboutRoom, child: Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text(msgText('online_033'), style: _small),
      ))),
      IconButton(tooltip: msgText('online_034'), icon: const Icon(Icons.close, size: 19),
          onPressed: () => setState(() => _updateDismissed = true)),
    ]),
  );

  Widget _warning(OnlineError error) => Material(
    color: const Color(0xff563626),
    child: Padding(
      padding: const EdgeInsets.only(left: 14, right: 4),
      child: Row(children: [
        const Icon(Icons.wifi_off_rounded, size: 20, color: ivory),
        const SizedBox(width: 10),
        Expanded(child: Text(error.code == 'connection' ? msgText('online_035') : gameTerm(error.message),
          style: const TextStyle(color: ivory, fontSize: 14))),
        if (error.code == 'invalid_session')
          TextButton(onPressed: _leave, child: Text(msgText('online_036')))
        else
          IconButton(onPressed: _read, tooltip: msgText('online_037'), icon: const Icon(Icons.refresh)),
      ]),
    ),
  );

  Widget _column(List<Widget> children) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ),
  );

  Widget _button(String label, IconData icon, VoidCallback? action) =>
    FilledButton.icon(
      onPressed: action,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      icon: Icon(icon, size: 22),
      label: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
    );

  Future<void> _recoverAdmission({bool discard = false}) async {
    if (_sending || !_foreground || !api.hasPendingAdmission) return;
    if (discard) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(msgText('online_038')),
          content: Text(msgText('online_039')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(msgText('application_001'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(msgText('online_040'))),
          ],
        ),
      );
      if (!mounted || confirmed != true || _sending || !api.hasPendingAdmission) return;
    }
    setState(() {
      _sending = true;
      _formError = null;
      _pendingInvite = null;
      _page = _Page.start;
    });
    try {
      if (discard) {
        await api.forget();
      } else {
        await api.retryAdmission();
      }
    } on OnlineError catch (error) {
      if (mounted) setState(() => _formError = gameTerm(error.message));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (mounted && api.connected) await _read();
  }

  Widget _entry() {
    if (_preparing) {
      return _column([
        const Center(child:CircularProgressIndicator()),
        const SizedBox(height:18),
        Text(msgText('serviceChecking'),style:_small,textAlign:TextAlign.center),
      ]);
    }
    if (_entryFailure case final issue?) return _unavailable(issue);
    if (api.hasPendingAdmission) {
      return _column([
        Text(msgText('online_041'), style: header),
        const SizedBox(height: 12),
        Text(msgText('online_042'), style: _small),
        if (_formError != null) Text(_formError!, style: const TextStyle(color: Color(0xffffb3ac))),
        const SizedBox(height: 16),
        _button(msgText('online_043'), Icons.refresh, _sending ? null : () => _recoverAdmission()),
        TextButton(onPressed: _sending ? null : () => _recoverAdmission(discard: true),
            child: Text(msgText('online_044'))),
      ]);
    }
    if (_page == _Page.quick) return _quickEntry();
    if (widget.player != null && _page == _Page.start) return _profileEntry();
    if (_page == _Page.start) {
      return _column([
        const Center(child: Icon(Icons.public, size: 60, color: brass)),
        const SizedBox(height: 22),
        Text(msgText('online_045'), textAlign: TextAlign.center, style: header),
        const SizedBox(height: 10),
        Text(msgText('online_046'),
          style: _small, textAlign: TextAlign.center),
        const SizedBox(height: 28),
        _button(msgText('online_047'), Icons.add_rounded, () => _switch(_Page.create)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _switch(_Page.join),
          icon: const Icon(Icons.dialpad_rounded, size: 20),
          label: Text(msgText('online_013'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 54),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        ),
        const SizedBox(height: 20),
        Text(msgText('online_048'),
          textAlign: TextAlign.center, style: _small),
      ]);
    }
    final create = _page == _Page.create;
    return _column([
      if (create) ...[
        Text(msgText('engine_types_001'), style: header),
        const SizedBox(height: 6),
        Text(msgText('online_049'), style: _small),
        const SizedBox(height: 24),
        _choice(msgText('online_050'), msgText('online_051'), const [2, 3, 4, 5, 6], _seats,
            (n) => setState(() {
              _seats = n;
              if (_bots.length >= n) _bots.length = n - 1;
            })),
        if (widget.player != null) ..._botChoices(),
        const SizedBox(height: 22),
        _choice(msgText('online_052'), msgText('config_library_036'), const [1, 5, 10, 20, 30], _target,
            (n) => setState(() => _target = n)),
        const SizedBox(height: 12),
        Text(_seats > 3
            ? msgText('online_053')
            : _bots.isEmpty ? msgText('online_054') :
              msgText('online_055'), style: _small),
      ] else ...[
        Text(msgText('online_056'), style: header),
        const SizedBox(height: 8),
        Text(msgText('online_057'), style: _small),
        const SizedBox(height: 20),
        TextField(
          key: const Key('online-code'),
          controller: _code,
          autofocus: true,
          enabled: !_sending,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700, letterSpacing: 5, color: ivory),
          decoration: InputDecoration(
            hintText: '000000', hintStyle: const TextStyle(color: Color(0x667dc2ab)),
            filled: true, fillColor: _panel,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xff598c79))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: brass)),
          ),
          onChanged: (_) { if (_formError != null) setState(() => _formError = null); },
          onSubmitted: (_) => _enter(),
        ),
      ],
      const SizedBox(height: 22),
      if (_formError != null) Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(_formError!, style: const TextStyle(color: Color(0xffffb3ac)), textAlign: TextAlign.center),
      ),
      _button(_sending ? msgText('online_058') : (create ? msgText('online_059') : msgText('online_060')),
        create ? Icons.style_outlined : Icons.login, _sending ? null : _enter),
    ]);
  }

  Widget _choice(String title, String label, List<int> values, int current, ValueChanged<int> choose) =>
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: ivory)),
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final n in values)
          Semantics(
            label: '$label $n', button: true, selected: current == n,
            child: OutlinedButton(
              onPressed: _sending ? null : () => choose(n),
              style: OutlinedButton.styleFrom(
                backgroundColor: current == n ? brass : _panel,
                foregroundColor: current == n ? green : ivory,
                side: BorderSide(color: current == n ? brass : const Color(0xff598c79)),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(49, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: ExcludeSemantics(child: Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            ),
          ),
      ]),
    ]);

  Widget _waiting() {
    final lobby = _lobby;
    if (lobby == null) {
      return Center(child: _fault == null
          ? const CircularProgressIndicator()
          : Text(msgText('online_061'), style: _small));
    }
    final seats = lobby['seats'] as int;
    final members = lobby['members'] as int;
    final vacancies = seatsToFill(seats, members, _levels.length);
    return _column([
      Text(msgText('online_056'), textAlign: TextAlign.center, style: _small),
      Semantics(
        excludeSemantics: true,
        label: msgText('online_062', [api.code]),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(api.code,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 44,
                color: brass, letterSpacing: 6)),
        ),
      ),
      Text(msgText('online_025', [lobby['target']]), textAlign: TextAlign.center, style: _small),
      if (api.compatibility case final info?)
        Text(msgText('online_026', [info.client.rules]), textAlign: TextAlign.center, style: _small),
      const SizedBox(height: 24),
      Text(msgText('online_063', [members + _levels.length, seats]), style: header),
      if (lobby['canFill'] == true && vacancies > 0) ...[
        const SizedBox(height: 12),
        _button(msgText('startWithBots'), Icons.smart_toy_outlined,
          _blocked || _sharing ? null : () => _write(() => api.fillBots(members))),
        const SizedBox(height: 8),
        Text(msgText('botFillSeats',[vacancies]),style:_small,textAlign:TextAlign.center),
      ],
      const SizedBox(height: 12),
      DecoratedBox(
        decoration: claySurface(radius:18),
        child: Column(children: [
          for (int i = 0; i < seats; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Icon(i >= seats-_levels.length ? Icons.smart_toy_outlined :
                  i < members ? Icons.person : Icons.person_outline, size: 22,
                    color: i == api.seat ? brass : const Color(0xff9ecab9)),
                const SizedBox(width: 10),
                Expanded(child:_seatLabel(i, lobby['names'], seats)),
                if (i == api.seat)
                  Text(msgText('first_lesson_128'), style: TextStyle(color: brass, fontWeight: FontWeight.w700))
                else if (i < members)
                  const Icon(Icons.check_rounded, color: Color(0xff9be3bc)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      if (widget.invites != null && api.seat == 0) ..._shareControls(),
      Text(msgText('online_064'),
          textAlign: TextAlign.center, style: _small),
    ]);
  }

  Widget _summary(Data state) {
    final names = state['names'] as List;
    final ledger = state['ledger'] as Data;
    Widget row(String name, String pool, String mountain, String balance, {bool me = false}) {
      final style = TextStyle(
        color: me ? brass : ivory, fontSize: 15,
        fontWeight: me ? FontWeight.w700 : FontWeight.w500,
      );
      Widget cell(String value, int width, Alignment alignment) => Expanded(
        flex: width,
        child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: Text(value, style: style)),
      );
      return Container(
        color: me ? const Color(0x20e6c286) : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(children: [
          cell(name, 6, Alignment.centerLeft),
          cell(pool, 3, Alignment.center),
          cell(mountain, 3, Alignment.center),
          cell(balance, 5, Alignment.centerRight),
        ]),
      );
    }
    Widget player(int i) {
      final name = names[i] as String;
      final pool = half(ledger['pool'][i]);
      final mountain = half(ledger['mountain'][i]);
      final value = state['balances'][i] as int;
      final balance = '${value > 0 ? "+" : ""}${whists(value)}';
      return Semantics(
        excludeSemantics: true,
        label: msgText('online_065', [name, pool, mountain, balance]),
        child: row(name, pool, mountain, balance, me: api.seat == i),
      );
    }
    return _column([
      Text(msgText('online_025', [state['rules']['target']]), style: header, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(msgText('online_066'), textAlign: TextAlign.center, style: _small),
      const SizedBox(height: 20),
      ClayPlate(
        radius:18,inset:true,
        child: Column(children: [
          row(msgText('online_067'), msgText('config_library_036'), msgText('online_068'), msgText('online_069')),
          const Divider(height: 1),
          for (int i = 0; i < names.length; i++) player(i),
        ]),
      ),
      const SizedBox(height: 22),
      if (_finished)
        _button(msgText('application_080'), Icons.home_outlined, _back)
      else if (api.seat == 0)
        _button(msgText('application_078'), Icons.style_outlined, _blocked ? null : () => _move({'op': 'next'}))
      else
        Text(msgText('online_070'), style: _small, textAlign: TextAlign.center),
    ]);
  }
}
