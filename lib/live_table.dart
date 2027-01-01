import 'l10n/catalog.dart';
import 'dart:async' show Timer, scheduleMicrotask;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, DeviceGestureSettings, kLongPressTimeout, kTouchSlop;

import 'clay.dart';
import 'deck.dart';
import 'deal_motion.dart';
import 'engine.dart' show profiles;
import 'table_art.dart';
import 'table_light.dart';
import 'table_preferences.dart';
import 'table_audio.dart';
import 'perf_probe.dart';
import 'decision_clock.dart';
import 'scores.dart' show whists;

part 'table_motion.dart';
part 'card_pull.dart';
part 'peek_action.dart';
part 'peek_corner.dart';
part 'nearby_corner.dart';
part 'table_coach.dart';
part 'bid_picker.dart';

typedef _Json = Map<String, dynamic>;

const _suits = [Suit.spade, Suit.club, Suit.diamond, Suit.heart];
List<String> get _suitNames => [msgText('first_lesson_150'), msgText('first_lesson_152'), msgText('first_lesson_153'), msgText('first_lesson_151')];
List<String> get _ranks => [
  msgText('live_table_001'), msgText('live_table_002'), msgText('live_table_003'), msgText('live_table_004'),
  msgText('first_lesson_149'), msgText('first_lesson_148'), msgText('first_lesson_147'), msgText('first_lesson_146'),
];
const _heading = TextStyle(
  fontFamily: 'Lora', color: ivory, fontSize: 21,
  fontVariations: [FontVariation('wght', 590)],
);
const _gold = TextStyle(
  color: brass, fontSize: 13, fontWeight: FontWeight.w700,
);
const _light = TextStyle(color: Color(0xffc7e0d5), fontSize: 13);

PlayingCard _card(int id) => (
  rank: Rank.values[id % 8],
  suit: _suits[id ~/ 8],
);

String _label(int id) => '${_ranks[id % 8]} ${_suitNames[id ~/ 8]}';

String _shortCard(int id) {
  final card = _card(id);
  return '${gameTerm(card.rank.mark)}${_suitMarks[card.suit.label]}';
}

/// This object only reads the engine's public view for the current turn.
class _Turn {
  _Turn(this.state, [this.preferences = const TablePreferences()]) : game = state['game'] as _Json;

  final _Json state;
  final TablePreferences preferences;
  final _Json game;

  int get actor => game['actor'] as int;
  int get playing => game['playing'] as int? ?? actor;
  int get humans => state['humans'] as int;
  int? get viewer => state['viewer'] as int?;
  bool get human => actor >= 0 && actor < humans && (viewer == null || viewer == actor);
  bool get shared => viewer == null && humans > 1;
  int get dealer => state['dealer'] as int;
  int get deal => state['deal'] as int;
  String get phase => game['phase'] as String;
  String get title => pairDiscard ? msgText('first_lesson_040') : gameTerm(game['title'] as String);
  String get contract => game['contract'] as String? ?? '';
  String get profile => profiles[state['rules']['profile']] ?? msgText('live_table_005');
  List<String> get names => (state['names'] as List).cast<String>();
  List<int> get active => (state['active'] as List).cast<int>();
  List<int> get tricks => (game['tricks'] as List).cast<int>();
  bool get soloBot => humans == 1 && viewer == null && !human;
  List<int> get hand => soloBot
      ? (state['solo_hand'] as List? ?? const []).cast<int>()
      : (game['hand'] as List).cast<int>();
  // An old save can already contain the first discard.
  bool get pairDiscard => phase == 'discard' && human && hand.length == 12;
  bool canDiscard(int id) => id >= 0 && id < 32 && hand.contains(id) &&
      rows('actions').any((a) => a['card'] == id && a['id'] == 'card:$id');
  int get bottom => human ? playing : viewer ?? (soloBot ? 0 : playing);
  int get me => viewer ?? (humans==1 ? 0 : actor);
  int? get declarer => game['declarer'] as int?;
  int? get target {
    final level=int.tryParse(contract.split(' ').first);
    return level!=null && level>=6 && level<=10 ? level : null;
  }
  int get defenseQuota => switch(target){6=>4,7=>2,_=>1};
  String get whistHint => switch(defenseQuota){
    4=>msgText('live_table_006'),
    2=>msgText('live_table_007'),
    _=>msgText('live_table_008'),
  };
  bool get defending => (game['whist'] as List?)?.contains(me)==true;
  int get taken => tricks[declarer!];
  int get progress => defending ? tricks.fold<int>(0,(a,b)=>a+b)-taken : taken;
  int get goalSize => defending ? defenseQuota : target!;
  bool get hasGoal => phase=='play' && target!=null && declarer!=null &&
      declarer!>=0 && declarer!<tricks.length;
  bool get ordered => contract.isNotEmpty &&
      !const {'bid','kitty','discard','order'}.contains(phase);
  String get goal {
    if (contract=='Распасы') return msgText('live_table_009');
    if (contract.startsWith('Мизер')) {
      return me==declarer ? msgText('live_table_010') : msgText('live_table_011');
    }
    if (!hasGoal) return title;
    final need=goalSize;
    if (defending) {
      return progress>=need
          ? msgText('live_table_012', [progress, need]) : msgText('live_table_013', [progress, need]);
    }
    if (me!=declarer) return msgText('live_table_014', [name(declarer!), taken, need]);
    return taken>=need ? msgText('live_table_015', [taken, need]) : msgText('live_table_016', [taken, need]);
  }
  List<int> get seats => [...active, if (names.length == 2 && state['rules']['no_dummy']!=true) 2];
  List<int> get kitty => (game['kitty'] as List).cast<int>();
  List<_Json> rows(String name) => (game[name] as List).cast<_Json>();
  String name(int seat) {
    if (seat >= 0 && seat < names.length) return names[seat];
    return names.length == 2 ? msgText('live_table_017') : msgText('first_lesson_031');
  }

  List<int> publicHand(int seat) {
    for (final entry in rows('open')) {
      if (entry['seat'] == seat) return (entry['cards'] as List).cast<int>();
    }
    return const [];
  }
}

/// The solo command loop waits here before exposing the next decision to the clock.
Future<void> pauseAfterTrick(BuildContext context, Map<String,dynamic> before, Map<String,dynamic> after) async {
  final previous = before['game'];
  if (before['humans'] != 1 || before['viewer'] != null ||
      previous is! _Json || previous['phase'] != 'play') {return;}
  final end = after['final_trick'] as _Json?;
  final next = after['game'] as _Json?;
  final cards = (end?['cards'] ?? next?['last']) as List?;
  final winner = end?['winner'] ?? next?['last_winner'];
  if (winner == null || cards == null || cards.isEmpty ||
      cards.last['card'] == (previous['last'] as List).lastOrNull?['card']) {return;}
  final t = _Turn({...before, 'game': <String, dynamic>{
    ...previous, 'last': cards, 'last_winner': winner,
  }});
  await showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useSafeArea: true,
    backgroundColor: green, showDragHandle: true,
    builder: (context) => SafeArea(child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(msgText('guide_081', [1 + t.tricks.fold<int>(0, (a, b) => a + b)]), style: _heading),
        const SizedBox(height: 14),
        _TrickReview(t),
        const SizedBox(height: 16),
        FilledButton(key: const Key('pause-continue'),
          onPressed: () {
            if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
          }, child: Text(msgText('first_lesson_133'))),
      ]),
    )),
  );
}

class _TrickReview extends StatelessWidget {
  const _TrickReview(this.turn);
  final _Turn turn;

  @override
  Widget build(BuildContext context) {
    final cards = turn.rows('last');
    final winner = turn.game['last_winner'] as int?;
    final trump = turn.game['trump'] as int?;
    final marker = turn.names.length == 3 && cards.first['seat'] == 3;
    final entries = cards.skip(marker ? 1 : 0);
    final lead = (cards.first['card'] as int) ~/ 8;
    final noMatch = marker && !entries.any((row) => row['card'] ~/ 8 == lead);
    // Rust credits a dummy's winning card to the defender. Only in this case
    // can the credited winner and the owner of the winning card differ.
    var top = entries.where((row) => row['seat'] == winner).firstOrNull;
    if (turn.names.length == 2 && entries.any((row) => row['seat'] == 2)) {
      int rank(int id) => id ~/ 8 == trump ? 16 + id % 8 :
          id ~/ 8 == lead ? 8 + id % 8 : 0;
      top = entries.reduce((a,b) => rank(a['card']) > rank(b['card']) ? a : b);
    }
    final card = top?['card'] as int?;
    final reason = card == null ? null : card ~/ 8 == trump
        ? msgText('live_table_018') : msgText('live_table_019');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (winner != null) Text(msgText('live_table_020', [turn.name(winner)]),
          style: _heading.copyWith(fontSize: 18, color: brass)),
      const SizedBox(height: 10),
      for (final row in cards)
        Padding(padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            CardModel(_card(row['card']), width: 38),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(turn.name(row['seat']), style: row == top ? _gold : _light),
              Text(_label(row['card']), style: const TextStyle(color: ivory)),
            ])),
            if (row == top) const Icon(Icons.check_circle_rounded, color: brass),
          ])),
      const SizedBox(height: 8),
      if (marker) Text(noMatch
        ? msgText('live_table_021')
        : msgText('live_table_022'), style: _light),
      if (reason != null) Text('$reason — ${_label(card!).toLowerCase()}.', style:_light),
      if (turn.names.length == 2 && top?['seat'] == 2)
        Text(msgText('live_table_023'), style: _light),
    ]);
  }
}

