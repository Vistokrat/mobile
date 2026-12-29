part of 'guide.dart';

class FirstLesson extends StatefulWidget {
  const FirstLesson({
    super.key,
    required this.progress,
    required this.onSave,
    required this.onStart,
    required this.onSkip,
    this.onLanguage,
  });

  final Map<String, dynamic> progress;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final Future<void> Function() onStart;
  final Future<void> Function() onSkip;
  final Future<void> Function(String)? onLanguage;

  @override
  State<FirstLesson> createState() => _FirstLessonState();
}

// Each choice carries its own explanation. Only a successful move reveals
// the whole trick. The quiz uses the same controls without teaching cues.
typedef _Choice = ({String label, String why});

class _Situation {
  const _Situation(this.title, this.scene, this.question, this.choices,
      {required this.correct, this.cards = const [], this.caption, this.play = false});

  final String title, scene, question;
  final List<_Choice> choices;
  final int correct;
  final List<String> cards;
  final String? caption;
  final bool play;
}

List<_Situation> get _basics => [
  _Situation(
    msgText('first_lesson_001'),
    msgText('first_lesson_002'),
    msgText('first_lesson_003'),
    [
      (label: 'Т♠', why: msgText('first_lesson_005')),
      (label: '7♥', why: msgText('first_lesson_006')),
    ],
    correct: 0, cards: ['К♠', '10♠'], caption: msgText('first_lesson_008'), play: true,
  ),
  _Situation(
    msgText('first_lesson_009'),
    msgText('first_lesson_010'),
    msgText('first_lesson_011'),
    [
      (label: msgText('first_lesson_012'), why: msgText('first_lesson_013')),
      (label: msgText('first_lesson_014'), why: msgText('first_lesson_015')),
    ],
    correct: 1,
  ),
  _Situation(
    msgText('first_lesson_016'),
    msgText('first_lesson_017'),
    msgText('first_lesson_018'),
    [
      (label: 'К♥', why: msgText('first_lesson_020')),
      (label: '7♦', why: msgText('first_lesson_021')),
    ],
    correct: 1, cards: ['Т♣', '8♣'], caption: msgText('first_lesson_023'), play: true,
  ),
  _Situation(
    msgText('first_lesson_024'),
    msgText('first_lesson_025'),
    msgText('first_lesson_026'),
    [
      (label: msgText('first_lesson_027'), why: msgText('first_lesson_028')),
      (label: msgText('first_lesson_029'), why: msgText('first_lesson_030')),
    ],
    correct: 0,
  ),
  _Situation(
    msgText('first_lesson_031'),
    msgText('first_lesson_032'),
    msgText('first_lesson_033'),
    [
      (label: msgText('first_lesson_034'), why: msgText('first_lesson_035')),
      (label: msgText('first_lesson_036'), why: msgText('first_lesson_037')),
    ],
    correct: 1, cards: ['Д♥', '10♣'], caption: msgText('first_lesson_039'),
  ),
  _Situation(
    msgText('first_lesson_040'),
    msgText('first_lesson_041'),
    msgText('first_lesson_042'),
    [
      (label: msgText('first_lesson_043'), why: msgText('first_lesson_044')),
      (label: msgText('first_lesson_045'), why: msgText('first_lesson_046')),
    ],
    correct: 0, cards: ['7♠', 'Т♠', 'Т♣', '7♣'], caption: msgText('first_lesson_047'),
  ),
  _Situation(
    msgText('first_lesson_048'),
    msgText('first_lesson_049'),
    msgText('first_lesson_050'),
    [
      (label: msgText('first_lesson_051'), why: msgText('first_lesson_052')),
      (label: msgText('first_lesson_053'), why: msgText('first_lesson_054')),
    ],
    correct: 1,
  ),
  _Situation(
    msgText('bid_picker_008'),
    msgText('first_lesson_055'),
    msgText('first_lesson_056'),
    [
      (label: '7♣', why: msgText('first_lesson_057')),
      (label: 'В♣', why: msgText('first_lesson_059')),
    ],
    correct: 0, cards: ['10♣', '9♣'], caption: msgText('bid_picker_013'), play: true,
  ),
  _Situation(
    msgText('first_lesson_060'),
    msgText('first_lesson_061'),
    msgText('first_lesson_062'),
    [
      (label: msgText('first_lesson_063'), why: msgText('first_lesson_064')),
      (label: msgText('first_lesson_065'), why: msgText('first_lesson_066')),
    ],
    correct: 1,
  ),
  _Situation(
    msgText('first_lesson_067'),
    msgText('first_lesson_068'),
    msgText('first_lesson_069'),
    [
      (label: msgText('first_lesson_070'), why: msgText('first_lesson_071')),
      (label: msgText('first_lesson_072'), why: msgText('first_lesson_073')),
    ],
    correct: 0,
  ),
];

