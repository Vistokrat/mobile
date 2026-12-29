part of 'guide.dart';

/// One late, no-trump trick. The leader is the misère declarer in a catch.
/// The two defenders act in order, and neither can change the other's hand.
class TrickPuzzle {
  const TrickPuzzle(this.id, this._titleKey, this.table, this.hand, {this.partner});

  final String id, _titleKey;
  String get title => msgText(_titleKey);
  final List<String> table, hand;
  final List<String>? partner;

  bool get defending => partner != null;
  bool get allPass => id.startsWith('pass-');
  String get kind => allPass ? msgText('first_lesson_060') : defending ? msgText('practice_tasks_001') : msgText('bid_picker_008');
  String get goal => defending
      ? msgText('practice_tasks_002')
      : allPass
          ? msgText('practice_tasks_003')
          : msgText('practice_tasks_004');

  List<String> options(List<String> moves) {
    if (moves.isEmpty) return hand;
    if (moves.length == 1 && defending) return partner!;
    return const [];
  }

  String owner(int index) => (defending ? [msgText('first_lesson_126'), msgText('first_lesson_128'), msgText('first_lesson_127')] : [msgText('first_lesson_126'), msgText('first_lesson_127'), msgText('first_lesson_128')])[index];

  String winner(List<String> cards) {
    final lead = _card(cards.first).suit;
    return cards.where((id) => _card(id).suit == lead).reduce(
        (a, b) => _card(a).rank.index > _card(b).rank.index ? a : b);
  }

  /// Failure returns a reason, never a new position. In a catch the first
  /// defender cannot undo winning the lead by playing another card later.
  String? mistake(List<String> moves, String id) {
    final cards = options(moves);
    if (!cards.contains(id)) return msgText('practice_tasks_005');
    final lead = _card(table.first).suit;
    if (_card(id).suit != lead && cards.any((card) => _card(card).suit == lead)) {
      final who = moves.isEmpty ? msgText('practice_tasks_006') : msgText('practice_tasks_007');
      return msgText('practice_tasks_008', [who, gameTerm(lead.label)]);
    }
    if (winner([...table, ...moves, id]) != id) return null;
    final current = winner([...table, ...moves]);
    return defending
        ? msgText('practice_tasks_009', [cardMark(id), cardMark(table.first)])
        : msgText('practice_tasks_010', [cardMark(id), cardMark(current)]);
  }
}

const practicePuzzles = [
  TrickPuzzle('avoid-spades', 'practice_tasks_011', ['9♠','8♠'], ['Д♠','7♠','Т♣']),
  TrickPuzzle('catch-clubs', 'practice_tasks_012', ['10♣'], ['8♣','Д♣','7♥'], partner: ['К♣','7♣','Д♠']),
  TrickPuzzle('pass-diamonds', 'config_library_053', ['В♦','10♦'], ['8♥','К♦','9♦']),
  TrickPuzzle('avoid-hearts', 'practice_tasks_013', ['8♥','Д♥'], ['10♥','К♥','7♣']),
  TrickPuzzle('catch-spades', 'practice_tasks_014', ['В♠'], ['7♦','Т♠','10♠'], partner: ['9♠','Д♠','К♣']),
  TrickPuzzle('pass-clubs', 'practice_tasks_015', ['Д♣','9♣'], ['Т♣','7♥','В♣']),
];

// Use a local calendar date projected onto UTC so DST cannot skip a puzzle.
TrickPuzzle dailyPuzzle(DateTime day) {
  final date = DateTime.utc(day.year, day.month, day.day);
  return practicePuzzles[date.difference(DateTime.utc(2026)).inDays % practicePuzzles.length];
}

class _ChallengeMenu extends StatelessWidget {
  const _ChallengeMenu({required this.solved, required this.onSolved});
  final Set<String> solved;
  final ValueChanged<String>? onSolved;

  @override
  Widget build(BuildContext context) {
    final today = dailyPuzzle(DateTime.now());
    final count = practicePuzzles.where((p) => solved.contains(p.id)).length;
    Widget open(TrickPuzzle task, {bool daily = false}) {
      final done = solved.contains(task.id);
      return ListTile(
        key: ValueKey(daily ? 'daily-puzzle' : task.id),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14,vertical: 3),
        leading: Icon(done ? Icons.check_circle_outline_rounded :
            daily ? Icons.wb_sunny_outlined : Icons.style_outlined, color: brass,
            semanticLabel: done ? msgText('practice_tasks_016') : null),
        title: Text(daily ? msgText('practice_tasks_017') : task.title, style: daily ? _gold : null),
        subtitle: Text(daily ? task.title : task.kind),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(
          builder: (_) => _Exercise(task: task, onSolved: done ? null : onSolved),
        )),
      );
    }
    return ClayPlate(
      radius:18,
      child: Column(children: [
        open(today,daily:true),
        const Divider(height:1,color:Color(0x44609983)),
        ExpansionTile(
          title: Text(msgText('practice_tasks_018')),
          subtitle: Text(msgText('practice_tasks_019', [count, practicePuzzles.length])),
          children: [for (final task in practicePuzzles) open(task)],
        ),
      ]),
    );
  }
}