class _ClaimSummary extends StatelessWidget {
  const _ClaimSummary(this.turn);
  final _Turn turn;

  @override
  Widget build(BuildContext context) {
    final proposed = turn.game['proposed'];
    if (proposed is! List || proposed.length != turn.names.length ||
        !proposed.every((n) => n is int && n >= 0 && n <= 10)) {
      return const SizedBox.shrink();
    }
    final left = 10 - proposed.cast<int>().fold<int>(0, (a,b) => a + b);
    return Padding(padding: const EdgeInsets.all(10), child: Column(children: [
      Text(left == 0 ? msgText('live_table_024') : msgText('live_table_025', [left]), style: _gold),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 4, children: [
        for (final (seat, name) in turn.names.indexed)
          Text('$name · ${proposed[seat]}', style: const TextStyle(color: ivory)),
      ]),
    ]));
  }
}

class LiveTable extends StatefulWidget {
  const LiveTable({
    super.key,
    required this.state,
    required this.send,
    required this.busy,
    this.dealIn = false,
    this.clock,
    this.mirror = false,
    this.paused = false,
    this.onDecisionReady,
    this.playerAction,
    this.coach = false,
    this.keepCoach = false,
    this.preferences = const TablePreferences(),
  });

  final Map<String, dynamic> state;
  final ValueChanged<Map<String, dynamic>> send;
  final bool busy;
  final bool dealIn;
  final DecisionClock? clock;
  final bool mirror, paused;
  final bool coach, keepCoach;
  final ValueChanged<int>? onDecisionReady;
  final VoidCallback? Function(int seat)? playerAction;
  final TablePreferences preferences;

  @override
  State<LiveTable> createState() => _LiveTableState();
}

class _LiveTableState extends State<LiveTable> with WidgetsBindingObserver {
  int? _helpRevision;
  int? _admitted;
  int? _selected;
  List<int> _discards = const [];
  bool _declinedSingle = false;
  bool _foreground = true;
  bool _asking = false;
  int _dialogRevision = 0;
  BuildContext? _confirmation;
  bool _illegal = false;
  BuildContext? _sheet;
  Object? _sheetOwner;
  bool _sending = false;
  late bool _dealing = widget.dealIn && turn.phase == 'bid' && turn.rows('bids').isEmpty;
  bool _reveal = false;
  bool _turning = false;
  int? _readyRevision;
  bool _collecting = false;
  final _centerKey = GlobalKey();
  final _handKey = GlobalKey();
  _Pull? _pull;
  final _contacts=<int>{};
  bool _multi=false;
  void _down(PointerDownEvent event){
    if(_contacts.isEmpty)_multi=false;
    _contacts.add(event.pointer);
    if(_contacts.length>1){
      _multi=true;
      if(_pull!=null)setState(_clearPull);
    }
  }
  void _up(PointerEvent event){
    _contacts.remove(event.pointer);
    // The last pointer-up reaches this Listener before the button's onTap.
    if(_multi && _contacts.isEmpty){
      scheduleMicrotask((){
        if(_contacts.isEmpty)_multi=false;
      });
    }
  }
  ({int card, Offset from})? _landing;