List<_Situation> get _quiz => [
  _Situation(
    msgText('first_lesson_074'),
    msgText('first_lesson_075'),
    msgText('first_lesson_076'),
    [
      (label: 'К♠', why: msgText('first_lesson_077')),
      (label: '8♦', why: msgText('first_lesson_078')),
      (label: 'Т♥', why: msgText('first_lesson_080')),
    ],
    correct: 1, cards: ['Д♦', '10♦'], caption: msgText('first_lesson_082'), play: true,
  ),
  _Situation(
    msgText('first_lesson_083'),
    msgText('first_lesson_084'),
    msgText('first_lesson_085'),
    [
      (label: 'Т♦', why: msgText('first_lesson_087')),
      (label: 'Д♠', why: msgText('first_lesson_089')),
      (label: '9♣', why: msgText('first_lesson_090')),
    ],
    correct: 2, cards: ['Т♥', 'К♥'], caption: msgText('first_lesson_091'), play: true,
  ),
  _Situation(
    msgText('first_lesson_092'),
    msgText('first_lesson_093'),
    msgText('first_lesson_094'),
    [
      (label: msgText('first_lesson_095'), why: msgText('first_lesson_096')),
      (label: msgText('first_lesson_097'), why: msgText('first_lesson_098')),
      (label: msgText('first_lesson_099'), why: msgText('first_lesson_100')),
    ],
    correct: 0,
  ),
  _Situation(
    msgText('first_lesson_101'),
    msgText('first_lesson_102'),
    msgText('first_lesson_103'),
    [
      (label: 'К♥', why: msgText('first_lesson_104')),
      (label: '9♦', why: msgText('first_lesson_105')),
      (label: '7♥', why: msgText('first_lesson_106')),
    ],
    correct: 2, cards: ['Д♥', 'В♥'], play: true,
  ),
  _Situation(
    msgText('first_lesson_108'),
    msgText('first_lesson_109'),
    msgText('first_lesson_110'),
    [
      (label: msgText('first_lesson_070'), why: msgText('first_lesson_111')),
      (label: msgText('first_lesson_072'), why: msgText('first_lesson_112')),
      (label: msgText('first_lesson_113'), why: msgText('first_lesson_114')),
    ],
    correct: 1,
  ),
];

List<_Situation> get _journey => [..._basics, ..._quiz];
List<String> get _review => [
  msgText('first_lesson_115'),
  msgText('first_lesson_116'),
  msgText('first_lesson_117'),
  msgText('first_lesson_118'),
  msgText('first_lesson_119'),
];

class _Checkpoint {
  const _Checkpoint({this.step = 0, this.answer, this.retry = false, this.attempts = const []});

  final int step;
  final int? answer;
  final bool retry;
  // Only completed questions are recorded. 2 means at least one retry.
  final List<int> attempts;

  bool get finished => step == _journey.length;
  bool get inQuiz => step >= _basics.length && !finished;
  bool get solved => !finished && answer == _journey[step].correct;