class _Exercise extends StatefulWidget {
  const _Exercise({required this.task, required this.onSolved});
  final TrickPuzzle task;
  final ValueChanged<String>? onSolved;
  @override
  State<_Exercise> createState() => _ExerciseState();
}

class _ExerciseState extends State<_Exercise> {
  final _moves = <String>[];
  bool _credited = false, _alternative = false;
  String? _mistake;
  final _feedback = GlobalKey();
  TrickPuzzle get task => widget.task;

  void _focusResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _feedback.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(target, alignment: .45);
      }
    });
  }

  void _choose(String card) {
    if (task.options(_moves).isEmpty) return;
    setState(() {
      _mistake = task.mistake(_moves, card);
      if (_mistake == null) _moves.add(card);
    });
    if (task.options(_moves).isEmpty && !_credited) {
      _credited = true;
      widget.onSolved?.call(task.id);
    }
    _focusResult();
  }

  @override
  Widget build(BuildContext context) {
    final cards = [...task.table,..._moves];
    final available = task.options(_moves);
    final done = available.isEmpty;
    final second = task.defending && _moves.isNotEmpty;
    final best = task.winner(cards);
    final name = task.owner(cards.indexOf(best));
    final other = done ? task.hand.firstWhere((id) => task.winner([...task.table,id]) == id) : null;
    final shown = _alternative ? [...task.table, other!, ..._moves.skip(1)] : cards;
    final topCard = task.winner(shown);
    return Scaffold(
      appBar: AppBar(title: Text(task.title)),
      body: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14,8,14,24),
        child: _Panel(children: [
          Text(msgText('practice_tasks_020', [task.kind]),style: _gold),
          Text(task.goal, style: _body),
          _Cards(shown, labels: [for (final (i,_) in shown.indexed) task.owner(i)],
            selected: done ? {topCard} : const {}),
          if (!done) ...[
            Text(second ? msgText('practice_tasks_021') : msgText('first_lesson_074'), style: header, key: _feedback),
            _Cards(available,choose:_choose),
            if (_mistake != null)
              Semantics(liveRegion:true,child:Text(_mistake!,
                style:const TextStyle(color:Color(0xffffd6a5),fontSize:16,height:1.4))),
            if (task.defending && !second) ...[
              const Divider(height: 1),
              Text(msgText('practice_tasks_022'), style: muted),
              _Cards(task.partner!),
            ],
          ] else ...[
            Text(_alternative ? msgText('practice_tasks_023') : msgText('practice_tasks_024'), style:header,key:_feedback),
            Text(_alternative
              ? '${msgText('practice_tasks_025', [cardMark(other!), cardMark(_moves.first)])}'
                  '${task.defending ? msgText('practice_tasks_026') : task.allPass ? msgText('practice_tasks_027') : msgText('practice_tasks_028')}'
              : '${msgText('practice_tasks_029', [cardMark(best), name])}'
                  '${task.defending ? msgText('practice_tasks_030') : msgText('practice_tasks_031')}',
              style: _body),
            OutlinedButton(onPressed:()=>setState(()=>_alternative=!_alternative),
              child:Text(_alternative ? msgText('live_table_060') : msgText('practice_tasks_032', [cardMark(other!)]))),
            FilledButton(onPressed:()=>Navigator.pop(context),child:Text(msgText('practice_tasks_033'))),
            TextButton(onPressed:()=>setState((){
              _moves.clear();
              _alternative=false;
              _mistake=null;
            }),child:Text(msgText('practice_tasks_034'))),
          ],
        ]),
      )),
    );
  }
}

// Initial ledger, first all-pass, one zero, no multiplier. The engine
// stores half-points; player-facing values here are whole points/whists.
class _Conventions extends StatelessWidget {
  const _Conventions();
  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text(msgText('practice_tasks_035')),
    expandedCrossAxisAlignment:CrossAxisAlignment.start,
    childrenPadding:EdgeInsets.only(bottom:16),
    children:[
      Text(msgText('practice_tasks_036'), style:_gold),
      SizedBox(height:8),
      Text(msgText('practice_tasks_037'), style:_body),
      SizedBox(height:14),
      Text(msgText('engine_types_001'), style:_gold),
      Text(msgText('practice_tasks_038'), style:muted),
      SizedBox(height:12),
      Text(msgText('engine_types_002'), style:_gold),
      Text(msgText('practice_tasks_039'), style:muted),
      SizedBox(height:12),
      Text(msgText('engine_types_003'), style:_gold),
      Text(msgText('practice_tasks_040'), style:muted),
      SizedBox(height:12),
      Text(msgText('practice_tasks_041'), style:_gold),
      Text(msgText('practice_tasks_042'), style:muted),
    ],
  );
}