  _Turn get turn => _Turn(widget.state, widget.preferences);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _pull?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(LiveTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state != oldWidget.state || !widget.coach) _helpRevision=null;
    final old = _Turn(oldWidget.state);
    final next = turn;
    if (_foreground && !widget.paused && old.deal==next.deal && old.game!=next.game) {
      final sound=widget.preferences.sound;
      if (old.phase=='kitty' && next.phase=='discard') {
        TableAudio.play(Cue.pickup,sound);
      } else if (old.phase=='discard' &&
          (next.phase!='discard' || next.title!=old.title || next.hand.length<old.hand.length)) {
        TableAudio.play(Cue.discard,sound);
      } else if (next.phase=='play' && old.phase=='play') {
        final card=next.rows('table').lastOrNull;
        if (next.rows('last').lastOrNull?['card']!=old.rows('last').lastOrNull?['card'] ||
            (card!=null && next.seats.contains(card['seat']) &&
             card['card']!=old.rows('table').lastOrNull?['card'])) {
          TableAudio.play(Cue.play,sound);
        }
      } else if (old.phase!=next.phase || old.actor!=next.actor ||
          next.rows('bids').length>old.rows('bids').length) {
        TableAudio.play(Cue.tap,sound);
      }
    }
    if(widget.busy || widget.paused || old.game!=next.game || oldWidget.preferences != widget.preferences ||
        old.pairDiscard != next.pairDiscard ||
        old.state['_rev']!=next.state['_rev']){
      _clearPull();
    }
    if (widget.busy || widget.paused || !next.pairDiscard || old.game != next.game ||
        old.deal != next.deal || old.state['_rev'] != next.state['_rev']) {
      _discards = const [];
    }
    if(old.deal!=next.deal || next.phase!='play')_landing=null;
    if(oldWidget.state['_rev']!=widget.state['_rev'])_turning=false;
    if (widget.busy || widget.paused || old.game != next.game ||
        oldWidget.state['_rev'] != widget.state['_rev']) {
      _dismissDialogs();
    }
    if (!collectingTrick(next.state)) {
      _collecting = false;
    } else if (old.rows('last').lastOrNull?['card'] != next.rows('last').last['card']) {
      _collecting = true;
    }
    if (old.deal != next.deal) {
      _dealing = widget.dealIn && next.phase == 'bid';
      _reveal = false;
      _turning = false;
    }
    if (next.phase != 'bid' || next.rows('bids').isNotEmpty) _dealing = false;
    if (old.actor != next.actor || old.deal != next.deal) {
      _admitted = null;
    }
    final justPeeked = (old.state['peek']?['targets'] != null || old.state['peek']?['pending']==true) &&
        next.state['peek'] != null && next.state['peek']['targets'] == null &&
        old.actor == next.actor && old.playing == next.playing && old.deal == next.deal &&
        next.rows('actions').any((a) => a['card'] == _selected);
    if (!justPeeked && (old.game != next.game || old.deal != next.deal || old.pairDiscard!=next.pairDiscard)) {
      _selected = null;
      _declinedSingle = false;
      _illegal = false;
    }
  }

  void _hide() {
    _clearPull();
    final sheet = _sheet;
    if (sheet != null && sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true) {
      Navigator.pop(sheet);
    }
    setState(() {
      _admitted = null;
      _selected = null;
      _discards = const [];
      _declinedSingle = false;
      _illegal = false;
    });
  }

  void _waitForCards() {
    if(widget.state['reserves']==null || MediaQuery.disableAnimationsOf(context)) return;
    final revision=widget.state['_rev'];
    _turning=true;
    // The tenth card finishes flipping 9 stagger intervals after the first.
    Future<void>.delayed(widget.preferences.duration(revealDuration),(){
      if(mounted && widget.state['_rev']==revision)setState(()=>_turning=false);
    });
  }

  @override
  void didChangeMetrics() {
    // Both endpoints are in screen coordinates. A resize invalidates the
    // drop zone even if Android continues delivering the original touch.
    if (mounted && _pull != null) setState(_clearPull);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if(state!=AppLifecycleState.resumed){
      // The next frame may be suspended while the application is hidden.
      _dismissDialogs(immediate: true);
      _contacts.clear();
      _multi=false;
      if (_pull != null || _discards.isNotEmpty) {
        setState(() {
          _clearPull();
          _discards = const [];
        });
      }
    }
    if (state != AppLifecycleState.resumed && turn.shared && _admitted != null) {
      _hide();
    }
  }

  Future<void> _showSheet(String title, List<Widget> children, {List<_Json>? bids}) async {
    final auction = bids != null;
    if(!_foreground || _multi || _pull!=null || _sheetOwner!=null || _asking || widget.paused)return;
    final revision = _dialogRevision;
    final owner = Object();
    _sheetOwner = owner;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: auction ? const Color(0xff1a5346) : green,
      shape: auction ? const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        side: BorderSide(color: Color(0x4562b49e)),
      ) : null,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        if (!mounted || revision != _dialogRevision) {
          _closeAfterFrame(context);
          return const SizedBox.shrink();
        }
        // A popped route can rebuild during its exit animation.
        if (_sheetOwner == owner) _sheet = context;
        final header = <Widget>[
          if (auction)
            Padding(padding:const EdgeInsets.symmetric(horizontal:6),
              child:Wrap(alignment:WrapAlignment.spaceBetween,spacing:10,
                crossAxisAlignment:WrapCrossAlignment.center,children:[
                  Text(title,style:_heading.copyWith(fontSize:23)),
                  Text(msgText('first_lesson_074'),style:_gold),
                ]))
          else Text(title, style: _heading),
          if(widget.clock case final clock? when clock.enabled)
            ClockFace(clock:clock,name:turn.name(turn.actor)),
          SizedBox(height: auction ? 8 : 14),
          ...children,
        ];
        final content = SafeArea(child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * (auction ? .86 : .72)),
          child: bids == null
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  shrinkWrap: true,
                  children: header,
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  child: _bidPanel(bids, header),
                ),
        ));
        if (!auction) return content;
        // Match the material behind the drag handle at the upper edge.
        return DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xff1a5346), Color(0xff124438), Color(0xff092e28)],
          )),
          child: content,
        );
      },
    ).whenComplete(() {
      _sheetOwner = null;
      _sheet = null;
    });
  }

  void _details(_Turn t) {
    final declarer = t.game['declarer'] as int?;
    final roles = (t.game['whist'] as List).cast<int>();
    _showSheet(msgText('live_table_026', [t.deal, t.profile]), [
      if (t.contract.isNotEmpty) Text(gameTerm(t.contract), style: _gold),
      if (t.kitty.isNotEmpty) ...[
        Text(msgText('first_lesson_031'), style: _gold),
        Row(children:[for(final id in t.kitty)
          Padding(padding:const EdgeInsets.all(4),child:CardModel(_card(id),width:54))]),
      ],
      for (final (seat, name) in t.names.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(name),
          subtitle: Text([
            if (seat == t.dealer) msgText('live_table_027'),
            if (seat == declarer) t.phase == 'bid' ? msgText('live_table_028') : msgText('live_table_029'),
            if (roles.contains(seat)) msgText('live_table_030'),
            if (!t.active.contains(seat) && seat != t.dealer) msgText('live_table_031'),
            if (seat >= t.humans) msgText('live_table_032'),
            if (t.active.contains(seat)) msgText('live_table_033', [t.active.indexOf(seat) + 1]),
          ].join(' · ')),
          trailing: Text(msgText('live_table_034', [t.tricks[seat]]), style: _gold),
        ),
      if (t.rows('bids').isNotEmpty) ...[
        const Divider(),
        Text(msgText('first_lesson_024'), style: _heading),
        for (final bid in t.rows('bids'))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text('${t.name(bid['seat'])}  ·  ${gameTerm(bid['label'])}'),
          ),
      ],
    ]);
  }

  void _last(_Turn t) {
    _showSheet(msgText('live_table_035'), [_TrickReview(t)]);
  }

  bool _needsConfirmation(_Json action) {
    final mode = widget.preferences.confirmation;
    if (mode == TableConfirmation.off) return false;
    final id = action['id'] as String;
    final t = turn;
    if (t.phase == 'order' || id == 'to_misere') return true;
    if (id == 'pass') {
      return mode == TableConfirmation.always ||
          t.phase == 'bid' && !t.rows('bids').any((b) => b['seat'] == t.actor);
    }
    if (t.phase != 'bid' || id == 'look') return false;
    if (mode == TableConfirmation.always || id == 'take') return true;
    final label = action['label'] as String;
    return label.contains('Мизер') || RegExp(r'\b(9|10) ').hasMatch(label);
  }

  // An expiry or lifecycle event can arrive between push and the first build.
  void _dismissDialogs({bool immediate = false}) {
    _dialogRevision++;
    for (final sheet in [_confirmation, _sheet]) {
      if (sheet == null) continue;
      if (immediate) {
        if (sheet.mounted && ModalRoute.isCurrentOf(sheet) == true) {
          Navigator.pop(sheet);
        }
      } else {
        _closeAfterFrame(sheet);
      }
    }
  }

  void _closeAfterFrame(BuildContext? sheet) {
    if (sheet == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (sheet.mounted && ModalRoute.isCurrentOf(sheet) == true) {
        Navigator.pop(sheet);
      }
    });
  }

  Future<void> _confirmDecision(_Json action) async {
    final rev = widget.state['_rev'];
    final dialogRevision = _dialogRevision;
    final t = turn;
    final label = action['label'] as String;
    final message = switch (action['id']) {
      'pass' when t.phase == 'bid' => msgText('live_table_036'),
      'pass' => msgText('live_table_037'),
      'escape' => msgText('live_table_038'),
      _ when label.contains('Мизер') => msgText('live_table_039'),
      _ when t.phase == 'order' => msgText('live_table_040'),
      _ => msgText('live_table_041'),
    };
    _asking = true;
    bool? accepted;
    try {
      accepted = await showModalBottomSheet<bool>(
        context:context,backgroundColor:green,useSafeArea:true,
        isScrollControlled:true,showDragHandle:true,
        builder:(context) {
          if (!mounted || dialogRevision != _dialogRevision) {
            _closeAfterFrame(context);
            return const SizedBox.shrink();
          }
          _confirmation=context;
          return SafeArea(child:SingleChildScrollView(
            padding:const EdgeInsets.fromLTRB(20,0,20,20),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(msgText('live_table_042', [gameTerm(label)]),style:_heading),
              const SizedBox(height:10),
              Text(message),
              if(widget.clock case final clock? when clock.enabled)
                ClockFace(clock:clock,name:t.name(t.actor)),
              const SizedBox(height:16),
              FilledButton(key:const Key('decision-accept'),
                onPressed:(){if(ModalRoute.isCurrentOf(context)==true)Navigator.pop(context,true);},
                child:Text(msgText('application_048'))),
              TextButton(key:const Key('decision-cancel'),
                onPressed:(){if(ModalRoute.isCurrentOf(context)==true)Navigator.pop(context,false);},
                child:Text(msgText('application_046'))),
            ]),
          ));
        });
    } finally {
      _asking=false;
      _confirmation=null;
    }
    if (accepted == true && mounted && dialogRevision == _dialogRevision &&
        rev == widget.state['_rev'] &&
        t.game == turn.game && (!turn.shared || _admitted == turn.actor)) {
      _submit(action);
    }
  }

  void _send(_Json action) {
    if (_asking || !_canSubmit) return;
    if (_needsConfirmation(action)) {
      _confirmDecision(action);
    } else {
      _submit(action);
    }
  }

  bool get _canSubmit => _foreground && !_multi && !widget.busy && !widget.paused &&
      !_dealing && !_turning && !_sending && !_collecting && _pull == null &&
      turn.human && (!turn.shared || _admitted == turn.actor);

  void _submit(_Json action) {
    if (!_canSubmit) return;
    if (!turn.rows('actions').any((a)=>identical(a,action))) return;
    if (turn.pairDiscard && action['card'] != null) return;
    _commit(action['id'] as String);
  }

  void _submitPair(List<int> cards) {
    final t = turn;
    if (!_canSubmit || _asking || !identical(cards, _discards) || !t.pairDiscard ||
        cards.length != 2 || cards.first == cards.last || !cards.every(t.canDiscard)) { return; }
    _commit('discard:${cards.first}:${cards.last}');
  }

  void _commit(String id) {
    final clock = widget.clock;
    if (clock != null && clock.enabled && clock.expired) {
      if (_discards.isNotEmpty) setState(() => _discards = const []);
      clock.sample();
      return;
    }
    _sending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _sending = false);
    setState(() {
      _selected = null;
      _discards = const [];
      _declinedSingle = true;
      _illegal = false;
    });
    widget.send({'op': 'act', 'id': id});
  }

  void _choose(int id, bool legal, int? current) {
    if(!_canSubmit || _asking)return;
    if (measurePerformance && legal) perfMark('select');
    if (turn.pairDiscard) {
      if (!legal || !turn.canDiscard(id)) return;
      final remove = _discards.contains(id);
      if (!remove && _discards.length == 2) return;
      setState(() {
        _discards = remove ? ([..._discards]..remove(id)) : [..._discards, id];
      });
      return;
    }
    setState(() {
      _illegal = !legal;
      _selected = !legal || id == current ? null : id;
      _declinedSingle=true;
    });
  }

  void _clearPull() {
    _pull?.dispose();
    _pull=null;
  }

  bool get _canPull => mounted && _foreground && !_asking && !_multi && !widget.busy && !widget.paused && !_collecting &&
      !_dealing && !_turning && !_sending && _sheet==null && turn.human &&
      (!turn.shared || _admitted==turn.actor) && ModalRoute.isCurrentOf(context)==true;

  _Pull? _beginPull(_Json action, Rect source, Offset down) {
    if(!_canPull || _pull!=null || !turn.rows('actions').any((a)=>identical(a,action)))return null;
    final take=turn.phase=='kitty' && action['id']=='take';
    if(!take && (action['card']==null || !{'play','discard'}.contains(turn.phase)))return null;
    if (turn.pairDiscard && _discards.length == 2 && !_discards.contains(action['card'])) return null;
    final target=(take?_handKey:_centerKey).currentContext?.findRenderObject() as RenderBox?;
    if(target==null || !target.attached)return null;
    final rect=target.localToGlobal(Offset.zero) & target.size;
    final area=take ? rect : Rect.fromCenter(center:rect.center,
        width:math.min(rect.width-16,310),height:math.max(104,rect.height));
    final pull=_Pull(action:action,down:down,source:source,target:area,
        origin:(context.findRenderObject() as RenderBox).localToGlobal(Offset.zero),
        kitty:take?turn.kitty:null,phase:turn.phase,revision:widget.state['_rev']);
    setState((){
      _pull=pull;
      _selected=null;
      _declinedSingle=true;
      _illegal=false;
    });
    return pull;
  }

  void _release(_Pull pull,bool cancel) {
    if(!mounted || _pull!=pull)return;
    final valid=!cancel && _canPull && pull.inside && widget.state['_rev']==pull.revision &&
        turn.phase==pull.phase && turn.rows('actions').any((a)=>identical(a,pull.action));
    if(!valid && !MediaQuery.disableAnimationsOf(context)){
      setState(()=>pull.returning=true);
      return;
    }
    if(valid && pull.phase=='play'){
      _landing=(card:pull.action['card'] as int,from:pull.center-pull.target.center);
    }
    setState(_clearPull);
    if (!valid) return;
    if (turn.pairDiscard) {
      _choose(pull.action['card'] as int, true, null);
    } else {
      _send(pull.action);
    }
  }

  void _pickAction(_Json action) {
    final sheet = _sheet;
    if (sheet == null || !sheet.mounted || ModalRoute.isCurrentOf(sheet) != true) return;
    Navigator.pop(sheet);
    _send(action);
  }

  Widget _command(_Json action, {bool sheet = false}) {
    final id = action['id'] as String;
    final seat = id.startsWith('give:') ? int.tryParse(id.substring(5)) : null;
    final label = seat == null ? gameTerm(action['label'] as String) :
        msgText('live_table_043', [turn.name(seat)]);
    return OutlinedButton(
      key: Key('live-action-${action['id']}'),
      onPressed: widget.busy || widget.paused || _turning ? null :
          () => sheet ? _pickAction(action) : _send(action),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(sheet ? 86 : 108, 48),
        backgroundColor: const Color(0xff133f36),
        side: const BorderSide(color: Color(0xcce6c286)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        foregroundColor: ivory,
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }

  Widget _bidPanel(List<_Json> options, List<Widget> header) {
    final cells = <(String, String), _Json>{};
    final extras = <_Json>[];
    _Json? pass;
    final pattern = RegExp(r'^(6|7|8|9|10) (пики|трефы|бубны|червы|БК)( втёмную)?$');
    for (final action in options) {
      final match = pattern.firstMatch(action['label'] as String);
      if (action['id'] == 'pass') {
        pass = action;
      } else if (action['id'] == 'bid:15') {
        cells[('Мизер', '')] = action;
      } else if (match != null) {
        cells[(match[1]!, match[2]!)] = action;
      } else {
        // A no-kitty bid and a regular bid can have the same suit and level.
        extras.add(action);
      }
    }
    final special = <Widget>[
      if (extras.isNotEmpty || cells.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 10),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            if (cells.isEmpty && pass != null) _command(pass, sheet: true),
            for (final action in extras) _command(action, sheet: true),
          ])),
    ];
    if (cells.isEmpty) {
      return ListView(shrinkWrap: true, children: [...header, ...special]);
    }
    return _BidPicker(
      header: header, special: special,
      cells: cells, pass: pass, order: turn.phase == 'order',
      onSubmit: _pickAction,
    );
  }

  void _pickBot(_Turn t, List<int> targets) {
    if (!_canSubmit || _asking || _sheet != null ||
        turn.game != t.game || turn.state['_rev'] != t.state['_rev']) {
      return;
    }
    final revision = t.state['_rev'];
    _showSheet(msgText('live_table_045'), [
      Text(msgText('live_table_046'),
          style: _gold),
      const SizedBox(height: 6),
      Text(msgText('live_table_047'),
          style: _light),
      const SizedBox(height: 14),
      for (final seat in targets)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: OutlinedButton.icon(
          key: Key('peek-seat-$seat'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52),
              foregroundColor: ivory, side: const BorderSide(color: brass)),
          icon: const Icon(Icons.visibility_outlined, color: brass),
          label: Text(t.name(seat)),
          onPressed: () {
            final sheet = _sheet;
            if (sheet == null || !sheet.mounted || ModalRoute.of(sheet)?.isCurrent != true ||
                !_canSubmit || _asking ||
                widget.state['_rev'] != revision || turn.game != t.game) {
              return;
            }
            _sending = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _sending = false);
            Navigator.pop(sheet);
            widget.send({'op':'peek_start', 'target':seat});
          },
        )),
      TextButton(onPressed: () {
        final sheet = _sheet;
        if (sheet != null && sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true) {
          Navigator.pop(sheet);
        }
      }, child: Text(msgText('application_046'))),
    ]);
  }

  Widget _actions(_Turn t, Map<int, _Json> playable, int? selected) {
    final other = t.rows('actions').where((a) => a['card'] == null &&
        !(t.phase == 'claim' && (a['id'] as String).startsWith('give:'))).toList();
    final play = playable[selected];
    final pair = t.pairDiscard;
    final cards = _discards;
    final enabled = pair
        ? !widget.busy && !widget.paused && !_turning &&
            cards.length == 2 && cards.every(t.canDiscard)
        : !widget.busy && !widget.paused && play != null;
    final peek = t.human && t.humans == 1 && t.viewer == null && t.phase == 'play' &&
        playable.isNotEmpty && other.isEmpty ? t.state['peek'] as _Json? : null;
    final confirm = DecoratedBox(
      decoration: claySurface(radius: 18, gold: enabled, inset: !enabled),
      child: FilledButton(
        key: const Key('live-confirm'),
        style: FilledButton.styleFrom(
          minimumSize: Size(peek != null ? 0 : other.isEmpty ? 220 : 100, 48),
          padding: peek == null ? null : const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: green, backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          elevation: 0, shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          disabledForegroundColor: const Color(0xffbed5c9),
        ),
        onPressed: !enabled ? null : pair ? () => _submitPair(cards) : () => _send(play!),
        child: pair && cards.length == 2
            ? Text(msgText('live_table_048', [_shortCard(cards.first), _shortCard(cards.last)]),
                semanticsLabel: msgText('live_table_048', [_label(cards.first), _label(cards.last)]),
                textAlign: TextAlign.center)
            : Text(t.phase == 'discard' ? msgText('live_table_049') : msgText('live_table_050')),
      ),
    );
    if (pair) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 12, 10),
        child: Row(children: [
          Semantics(liveRegion: true, label: msgText('live_table_051', [cards.length]),
            excludeSemantics: true,
            child: Text('${cards.length}/2', style: _heading.copyWith(color: brass))),
          const SizedBox(width: 14),
          Expanded(child: confirm),
        ]),
      );
    }
    if (peek != null) {
      final options = (peek['targets'] as List?)?.cast<int>() ?? const <int>[];
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        child: Row(children: [
          Expanded(flex: 3, child: _PeekAction(peek, t,
            options.isEmpty || widget.busy || widget.paused || _turning
                ? null : () => _pickBot(t, options))),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: confirm),
        ]),
      );
    }
    final auction = t.phase == 'bid' || t.phase == 'order';
    final compact = other.length <= (playable.isEmpty ? 2 : 1) &&
        !(auction && other.length > 1 && other.any((a) =>
            (a['id'] as String).startsWith('${t.phase}:')));
    final shortcut = other.where((a) => a['label'] == 'Пас' || a['id'] == 'look').firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8, runSpacing: 4, children: [
          if (other.isEmpty && playable.isEmpty)
            const SizedBox(height: 48, child: Center(child: LinearProgressIndicator(minHeight: 2))),
          if (compact)
            for (final action in other) _command(action)
          else ...[
            if (playable.isEmpty && shortcut != null) _command(shortcut),
            FilledButton.icon(
              key: const Key('live-more'),
              onPressed: widget.busy || widget.paused || _turning ? null : () => _showSheet(
                t.phase == 'bid' ? msgText('live_table_052') : t.title, [
                if (auction) ...[
                  if (_canCoach(t)) Text(t.phase=='bid'
                    ? msgText('live_table_053')
                    : msgText('live_table_054'),
                    style:_light),
                  if (t.contract.isNotEmpty)
                    _AuctionLead(t, inline:true),
                  if (t.hand.isNotEmpty)
                    Padding(padding:const EdgeInsets.symmetric(vertical:12),
                      child:Row(children:[for(final id in t.preferences.arrange(t.hand))
                        Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:1),
                          child:Semantics(label:_label(id),
                            child:FittedBox(child:CardModel(_card(id),width:54))))) ])),
                ] else
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in other)
                      if (playable.isNotEmpty || a != shortcut) _command(a, sheet: true),
                  ]),
              ], bids: auction ? other : null),
              icon: const Icon(Icons.expand_less),
              label: Text(switch (t.phase) {
                'bid' => msgText('live_table_055'),
                'order' => msgText('live_table_056'),
                _ => msgText('live_table_057'),
              }),
            ),
          ],
          if (playable.isNotEmpty) confirm,
        ]),
    );
  }

  Widget _handover(_Turn t) {
    return Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.all(22),
        decoration: claySurface(radius: 26),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: DecoratedBox(
          decoration: claySurface(radius: 32, inset: true),
          child: const SizedBox.square(dimension: 64,
            child: Icon(Icons.lock_outline_rounded, color: brass, size: 32)),
        )),
        const SizedBox(height: 20),
        Text(msgText('live_table_058'), textAlign: TextAlign.center,
          style: TextStyle(color: ivory, fontSize: 17)),
        const SizedBox(height: 8),
        Text(t.name(t.actor), style: _heading.copyWith(fontSize: 30, color: brass), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        Text(msgText('live_table_059'),
          textAlign: TextAlign.center, style: TextStyle(color: Color(0xffc7e0d5), fontSize: 15, height: 1.4)),
        const SizedBox(height: 22),
        FilledButton(
          key: const Key('live-reveal'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 54),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: widget.busy ? null : () => setState(() {
            _admitted = t.actor;
            if(_reveal && t.rows('bids').isEmpty)_waitForCards();
          }),
          child: Text(msgText('live_table_060'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      ])),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = turn;
    if (measurePerformance) {
      perfMark(_dealing ? 'deal' : _collecting ? 'collect' : t.phase);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _dealing = false;
      _collecting = false;
    }
    final hidden = t.shared && t.human && _admitted != t.actor;
    final clock = widget.clock;
    final ready= !hidden && !_dealing && !_turning && !_collecting && !widget.busy && !widget.paused;
    final revision=t.state['_rev'] as int? ?? 0;
    if(!ready)_readyRevision=null;
    if(ready && widget.onDecisionReady!=null && t.human && _readyRevision!=revision){
      _readyRevision=revision;
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted && _readyRevision==revision)widget.onDecisionReady?.call(revision);
      });
    }
    clock?.bind(t.state,t.state['_rev'] as int? ?? 0,
      ready:ready,
      mirror:widget.mirror);
    if(t.state['peek'] case final _Json p when p['pending']==true && t.humans==1 && t.viewer==null && t.human && t.phase=='play'){
      return Column(children:[
        if(clock!=null && clock.enabled)ClockFace(clock:clock,name:msgText('first_lesson_074')),
        Expanded(child:_Corner(key:ValueKey(revision),data:p,name:t.name(p['target']),
          submit:widget.send,blocked:widget.busy||widget.paused)),
      ]);
    }
    if (_dealing) {
      return _DealIntro(key: ValueKey(t.deal), turn: t, done: () {
        if (mounted) {
          setState(() {
            _dealing = false;
            _reveal = true;
            if(!hidden)_waitForCards();
          });
        }
      });
    }
    final playable = <int, _Json>{
      for (final action in t.rows('actions'))
        if (action['card'] case final int id) id: action,
    };
    final single = widget.preferences.single && t.phase == 'play' && ready &&
        t.human && playable.length == 1 && !_declinedSingle && _pull == null;
    final selected = _selected ?? (single ? playable.keys.single : null);
    final coaching=_canCoach(t) && ready && _pull==null && _foreground &&
        t.rows('actions').isNotEmpty;
    final requested=widget.keepCoach || _helpRevision==revision || _illegal;
    final detailed=coaching && (requested || _introduce(t));
    final highlight=detailed && selected==null && _discards.length < 2;
    final take=t.phase=='kitty' && t.human
        ? t.rows('actions').where((a)=>a['id']=='take').firstOrNull : null;
    return Listener(onPointerDown:_down,onPointerUp:_up,onPointerCancel:_up,
      behavior:HitTestBehavior.translucent,
      child:Stack(fit: StackFit.expand, children: [
      const RepaintBoundary(child: TableLight.felt()),
      if (hidden) _handover(t)
      else Align(alignment: Alignment.topCenter, child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 4),
            child: Row(children: [
              Expanded(child:_TurnStatus(t, ready:ready)),
              if(t.ordered) Expanded(child:Align(alignment:Alignment.centerRight,
                child:FittedBox(fit:BoxFit.scaleDown,child:_ContractBadge(t)))),
              if (t.rows('last').isNotEmpty)
                IconButton(key: const Key('live-last'), tooltip: msgText('live_table_035'),
                  onPressed: () => _last(t), icon: const Icon(Icons.history)),
              IconButton(tooltip: msgText('live_table_062'), onPressed: () => _details(t),
                icon: const Icon(Icons.groups_outlined)),
              if (t.shared && t.human)
                IconButton(tooltip: msgText('live_table_063'), onPressed: _hide, icon: const Icon(Icons.lock_outline)),
            ]),
          ),
          if(clock!=null && clock.enabled)
            ClockFace(clock:clock,name:t.me==t.actor?msgText('first_lesson_074'):t.name(t.actor)),
          Expanded(child: LayoutBuilder(builder: (context, box) {
            final tight = box.maxHeight < 560;
            final pinHand = box.maxHeight >= 310 && MediaQuery.textScalerOf(context).scale(14) <= 28;
            final compact = tight || MediaQuery.textScalerOf(context).scale(14) > 17;
            // A scrollable scoreboard must never sit between the player and
            // the current trick on a small phone. The header opens all seats.
            final focus = box.maxHeight < 445;
            final seat = t.bottom;
            final others = t.seats.where((s) => s != seat);
            final suits = playable.keys.map((id) => _card(id).suit).toSet();
            final hint = !t.human && t.viewer!=null && !t.active.contains(t.viewer)
              ? (t.viewer==t.dealer?msgText('live_table_064'):msgText('live_table_065'))
              : !t.human ? msgText('live_table_066')
              : _illegal && suits.length == 1 && t.phase == 'play'
                ? msgText('live_table_067', [gameTerm(suits.single.label)])
              : _illegal ? msgText('live_table_068')
              : single ? msgText('live_table_069', [_label(selected!)])
              : selected != null ? _label(selected)
              : t.playing != t.actor && t.phase == 'play' ? msgText('live_table_070', [t.name(seat)])
              : t.phase == 'play' && t.game['lead'] != null && suits.length==1
                ? (t.game['lead']==_suits.indexOf(suits.single)
                    ? msgText('live_table_071', [gameTerm(suits.single.label)]) : t.game['trump']==_suits.indexOf(suits.single)
                    ? msgText('live_table_072') : msgText('live_table_073'))
              : t.phase == 'play' ? msgText('live_table_074')
              : t.phase == 'bid' ? (t.contract.isEmpty ? msgText('live_table_075') : msgText('live_table_076'))
              : t.phase == 'order' ? msgText('live_table_077')
              : t.phase == 'whist' ? t.whistHint
              : t.phase == 'kitty' ? msgText('live_table_078')
              : t.pairDiscard ? _discardHint(_discards.length)
              : t.phase == 'discard' ? msgText('live_table_079')
              : t.phase == 'share' ? msgText('live_table_080')
              : t.phase == 'ten' ? msgText('live_table_081')
              : t.phase == 'dealer' ? (t.game['hand'].isEmpty ? msgText('live_table_082') : msgText('live_table_083'))
              : t.phase == 'claim' ? msgText('live_table_084')
              : t.phase == 'vote' ? msgText('live_table_085')
              : msgText('live_table_086', [t.name(t.actor)]);
            final opponents = Row(children: [
                    for (final s in others) Expanded(child: _Seat(turn: t, seat: s, compact: compact,
                      onPlayer: s < t.humans && s != t.me && !widget.paused && !widget.busy
                          ? widget.playerAction?.call(s) : null,
                      onOpen: () => _showSheet(t.name(s), [
                        _Cards(ids: t.publicHand(s), preferences:t.preferences),
                      ]))),
                  ]);
            final table = <Widget>[
                  if(!focus) opponents,
                  SizedBox(key:_centerKey,width:double.infinity,
                    child:_CenterCards(turn: t, compact: compact, collecting:_collecting,
                    landing:_landing,take:take,pull:_pull,begin:ready?_beginPull:null,release:_release,
                    onCollected: () {
                      if (mounted && _collecting) {
                        setState(() => _collecting=false);
                      }
                    })),
                  Column(children: [
                    if(t.phase!='bid' && !(focus && t.hasGoal))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _GoalLine(t.phase=='play'?t.goal:!t.human?t.name(t.actor):
                        t.phase=='kitty'?msgText('live_table_088'):t.title,tight:tight),
                    ),
                    if(t.hasGoal && !compact) _TrickProgress(t),
                    if(detailed)
                      _CoachLine(text:_explainTurn(t, playable, selected, _illegal, _discards.length))
                    else if(coaching && selected==null)
                      TextButton.icon(key:const Key('coach-ask'),
                        onPressed:()=>setState(()=>_helpRevision=revision),
                        icon:const Icon(Icons.lightbulb_outline_rounded,size:17),
                        label:Text(msgText('live_table_089')),style:TextButton.styleFrom(foregroundColor:brass))
                    else Padding(padding:EdgeInsets.symmetric(horizontal:focus?6:14,vertical:3),
                    child:Semantics(liveRegion: _illegal, child: Text(hint, textAlign: TextAlign.center,
                      style: _illegal ? _gold.copyWith(color: const Color(0xffffc9bf)) : _light))),
                  ]),
                  // Bidding already shows the leader. On short screens the
                  // full seat row would be cut off by the fixed hand.
                  if (focus && (t.rows('open').isNotEmpty || t.state['_stir'] != null ||
                      (!t.human && t.phase != 'bid'))) opponents,
                  if (t.phase == 'vote' || t.phase == 'claim')
                    _ClaimSummary(t),
                  if (t.phase == 'claim' && t.human)
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6,
                        children: [
                          for (final action in t.rows('actions'))
                            if ((action['id'] as String).startsWith('give:')) _command(action),
                        ])),
            ];
            final hand = <Widget>[
                  if (t.hand.isNotEmpty && (t.human || t.viewer != null || t.soloBot))
                    SizedBox(key:_handKey,width:double.infinity,child:_Stir(
                      fullHand:true,
                      enabled:t.state['_stir']==t.bottom,child:_Cards(
                      key:playable.isEmpty?null:ValueKey((revision,ready,t.pairDiscard)),ids: t.hand, selected: selected,
                      discards: _discards,
                      preferences:t.preferences,
                      reveal: _reveal && t.phase == 'bid' && t.rows('bids').isEmpty,
                      playable: playable.keys.toSet(), compact: compact, dense:focus, guide:highlight,
                      actions:playable,begin:_beginPull,release:_release,pull:_pull,
                      choose: !ready || playable.isEmpty ? null : (id,legal)=>_choose(id,legal,selected))))
                  else if(take!=null)
                    SizedBox(key:_handKey,height:88,width:double.infinity,
                      child:Center(child:Text(msgText('live_table_090'),style:_gold))),
                  if (t.human || t.soloBot || t.viewer!=null)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: focus?6:14, vertical: focus?2:4),
                      child: _BankLine(t, dense:focus || MediaQuery.textScalerOf(context).scale(14)>17),
                    ),
            ];
            Widget playArea(double height) => SingleChildScrollView(
              key: ValueKey((t.deal, seat, t.phase, t.rows('table').lastOrNull?['card'])),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  ...table, if (!pinHand) ...hand,
                ]),
              ));
            if (!pinHand) return playArea(box.maxHeight);
            return Column(children: [
              Expanded(child: LayoutBuilder(builder: (_, space) => playArea(space.maxHeight))),
              ...hand,
            ]);
          })),
          if (t.soloBot)
            const SizedBox(height:62)
          else if(t.viewer!=null && !t.human) const SizedBox(height:18)
          else IgnorePointer(ignoring:_collecting || _pull!=null, child:DecoratedBox(
            decoration:BoxDecoration(
              color:detailed && (playable.isEmpty || selected!=null || _discards.length == 2)
                ? const Color(0x20ffd582) : Colors.transparent,
              borderRadius:BorderRadius.circular(20)),
            child:_actions(t, playable, selected))),
        ]),
      )),
      if(!hidden) if(_pull case final _Pull pull)
        _PullLayer(pull:pull,pairDiscard:t.pairDiscard,onReturned:(){
          if(mounted && _pull==pull)setState(_clearPull);
        }),
    ]));
  }

  bool _canCoach(_Turn t) => widget.coach && !widget.mirror && t.viewer==null &&
      t.humans==1 && t.human && t.state['reserves']==null;
}