  _Checkpoint choose(int index) {
    final success = index == _journey[step].correct;
    return _Checkpoint(
      step: step, answer: index, retry: retry || !success,
      attempts: inQuiz && success ? [...attempts, retry ? 2 : 1] : attempts,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1, 'step': step, 'answer': answer, 'retry': retry, 'attempts': [...attempts],
  };

  // Reject partial or inconsistent snapshots instead of giving credit for
  // skipped questions. The saved answer also restores its explanation.
  static _Checkpoint? restore(Map<String, dynamic> data) {
    if (data.isEmpty) return const _Checkpoint();
    final step = data['step'];
    final answer = data['answer'];
    final retry = data['retry'];
    final attempts = data['attempts'];
    if (data['version'] != 1 || step is! int || step < 0 || step > _journey.length ||
        retry is! bool || attempts is! List || attempts.length > _quiz.length ||
        attempts.any((a) => a is! int || (a != 1 && a != 2))) {
      return null;
    }
    if (answer != null && (answer is! int || step == _journey.length ||
        answer < 0 || answer >= _journey[step].choices.length)) {
      return null;
    }
    final saved = _Checkpoint(
      step: step, answer: answer, retry: retry, attempts: List<int>.from(attempts),
    );
    if ((answer == null && retry) || (answer != null && !saved.solved && !retry)) {
      return null;
    }
    final earlier = step < _basics.length ? 0 : step - _basics.length;
    final scored = saved.inQuiz && saved.solved;
    if (attempts.length != earlier + (scored ? 1 : 0) ||
        (scored && attempts.last != (retry ? 2 : 1))) {
      return null;
    }
    return saved;
  }
}

class _FirstLessonState extends State<FirstLesson> {
  final _scroll = ScrollController();
  final _notice = GlobalKey();
  late _Checkpoint _page;
  bool _busy = false;
  bool _unsaved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final saved = _Checkpoint.restore(widget.progress);
    if (saved == null) {
      _error = msgText('first_lesson_120');
    }
    _page = saved ?? const _Checkpoint();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showNotice() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _unsaved) return;
      final notice = _notice.currentContext;
      if (notice != null) {
        Scrollable.ensureVisible(notice, alignment: 0.4);
      }
    });
  }

  Future<void> _changeLanguage(String code) async {
    if (_busy || code == displayLanguage || widget.onLanguage == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onLanguage!(code);
    } catch (_) {
      if (mounted) setState(() => _error = msgText('player_hub_002'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(_Checkpoint next) async {
    if (_busy) return;
    final newStep = _page.step != next.step;
    setState(() {
      _page = next;
      _busy = true;
      _error = null;
      _unsaved = false;
    });
    if (newStep || next.solved) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else {
      _showNotice();
    }
    try {
      await widget.onSave(next.toJson());
    } catch (_) {
      if (!mounted) return;
      _unsaved = true;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave({required bool start}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (start ? widget.onStart() : widget.onSkip());
    } catch (_) {
      if (!mounted) return;
      _error = start
          ? msgText('first_lesson_121')
          : msgText('first_lesson_122');
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _blocked => _busy || _unsaved;

  String get _section {
    if (_page.finished) return msgText('first_lesson_123');
    if (_page.inQuiz) return msgText('first_lesson_124', [_page.step - _basics.length + 1, _quiz.length]);
    return msgText('first_lesson_125', [_page.step + 1, _basics.length]);
  }

  Widget _primary(String label, VoidCallback action) => FilledButton(
    onPressed: _blocked ? null : action,
    style: FilledButton.styleFrom(
      backgroundColor: brass, foregroundColor: green, minimumSize: const Size(0, 54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
    ),
    child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  Widget _table(_Situation task) {
    final played = task.play && _page.solved;
    return DecoratedBox(
      decoration: claySurface(radius:22,inset:true),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(spacing: 8, children: [
          if (task.caption != null) Text(task.caption!, style: _gold, textAlign: TextAlign.center),
          _Cards(
            [...task.cards, if (played) task.choices[task.correct].label],
            labels: task.play ? [msgText('first_lesson_126'), msgText('first_lesson_127'), if (played) msgText('first_lesson_128')] : null,
          ),
        ]),
      ),
    );
  }

  Widget _answers(_Situation task) {
    final current = _page;
    void choose(int index) {
      if (_blocked || current != _page || current.solved) return;
      _save(current.choose(index));
    }
    if (task.play) {
      return Wrap(
        alignment: WrapAlignment.center, spacing: 8, runSpacing: 10,
        children: [
          for (final (i, option) in task.choices.indexed)
            _HandChoice(option.label, onTap: _blocked ? null : () => choose(i)),
        ],
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
      for (final (i, option) in task.choices.indexed)
        OutlinedButton(
          onPressed: _blocked ? null : () => choose(i),
          style: OutlinedButton.styleFrom(
            foregroundColor: ivory, backgroundColor: const Color(0x66092e28),
            minimumSize: const Size(0, 52), side: const BorderSide(color: brass),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          child: Text(option.label, style: _body, textAlign: TextAlign.center),
        ),
    ]);
  }

  Widget _feedback(_Situation task) => Semantics(
    key: _notice, liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _page.solved ? green : const Color(0xff493821),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        Text(_page.solved ? msgText('first_lesson_129') : msgText('first_lesson_130'), style: _gold),
        Text(task.choices[_page.answer!].why, style: _body),
      ]),
    ),
  );

  List<Widget> _exercise() {
    final current = _page;
    final task = _journey[current.step];
    final next = current.step + 1;
    return [
      Semantics(header: true, child: Text(task.title, style: header)),
      if (!current.solved) Text(task.scene, style: _body),
      if (task.cards.isNotEmpty) _table(task),
      if (!current.solved)
        Text(task.question, style: _body.copyWith(fontWeight: FontWeight.w700)),
      if (current.answer != null) _feedback(task),
      if (!current.solved)
        _answers(task)
      else
        _primary(
          next == _journey.length ? msgText('first_lesson_131') : next == _basics.length ? msgText('first_lesson_132') : msgText('first_lesson_133'),
          () {
            if (current == _page) _save(_Checkpoint(step: next, attempts: current.attempts));
          },
        ),
    ];
  }

  List<Widget> _result() => [
    const Icon(Icons.check_circle_outline_rounded, color: brass, size: 56),
    Text(msgText('first_lesson_134'), style: header, textAlign: TextAlign.center),
    Text(msgText('first_lesson_135', [firstTryCount(_page.attempts), _quiz.length]),
      style: _gold.copyWith(fontSize: 18), textAlign: TextAlign.center),
    const _Cards(['К♠', '10♠', 'Т♠']),
    if (_page.attempts.contains(2))
      _Panel(children:[
        Text(msgText('first_lesson_136'),style:_gold),
        for (final (index, attempt) in _page.attempts.indexed)
          if (attempt==2) Text(_review[index],style:_body),
      ]),
    Text(msgText('first_lesson_137'),
      style: _body),
    Text(msgText('first_lesson_138'), style: muted),
    _primary(msgText('first_lesson_139'), () => _leave(start: true)),
    TextButton(onPressed: _blocked ? null : () => _save(_Checkpoint(step: _basics.length)),
      child: Text(msgText('first_lesson_140'), style: _gold, textAlign: TextAlign.center)),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: green,
    body: CustomPaint(
      painter: const Felt(ornament: false),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 8, 4),
                child: Row(children: [
                  Expanded(child: Text(_section, style: _gold)),
                  Flexible(child: Align(alignment: Alignment.centerRight, child: TextButton(
                    onPressed: _busy ? null : () => _leave(start: false),
                    style: TextButton.styleFrom(foregroundColor: ivory, minimumSize: const Size(0, 48)),
                    child: Text(_page.step == 0 ? msgText('first_lesson_141') : msgText('first_lesson_142'), textAlign: TextAlign.center),
                  ))),
                ]),
              ),
              LinearProgressIndicator(
                color: brass, backgroundColor: const Color(0xff23534a),
                value: _busy ? null : (_page.step + (_page.solved ? 1 : 0)) / _journey.length,
                semanticsLabel: _busy ? msgText('first_lesson_143') : _section,
              ),
              Expanded(child: LayoutBuilder(builder:(context,box)=>SingleChildScrollView(
                controller: _scroll,
                child: ConstrainedBox(constraints:BoxConstraints(minHeight:box.maxHeight),
                  child:Padding(padding:const EdgeInsets.fromLTRB(18,20,18,32),
                  child:Align(alignment:const Alignment(0,-0.25),
                  child:Column(mainAxisSize:MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16,
                  children: [
                    if (_page.step == 0 && widget.onLanguage != null)
                      Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                        for (final language in languageNames.entries)
                          ChoiceChip(
                            key: Key('lesson-language-${language.key}'),
                            showCheckmark: false,
                            label: Text(language.value),
                            labelStyle: choiceStyle(displayLanguage == language.key),
                            selected: displayLanguage == language.key,
                            onSelected: _busy ? null : (_) => _changeLanguage(language.key),
                          ),
                      ]),
                    if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: _gold)),
                    if (_unsaved) ...[
                      Semantics(liveRegion: true, child: Text(
                        msgText('first_lesson_144'),
                        style: _body)),
                      FilledButton(onPressed: _busy ? null : () => _save(_page),
                        child: Text(msgText('first_lesson_145'), textAlign: TextAlign.center)),
                    ],
                    if (_page.finished) ..._result() else ..._exercise(),
                  ],
                )))),
              ))),
            ]),
          ),
        ),
      ),
    ),
  );
}

class _HandChoice extends StatelessWidget {
  const _HandChoice(this.id, {required this.onTap});
  final String id;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = _card(id);
    final rank = switch (card.rank) {
      Rank.ace => msgText('first_lesson_146'), Rank.king => msgText('first_lesson_147'), Rank.queen => msgText('first_lesson_148'),
      Rank.jack => msgText('first_lesson_149'), _ => card.rank.mark,
    };
    final suit = switch (card.suit) {
      Suit.spade => msgText('first_lesson_150'), Suit.heart => msgText('first_lesson_151'),
      Suit.club => msgText('first_lesson_152'), Suit.diamond => msgText('first_lesson_153'),
    };
    return OutlinedButton(
      key: ValueKey('lesson-$id'),
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: ivory, backgroundColor: const Color(0x66092e28),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: const BorderSide(color: Color(0x779bc7b9)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, spacing: 9, children: [
        CardModel(card, width: 70, tilt: 0),
        Text('$rank $suit', textAlign: TextAlign.center),
      ]),
    );
  }
}