class _TurnStatus extends StatelessWidget {
  const _TurnStatus(this.turn, {required this.ready});
  final _Turn turn;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final play=turn.phase=='play';
    final phase=play ? msgText('guide_081',[1+turn.tricks.fold<int>(0,(a,b)=>a+b)]) : turn.title;
    final myTurn=turn.human && ready && turn.rows('actions').isNotEmpty;
    final primary=myTurn
        ? msgText(turn.phase=='bid' ? 'live_table_087' : 'first_lesson_074')
        : turn.human ? phase : msgText('live_table_086',[turn.name(turn.actor)]);
    final dealer=msgText('live_table_061',[turn.name(turn.dealer)]);
    return Tooltip(message:'${turn.profile} · $phase\n$dealer',
      child:LayoutBuilder(builder:(context,box){
        final short=box.maxWidth<MediaQuery.textScalerOf(context).scale(13)*10;
        final detail=play ? phase : myTurn ? '${turn.profile} · $phase' : dealer;
        return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            if(myTurn && !short) ...[
              const DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:brass),
                child:SizedBox.square(dimension:7)),
              const SizedBox(width:6),
            ],
            Flexible(child:Text(primary,key:const Key('turn-status'),maxLines:1,
              overflow:TextOverflow.ellipsis,style:_gold.copyWith(fontSize:14))),
          ]),
          if(!short && primary!=detail)
            Text(detail,style:_light,maxLines:1,overflow:TextOverflow.ellipsis),
        ]);
      }));
  }
}

class _BankLine extends StatelessWidget {
  const _BankLine(this.turn,{required this.dense});
  final _Turn turn;
  final bool dense;
  @override
  Widget build(BuildContext context) {
    final scores=turn.state['balances'] as List?;
    final seat=turn.me;
    final value=scores!=null && seat<scores.length ? scores[seat] as int : null;
    final playing=turn.phase=='play';
    final full=playing ? msgText('live_table_091',[turn.name(seat),turn.tricks[seat]]) : turn.name(seat);
    final label=dense && playing && !turn.shared ? msgText('live_table_097',[turn.tricks[seat]]) : full;
    final style=dense ? _gold.copyWith(fontSize:12) : _gold;
    return Row(mainAxisAlignment:MainAxisAlignment.center,children:[
      Flexible(child:Text(label,semanticsLabel:full,style:style.copyWith(color:ivory),
        maxLines:1,overflow:TextOverflow.ellipsis)),
      if(value!=null) ...[
        SizedBox(width:dense?8:14),
        Flexible(flex:dense?2:1,child:Tooltip(message:msgText('live_table_092'),
          child:Container(padding:EdgeInsets.symmetric(horizontal:dense?7:10,vertical:dense?2:4),
            decoration:claySurface(radius:14,inset:true),
            child:FittedBox(fit:BoxFit.scaleDown,
              child:Text(msgText('live_table_093',[value>0?"+":"",whists(value)]),style:style))))),
      ],
    ]);
  }
}

class _TrickProgress extends StatelessWidget {
  const _TrickProgress(this.turn);
  final _Turn turn;
  @override
  Widget build(BuildContext context) {
    final count=turn.progress;
    final reduced=MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(child:Padding(
      padding:const EdgeInsets.symmetric(vertical:6),
      child:Row(mainAxisSize:MainAxisSize.min,children:List.generate(turn.goalSize,(index){
        final won=index<count;
        return Padding(padding:const EdgeInsets.symmetric(horizontal:5),
          child:Transform.rotate(angle:math.pi/4,child:AnimatedContainer(
            duration:reduced?Duration.zero:const Duration(milliseconds:260),
            width:9,height:9,
            decoration:BoxDecoration(
              color:won?brass:const Color(0xff072420),
              borderRadius:BorderRadius.circular(2),
              border:Border.all(color:won?ivory:const Color(0xff83aba0)),
              boxShadow:won?const [BoxShadow(color:Color(0x88ffcf71),blurRadius:6)]:null,
            ))));
      }))));
  }
}

class _GoalLine extends StatelessWidget {
  const _GoalLine(this.label,{required this.tight});
  final String label;
  final bool tight;
  @override
  Widget build(BuildContext context) {
    final hit=label.startsWith(msgText('live_table_094')) || label.startsWith(msgText('live_table_095'));
    final text=Text(label,key:ValueKey(label),textAlign:TextAlign.center,
        style:_heading.copyWith(fontSize:tight?18:22,color:hit?brass:ivory));
    if(MediaQuery.disableAnimationsOf(context))return text;
    return AnimatedSwitcher(duration:const Duration(milliseconds:280),
      transitionBuilder:(child,animation)=>ScaleTransition(
        scale:Tween(begin:.89,end:1.0).animate(CurvedAnimation(parent:animation,curve:Curves.easeOutBack)),
        child:FadeTransition(opacity:animation,child:child)),
      child:text);
  }
}

class _ContractBadge extends StatelessWidget {
  const _ContractBadge(this.turn);
  final _Turn turn;
  @override
  Widget build(BuildContext context) {
    final trump=turn.game['trump'];
    final suit=trump is int && trump>=0 && trump<_suits.length ? _suits[trump] : null;
    final level=turn.target;
    final label=level==null ? gameTerm(turn.contract) : suit==null?msgText('live_table_096', [level]):'$level';
    return Semantics(key:const Key('live-contract'),
      label:[gameTerm(turn.contract),if(turn.hasGoal)turn.goal].join(' · '),
      excludeSemantics:true,child:Container(
      padding:const EdgeInsets.symmetric(horizontal:7,vertical:3),
      decoration:clayPearl(radius:8),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        Text(label,style:TextStyle(color:suit?.ink??green,fontWeight:FontWeight.w900,fontSize:15)),
        if(suit!=null)...[const SizedBox(width:3),CustomPaint(size:const Size.square(16),painter:_SuitIcon(suit))],
        if(turn.hasGoal)Text(' · ${turn.progress}/${turn.goalSize}',
          style:const TextStyle(color:green,fontWeight:FontWeight.w900,fontSize:15)),
      ])));
  }
}

class _SuitIcon extends CustomPainter{
  const _SuitIcon(this.suit, [this.color]);
  final Color? color;
  final Suit suit;
  @override
  void paint(Canvas canvas,Size size)=>pip(canvas,suit,size.center(Offset.zero),size.width*.92,color);
  @override
  bool shouldRepaint(_SuitIcon old)=>suit!=old.suit || color!=old.color;
}

class _Seat extends StatelessWidget {
  const _Seat({required this.turn, required this.seat, required this.onOpen,
      required this.compact, this.onPlayer});
  final VoidCallback? onPlayer;
  final bool compact;
  final _Turn turn;
  final int seat;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final visible = turn.publicHand(seat);
    final counts = turn.tricks;
    final isDealer = seat == turn.dealer;
    final isDeclarer = seat == turn.game['declarer'];
    final isWhist = (turn.game['whist'] as List).contains(seat);
    final bids = turn.rows('bids').where((a) => a['seat'] == seat);
    final label = turn.phase == 'bid' && bids.isNotEmpty
        ? gameTerm(bids.last['label'] as String)
        : isDeclarer ? msgText('live_table_029') : isWhist ? msgText('first_lesson_053') : '';
    final active=turn.actor==seat;
    final bot=seat>=turn.humans && seat<turn.names.length;
    final content=AnimatedContainer(
      duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:130),
      margin:const EdgeInsets.symmetric(horizontal:5),
      padding:const EdgeInsets.fromLTRB(6,5,6,5),
      decoration:claySurface(radius:18,inset:!active).copyWith(
        border:Border.all(color:active?brass:const Color(0x2670c8ad))),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (isDealer) const _DealerMark(),
          Flexible(child:bot ? _BotSeatName(turn:turn,seat:seat) :
              Text(turn.name(seat),overflow:TextOverflow.ellipsis,maxLines:1,
                style:TextStyle(fontWeight:FontWeight.w700,color:ivory,
                    decoration:onPlayer!=null?TextDecoration.underline:null,
                    decorationColor:const Color(0x887bc7b0)))),
          if (turn.phase=='play' && seat < counts.length) Padding(padding:const EdgeInsets.only(left:6),
            child:Semantics(label:msgText('live_table_097', [counts[seat]]),excludeSemantics:true,
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              const Icon(Icons.layers_outlined,size:14,color:brass),
              const SizedBox(width:2),
              Text('${counts[seat]}',style:_gold),
            ]))),
        ]),
        if (visible.isNotEmpty)
          TextButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.visibility_outlined, size: 16),
            label: Text(msgText('live_table_098', [visible.length])),
          )
        else if(!compact || turn.state['_stir']==seat)
          _Stir(enabled:turn.state['_stir']==seat,child:SizedBox(height: 40, child: Center(
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            for (int i = -2; i <= 2; i++)
              Transform.translate(
                offset: Offset(i * 7.0, i.abs() * 1.3),
                child: Transform.rotate(
                  angle: i * .145,
                  child: CardModel(_card(0), width: 20, flip: math.pi),
                ),
              ),
          ]),
        ))),
        if (label.isNotEmpty)
          Text(label, style: _gold, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
    if (onPlayer==null) return content;
    return Semantics(button:true,label:msgText('friendsActions',[turn.name(seat)]),
      child:Material(color:Colors.transparent,child:InkWell(
        key:Key('live-profile-$seat'),onTap:onPlayer,
        borderRadius:BorderRadius.circular(18),
        child:ConstrainedBox(constraints:const BoxConstraints(minHeight:48),child:content),
      )));
  }
}

// On a tight table a distinguishing number is more useful than two equal
// ellipses. The full name remains available to screen readers and on hold.
class _BotSeatName extends StatelessWidget {
  const _BotSeatName({required this.turn,required this.seat});
  final _Turn turn;
  final int seat;
  @override
  Widget build(BuildContext context) {
    final name=turn.name(seat);
    const text=TextStyle(fontWeight:FontWeight.w700,color:ivory,fontSize:14);
    return Tooltip(message:name,excludeFromSemantics:true,child:LayoutBuilder(
      builder:(context,box){
        final short=box.maxWidth<MediaQuery.textScalerOf(context).scale(14)*6;
        return Semantics(label:name,excludeSemantics:true,
          child:FittedBox(fit:BoxFit.scaleDown,child:Text(
            short?msgText('online_match_024',[seat-turn.humans+1]):name,
            key:Key('live-bot-$seat'),style:text,maxLines:1)));
      },
    ));
  }
}

class _DealerMark extends StatelessWidget {
  const _DealerMark();

  @override
  Widget build(BuildContext context) => Semantics(
    label: msgText('live_table_099'),
    child: Padding(
      padding: const EdgeInsets.only(right: 6),
      child: CustomPaint(
        painter: const Dealer(),
        child: SizedBox.square(dimension: 20, child: Center(
          child: Text(msgText('live_table_100'), style: _heading.copyWith(fontSize: 11, color: green)),
        )),
      ),
    ),
  );
}

/// The bid is read from the engine. A special bid keeps its full wording.
class _AuctionLead extends StatelessWidget {
  const _AuctionLead(this.turn,{required this.inline});
  final _Turn turn;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final lead=turn.declarer;
    final caption=turn.phase=='order' ? msgText('contractFloor')
        : lead==null ? msgText('auctionTop') : msgText('live_table_101',[turn.name(lead)]);
    final symbol=_suits.where((s)=>turn.contract=='${turn.target} ${s.label}').firstOrNull;
    final size=inline?18.0:25.0;
    final contract=Semantics(label:gameTerm(turn.contract),excludeSemantics:true,
      child:DecoratedBox(decoration:clayPearl(radius:12),
        child:Padding(padding:EdgeInsets.symmetric(vertical:inline?3:6,horizontal:inline?11:16),
          child:Row(mainAxisSize:MainAxisSize.min,children:[
            Flexible(child:Text(symbol==null ? gameTerm(turn.contract) : '${turn.target}',
              style:TextStyle(color:symbol?.ink??green,fontWeight:FontWeight.w900,fontSize:size))),
            if(symbol!=null)...[
              const SizedBox(width:4),
              CustomPaint(size:Size.square(size),painter:_SuitIcon(symbol)),
            ],
          ]))));
    return Padding(padding:EdgeInsets.symmetric(horizontal:inline?6:14,vertical:inline?3:9),
      child:inline ? Row(children:[
        Expanded(flex:3,child:Text(caption,style:_light)),
        const SizedBox(width:8),
        Flexible(flex:2,child:Align(alignment:Alignment.centerRight,child:contract)),
      ]) : Column(mainAxisSize:MainAxisSize.min,children:[
        Text(caption,style:_light,textAlign:TextAlign.center),
        const SizedBox(height:8),
        contract,
      ]));
  }
}

class _CenterCards extends StatelessWidget {
  const _CenterCards({required this.turn, required this.compact,
    required this.collecting,required this.onCollected,required this.landing,
    required this.take,required this.begin,required this.release,required this.pull});
  final ({int card, Offset from})? landing;
  final _Json? take;
  final _BeginPull? begin;
  final _ReleasePull release;
  final _Pull? pull;
  final bool collecting;
  final VoidCallback onCollected;
  final _Turn turn;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final table = turn.rows('table');
    if(turn.phase=='order' && turn.contract.isNotEmpty){
      return Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
        child:Text(msgText('minimumOrder',[gameTerm(turn.contract)]),
          key:const Key('minimum-order'),style:_heading.copyWith(color:brass),
          textAlign:TextAlign.center));
    }
    final kitty = turn.phase=='play'?const <int>[]:turn.kitty;
    if (turn.phase == 'play') {
      return _TrickPanel(turn:turn,compact:compact,landing:landing,
        collecting:collecting,onCollected:onCollected);
    }
    final declarer = turn.game['declarer'] as int?;
    if (table.isEmpty && kitty.isEmpty && take==null) {
      if(turn.phase=='bid'){
        if(turn.contract.isNotEmpty) return _AuctionLead(turn,inline:compact);
        return Column(mainAxisSize:MainAxisSize.min,children:[
          if(!compact) const CustomPaint(painter:Crest(),size:Size.square(42)),
          Text(msgText(turn.rows('bids').isEmpty ? 'auctionFirst' : 'auctionPassed'),
            style:_heading,textAlign:TextAlign.center),
        ]);
      }
      return Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 8 : 18, horizontal: 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (declarer != null) ...[
            Text(turn.name(declarer),
              style: _light, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
          ],
          if (turn.contract.isEmpty)
            const CustomPaint(painter: Crest(), size: Size.square(36))
          else Text(gameTerm(turn.contract),
            style: _heading.copyWith(fontSize: 24, color: brass),
            textAlign: TextAlign.center),
        ]),
      );
    }

    final cards = table.isEmpty ? kitty : [for (final item in table) item['card'] as int];
    final blind=cards.isEmpty && take!=null;
    final group=Column(mainAxisSize:MainAxisSize.min,children: [
      if (table.isEmpty) Text(msgText('first_lesson_031'), style: _gold),
      LayoutBuilder(builder: (context, box) {
        final width = math.min(compact ? 66.0 : 88.0, (box.maxWidth - 24) / (blind?2:cards.length));
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(mainAxisSize:MainAxisSize.min,mainAxisAlignment: MainAxisAlignment.center, children: [
            if(blind)for(int i=0;i<2;i++)
              CardModel(_card(0),width:width,flip:math.pi),
            for (final (index, id) in cards.indexed)
              SizedBox(width: width, child: Column(children: [
                Semantics(label: _label(id), child: Transform.rotate(
                  angle: (index - (cards.length - 1) / 2) * .145,
                  child: _RevealCard(id: id, index: index, width: width * .94, preferences:turn.preferences),
                )),
                if (table.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Text(turn.name(table[index]['seat']), style: _light,
                    overflow: TextOverflow.ellipsis, maxLines: 1),
                ],
              ])),
          ]),
        );
      }),
    ]);
    if(take==null)return group;
    return Center(child:SizedBox(key:ValueKey((turn.state['_rev'],begin!=null)),
      width:compact?160:204,child:_CardGrip(
      key:const Key('pull-kitty'),action:take!,begin:begin,release:release,
      lifted:pull?.kitty!=null,child:group)));
  }
}

/// Two short fans preserve large tap targets, even with twelve cards.
class _Cards extends StatelessWidget {
  const _Cards({
    super.key,
    required this.ids,
    this.preferences = const TablePreferences(),
    this.playable = const {},
    this.selected,
    this.discards = const [],
    this.compact = false,
    this.dense = false,
    this.reveal = false,
    this.guide = false,
    this.choose,
    this.actions=const {},this.begin,this.release,this.pull,
  });

  final List<int> ids;
  final TablePreferences preferences;
  final Set<int> playable;
  final int? selected;
  final List<int> discards;
  bool _raised(int id) => selected == id || discards.contains(id);
  final bool compact;
  final bool dense;
  final bool reveal;
  final bool guide;
  final void Function(int, bool)? choose;
  final Map<int,_Json> actions;
  final _BeginPull? begin;
  final _ReleasePull? release;
  final _Pull? pull;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final ordered=preferences.arrange(ids);
    final columns = ids.length > 6 ? (ids.length / 2).ceil() : ids.length;
    if (columns == 0) return const SizedBox.shrink();
    // At 320 logical pixels, the six 48 px targets still fit. Suit gaps
    // consume up to 18 px of the side margins, never a card's touch area.
    final cardWidth = math.min(dense ? 48.0 : compact ? 54.0 : 67.0, (box.maxWidth - 32) / columns);
    final rowHeight = cardWidth * 1.46 + (dense ? 13 : 18);
    return Column(children: [
      for (int start = 0; start < ids.length; start += columns)
        SizedBox(height: rowHeight,
          child: _fan(ordered.skip(start).take(columns).toList(), cardWidth, start,
            MediaQuery.disableAnimationsOf(context))),
    ]);
  });

  Widget _fan(List<int> row, double width, int start, bool reduced) {
    final middle = (row.length - 1) / 2;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (final (index, id) in row.indexed) ...[
        if (preferences.spread && index > 0 && row[index-1] ~/ 8 != id ~/ 8)
          const SizedBox(width: 6),
        Semantics(
          label: _label(id),
          button: choose != null,
          enabled: choose == null ? null : playable.contains(id),
          selected: _raised(id),
          child: _CardGrip(
            key: Key('live-card-$id'),
            action:choose==null?null:actions[id],begin:begin,release:release,lifted:pull?.action['card']==id,
            onTap: choose == null ? null : () => choose!(id, playable.contains(id)),
            child: SizedBox(
              width: width, height: double.infinity,
              child: AnimatedAlign(
                alignment: Alignment(0, _raised(id) ? -.88 : .42 + (index - middle).abs() * .1),
                duration: reduced ? Duration.zero : const Duration(milliseconds: 115),
                curve: Curves.easeOutCubic,
                child: AnimatedRotation(
                  turns: _raised(id) ? 0 : (index - middle) * .042 / (2 * math.pi),
                  duration: reduced ? Duration.zero : const Duration(milliseconds: 115),
                  curve: Curves.easeOutCubic,
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      playable.isNotEmpty && !playable.contains(id)
                        ? const Color(0x73092e28) : Colors.transparent, BlendMode.srcATop),
                    child: AnimatedScale(
                      scale: _raised(id) ? 1.07 : 1,
                      duration: reduced ? Duration.zero : const Duration(milliseconds: 115),
                      curve: Curves.easeOutCubic,
                      child: DecoratedBox(
                        key:guide && playable.contains(id) ? Key('coach-card-$id') : null,
                        decoration: BoxDecoration(borderRadius:BorderRadius.circular(7),
                          boxShadow:guide && playable.contains(id)
                            ? const [BoxShadow(color:Color(0xeaffd174),spreadRadius:2,blurRadius:2)] : null),
                        child:reveal
                        ? _RevealCard(id: id, index: start + index, width: width * .95, preferences:preferences)
                        : _face(id, width * .95, reduced),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _face(int id, double width, bool reduced) {
    final card = CardModel(_card(id), width: width, tilt: _raised(id) ? 0 : -.12);
    if (!_raised(id)) {
      if (choose == null || !playable.contains(id) || playable.length == ids.length || guide) return card;
      return Stack(clipBehavior:Clip.none,children:[
        card,
        Positioned(left:width*.25,right:width*.25,bottom:-3,
          child:DecoratedBox(key:Key('legal-mark-$id'),decoration:BoxDecoration(
            color:brass,borderRadius:BorderRadius.circular(2)),
            child:const SizedBox(height:3))),
      ]);
    }
    return Stack(children: [
      card,
      if (!reduced) const Positioned.fill(child: TableLight.glint()),
      if (discards.contains(id)) ...[
        Positioned.fill(child: DecoratedBox(
          key: Key('discard-mark-$id'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: const Color(0xffffbf46), width: 3),
          ),
        )),
        const Positioned(right: 1, top: 1, child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: green),
          child: Padding(padding: EdgeInsets.all(2),
            child: Icon(Icons.check_rounded, color: ivory, size: 16)),
        )),
      ],
    ]);
  }
}
