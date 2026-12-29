import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'clay_switch.dart';
import 'package:flutter/services.dart';

import 'deck.dart';
import 'scores.dart' show whists;

typedef _Json = Map<String, dynamic>;
bool _isPass(Object? label) => label is String &&
    const {'пас', 'пас втёмную', 'пас втемную', 'pass', 'blind pass', 'pass blind'}
      .contains(label.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '));
const _serif = TextStyle(
  fontFamily: 'Lora', color: ivory, fontSize: 21,
  fontVariations: [FontVariation('wght', 560)],
);
const _gold = TextStyle(color: brass, fontSize: 14, fontWeight: FontWeight.w700);
const _note = TextStyle(color: Color(0xffc7e0d5), fontSize: 13, height: 1.4);
const _error = TextStyle(color: Color(0xffffb3ac), height: 1.4);
List<String> get _suits => [msgText('bid_picker_001'), msgText('bid_picker_002'), msgText('bid_picker_003'), msgText('bid_picker_004'), msgText('bid_picker_005')];
List<String> get _ranks => ['7', '8', '9', '10', msgText('deck_001'), msgText('deck_002'), msgText('deck_003'), msgText('deck_004')];
Map<String,String> get _actions => {
  'bid': msgText('first_lesson_024'), 'kitty': msgText('first_lesson_031'), 'order': msgText('reference_005'), 'whist': msgText('first_lesson_053'),
  'card': msgText('secretary_001'), 'winner': msgText('scores_021'), 'ruling': msgText('secretary_002'),
};

String _cardLabel(int id) => '${_ranks[id % 8]} ${_suits[id ~/ 8]}';

// SQLite ledger entries are half-units. Only decimal .0 or .5 is representable.
int? _parsePoints(String text) {
  final s = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^-?\d{1,9}(?:\.[05])?$').hasMatch(s)) return null;
  final value = int.parse(s.split('.').first) * 2;
  if (!s.endsWith('.5')) return value;
  return value + (s.startsWith('-') ? -1 : 1);
}

String _points(int value) => displayDecimal((value / 2).toStringAsFixed(value.isEven ? 0 : 1));

Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 6),
  child: Text(text, style: _gold),
);

Widget _choices<T>(Map<T,String> values, T current, ValueChanged<T> select,
    {String? prefix}) => Wrap(
  spacing: 6, runSpacing: 4, children: [
    for (final option in values.entries)
      ChoiceChip(
        key: prefix == null ? null : Key('$prefix-${option.key}'),
        label: Text(option.value),
        selected: current == option.key,
        showCheckmark: false,
        selectedColor: brass,
        labelStyle: choiceStyle(current == option.key),
        onSelected: (_) => select(option.key),
      ),
  ],
);

enum _Page { result, journal, import, corrections }

class Secretary extends StatefulWidget {
  const Secretary({
    super.key,
    this.summary,
    this.onScore,
    required this.state,
    required this.send,
    required this.busy,
  });
  final Widget? summary;
  final VoidCallback? onScore;
  final Map<String,dynamic> state;
  final ValueChanged<Map<String,dynamic>> send;
  final bool busy;

  @override
  State<Secretary> createState() => _SecretaryState();
}

class _SecretaryState extends State<Secretary> {
  _Page _page = _Page.result;
  bool _quick = true;
  int? _focusedSeat;
  int? _edit;
  final _scroll = ScrollController();
  final _eventLabel = TextEditingController();
  late List<TextEditingController> _tricks, _penalties;
  late Map<String,TextEditingController> _paper;
  String _kind = 'play', _finish = 'played', _action = 'bid';
  late int _declarer, _seat, _level;
  int _suit = 0, _kitty = 0, _multiplier = 1;
  int? _card;
  bool _returned = false, _shared = false, _noKitty = false;
  final List<int> _whist = [];
  final Set<int> _darkPassers = {};
  String? _message;
  String? _pending;

  _Json get _state => widget.state;
  _Json get _rules => _state['rules'];
  List<String> get _names => (_state['names'] as List).cast<String>();
  List<_Json> get _draft => (_state['draft'] as List).cast<_Json>();
  bool get _allPassed {
    final events = _edit == null ? _draft : (_history[_edit!]['actions'] as List? ?? const []);
    final passed = events.where((a) => a['type'] == 'bid' && _isPass(a['label']))
        .map((a) => a['seat']).toSet();
    return _active.isNotEmpty && _active.every(passed.contains);
  }
  List<_Json> get _history => (_state['history'] as List).cast<_Json>();
  int get _count => _names.length;
  bool get _closed => _state['closed'] == true;
  int get _dealer => _edit == null ? _state['dealer'] : _history[_edit!]['dealer'];
  List<int> get _active => _edit == null
    ? (_state['active'] as List).cast<int>()
    : [for (int i = 1; i <= 3 && i <= _count; i++) (_dealer + i) % _count];
  String _name(int seat) => _names[seat];
  int get _floor {
    if (_edit != null) return 6;
    final starts = (_rules['starts'] as List).cast<int>();
    final int stage = _state['ledger']['stage'];
    return starts[stage.clamp(0,starts.length - 1)];
  }

  bool get _fourTerms => _count==4 || (_count>4 && _rules['book_014']!=true);
  bool get _played => _finish == 'played' || _finish == 'agreed';
  bool _checkTen=false;
  bool get _tenChoice => _kind=='play' && _level==10 &&
    _rules['profile']=='gdansk' && _rules['book_014']==true;
  bool get _allowWhist => _tenChoice ? !_checkTen : (_level!=10 || _rules['whist_ten']==true);
  bool get _showWhist => _kind == 'play' && (_played || _finish == 'half') &&
    _allowWhist;
  bool get _forced => _level == 6 &&
    ((_rules['stalingrad'] == true && _suit == 0) || _multiplier > 1);
  List<int> get _receivers => [
    ..._active,
    if (_count >= 4 && _kind == 'pass' && _rules['reveal_pass'] == true) _dealer,
  ];
  List<int> get _defense {
    final active = _active;
    final pos = active.indexOf(_declarer);
    return [for (int i = 1; i < active.length; i++) active[(pos + i) % active.length]];
  }
  List<int> get _eligible {
    final defenders = _defense;
    if (_returned) {
      return [
        if (_level < 8) ...(_rules['return_half'] == true ? defenders : [defenders.first]),
        if (_count >= 4) _dealer,
      ];
    }
    if (_finish == 'half' && _rules['return_half'] != true) return [defenders.last];
    return defenders;
  }
  Map<String,String> get _endings => {
    'played': msgText('secretary_003'),
    'agreed': msgText('secretary_004'),
    if (_kind == 'play') ...{
      if (!_forced && _allowWhist)
        'conceded': _count == 2 ? msgText('first_lesson_051') : msgText('scores_017'),
      if (!_forced && _level <= 7) 'half': msgText('scores_018'),
      if (_rules['escape'] > 0) 'escape': msgText('config_library_052', [_rules['escape']]),
    },
  };
  Map<int,String> get _premiums => {
    0: msgText('config_library_033'),
    if (_count >= 3 && _rules['kitty_bonus'] == true &&
        (_rules['profile'] != 'nk' || _count == 3) &&
        (_rules['profile'] != 'gdansk' || _fourTerms))
      ...{1:msgText('secretary_005'), 2:msgText('secretary_006'), 3:msgText('secretary_007')},
    if (_count >= 3 && _rules['reject_kitty'] == true &&
        (_fourTerms || !['nk','gdansk'].contains(_rules['profile'])))
      -1: msgText('secretary_008'),
  };

  @override
  void initState() {
    super.initState();
    _tricks = List.generate(_count, (_) => TextEditingController());
    _penalties = List.generate(_count, (_) => TextEditingController());
    _paper = {};
    _reset();
  }

  void _disposeFields() {
    for (final field in [..._tricks, ..._penalties, ..._paper.values]) {
      field.dispose();
    }
  }

  @override
  void dispose() {
    _disposeFields();
    _eventLabel.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Secretary oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.state;
    final changedTurn = _state['deal'] != old['deal'] || _state['closed'] != old['closed'] ||
        (_state['segments'] as List).length != (old['segments'] as List).length;
    if ((old['names'] as List).length != _count) {
      _disposeFields();
      _tricks = List.generate(_count, (_) => TextEditingController());
      _penalties = List.generate(_count, (_) => TextEditingController());
      _paper = {};
      _reset();
      return;
    }
    if (changedTurn) {
      _reset();
    } else if (_pending != null && _state['_rev'] != old['_rev']) {
      if (_pending == 'event' || _pending == 'undo') {
        _afterEvent((old['draft'] as List).cast<_Json>());
      } else {
        _reset();
      }
    }
    if (!widget.busy) _pending = null;
  }

  void _reset() {
    _edit = null;
    _focusedSeat = null;
    _page = _closed ? _Page.corrections : _Page.result;
    _declarer = _active.first;
    _seat = _active.first;
    _action = 'bid';
    _card = null;
    _eventLabel.clear();
    _pending = null;
    _message = null;
    _kind = 'play';
    _finish = 'played';
    _checkTen=false;
    _level = _floor;
    _suit = 0;
    _kitty = 0;
    _multiplier = 1;
    _darkPassers.clear();
    _shared = _returned = _noKitty = false;
    _whist.clear();
    if (_forced) _whist.addAll(_defense);
    for (final controller in [..._tricks, ..._penalties]) {
      controller.clear();
    }
    if (_draft.isNotEmpty) {
      for(final card in _draft){
        if(card['type']=='card' && card['kind']!=null){
          _kind=card['kind'];
          _suit=_kind=='play'?card['suit']:0;
          _whist.clear();
          if(_kind=='play' && _forced)_whist.addAll(_defense);
          break;
        }
      }
      _afterEvent(const []);
      if (_allPassed) {
        _kind = 'pass';
        _whist.clear();
      }
    }
    _top();
  }

  void _top() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _navigate(_Page page) {
    FocusScope.of(context).unfocus();
    setState(() {
      _message = null;
      _page = page;
      if (page == _Page.import) _fillPaper();
    });
    _top();
  }

  void _send(_Json command) {
    if (widget.busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = command['op'];
      _message = null;
    });
    widget.send(command);
  }

  void _fail(String text) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _message = text);
  }

  void _update(VoidCallback change) {
    setState(() {
      _message = null;
      final forcedWhist = _showWhist && _forced;
      final wasPassOut = _kind == 'pass';
      change();
      if(_kind!='pass'){
        _darkPassers.clear();
        if(wasPassOut || _multiplier>2)_multiplier=1;
      }else{
        _multiplier=1<<_darkPassers.length;
      }
      if (!_endings.containsKey(_finish)) _finish = 'played';
      if (_kind == 'pass' || (_kind == 'play' && _level < 9)) _noKitty = false;
      if (_kind != 'play' || _noKitty) _kitty = 0;
      if (_kind != 'misere') _shared = false;
      if (!_showWhist || _forced || !_played) _returned = false;
      // Mandatory defenders were selected by the rules, not by the scorer.
      if (!_showWhist || (forcedWhist && !_forced)) _whist.clear();
      final options = _eligible;
      _whist.removeWhere((i) => !options.contains(i));
      _whist.sort((a,b) => options.indexOf(a).compareTo(options.indexOf(b)));
      if (_forced && _showWhist) {
        _whist..clear()..addAll(_defense);
      }
      if (_finish == 'half' && _whist.length > 1) _whist.clear();
    });
  }

  void _load(int index) {
    final entry = _history[index];
    final _Json row = entry['result'];
    _edit = index;
    _focusedSeat = null;
    _kind = row['kind']=='redeal'?'play':row['kind'];
    _finish = row['kind']=='redeal'?'played':row['finish'];
    _suit = _kind == 'play' ? row['suit'] : 0;
    _level = row['kind'] == 'play' ? row['level'] : 6;
    _declarer = _kind == 'pass'||row['kind']=='redeal' ? _active.first : row['declarer'];
    _checkTen=_tenChoice && _played && (row['whist'] as List).isEmpty;
    _whist..clear()..addAll((row['whist'] as List).cast<int>());
    if (_allPassed && _kind != 'pass') {
      _kind = 'pass';
      _finish = 'played';
      _whist.clear();
    }
    _kitty = row['kitty'];
    _multiplier = row['multiplier'];
    _darkPassers..clear()..addAll((row['dark_passers'] as List? ?? []).cast<int>());
    _returned = row['returned'];
    _shared = row['shared'];
    _noKitty = row['no_kitty'];
    for (var i = 0; i < _count; i++) {
      _tricks[i].text = _played ? '${row['tricks'][i]}' : '';
      _penalties[i].text = _points(entry['penalties'][i]);
    }
    _navigate(_Page.result);
  }

  void _submit() {
    final totals = List.filled(_count, 0);
    if (_played) {
      for (final seat in _receivers) {
        final problem=_trickIssue(seat);
        if(problem!=null)return _fail(problem);
      }
      final left = _remaining;
      if(left<0){
        return _fail(msgText('secretary_009'));
      }
      final missing = _missing;
      if(missing.length==1 && !_active.contains(missing.single) && left>2){
        return _fail(msgText('secretary_010', [_name(missing.single)]));
      }
      for (final seat in _receivers) {
        // Keep the inferred value out of the draft. Cancelling the preview
        // must allow a different distribution without clearing the last field.
        final value = missing.length==1 && seat==missing.single
            ? left : int.tryParse(_tricks[seat].text);
        if (value == null || value < 0 || value > 10) {
          return _fail(msgText('secretary_011'));
        }
        totals[seat] = value;
      }
      if (totals.fold(0, (a,b) => a+b) != 10) {
        return _fail(msgText('secretary_009'));
      }
    }
    if (_showWhist && _whist.isEmpty) return _fail(msgText('secretary_012'));
    final penalties = <int>[];
    for (final field in _penalties) {
      final value = field.text.isEmpty ? 0 : _parsePoints(field.text);
      if (value == null || value < 0 || value > 200) {
        return _fail(msgText('secretary_013'));
      }
      penalties.add(value);
    }
    _send({
      'op': _edit == null ? 'record' : 'correct',
      if (_edit != null) 'index': _edit,
      'penalties': penalties,
      'row': {
        'kind': _kind, 'finish': _finish, 'declarer': _declarer,
        'level': _kind == 'play' ? _level : 0,
        'suit': _kind == 'play' ? _suit : 4,
        'tricks': totals, 'whist': List.of(_whist), 'kitty': _kitty,
        'shared': _shared, 'no_kitty': _noKitty, 'returned': _returned,
        'multiplier': _multiplier,
        if(_darkPassers.isNotEmpty)'dark_passers':_darkPassers.toList(),
      },
    });
  }

  Widget _number(String key, String title, TextEditingController field, {bool points = false}) {
    return TextField(
      key: Key(key),
      controller: field,
      textAlign:points?TextAlign.start:TextAlign.center,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      keyboardType: TextInputType.numberWithOptions(decimal: points, signed: points),
      textInputAction: TextInputAction.next,
      inputFormatters: points ? null : [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(2),
      ],
      onChanged: (_) => setState(() => _message = null),
      decoration: InputDecoration(
        labelText: title, isDense: true,
        floatingLabelBehavior:points?FloatingLabelBehavior.auto:FloatingLabelBehavior.always,
        contentPadding:points?null:const EdgeInsets.symmetric(vertical:13,horizontal:8),
        enabledBorder:const OutlineInputBorder(borderSide:BorderSide(color:Color(0x889bc7b9))),
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _switch(String title, bool value, ValueChanged<bool> select) {
    return ClaySwitchTile(
      contentPadding: EdgeInsets.zero, dense: true,
      title: Text(title), value: value, onChanged: (v) => _update(() => select(v)),
    );
  }

  String? _trickIssue(int seat){
    final limit = seat==_dealer && !_active.contains(seat) ? 2 : 10;
    final value = int.tryParse(_tricks[seat].text);
    if(value==null || value<=limit)return null;
    return msgText('secretary_014', [_name(seat), limit]);
  }

  int get _remaining => 10 - _receivers.fold<int>(0,
    (sum,seat) => sum + (int.tryParse(_tricks[seat].text) ?? 0));
  List<int> get _missing => _receivers.where((i) => _tricks[i].text.isEmpty).toList();

  List<Widget> _quickTricks() {
    final seats = _receivers;
    final left = _remaining;
    final missing = _missing;
    final remainingSeat = missing.length == 1 ? missing.single : null;
    final invalidKitty = remainingSeat != null && !_active.contains(remainingSeat) && left > 2;
    final inferred = left < 0 || invalidKitty ? null : remainingSeat;
    final first = _kind == 'pass' ? seats.first : _declarer;
    final current = seats.contains(_focusedSeat) ? _focusedSeat! : first;
    final limit = _active.contains(current) ? 10 : 2;

    void choose(int? count) => _update(() {
      _tricks[current].text = count?.toString() ?? '';
      final empty = _missing;
      _focusedSeat = count != null && empty.length>1 ? empty.first : current;
    });

    Widget seatButton(int i) {
      final selected = current == i;
      final amount = inferred == i ? '$left' : _tricks[i].text;
      final name = _active.contains(i) ? _name(i) : msgText('secretary_015', [_name(i)]);
      return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),
        child:Semantics(selected:selected,child:TextButton(
          key:Key('sec-seat-count-$i'),
          style:TextButton.styleFrom(
            padding:const EdgeInsets.symmetric(vertical:8,horizontal:4),
            foregroundColor:selected?green:ivory,
            backgroundColor:selected?brass:const Color(0xff103f36),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13))),
          onPressed:()=>_update(()=>_focusedSeat=i),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text(name,maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center),
            Text(amount.isEmpty?'–':amount,key:Key('sec-count-$i'),
              style:TextStyle(fontSize:21,fontWeight:FontWeight.w800,
                color:!selected && inferred==i?brass:null)),
          ]),
        )),
      ));
    }

    Widget keyButton(int n) {
      final clear = n == 11;
      return Expanded(child:Padding(padding:const EdgeInsets.all(2),
        child:TextButton(
          key:Key(clear?'sec-erase':'sec-digit-$n'),
          style:TextButton.styleFrom(padding:EdgeInsets.zero,
            minimumSize:const Size(0,44),foregroundColor:ivory,
            backgroundColor:const Color(0xff164b41),
            disabledBackgroundColor:const Color(0xff0a322d),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(11))),
          onPressed:clear ? (_tricks[current].text.isEmpty?null:()=>choose(null))
            : n>limit?null:()=>choose(n),
          child:clear ? Icon(Icons.backspace_outlined,size:19,
            semanticLabel:msgText('secretary_016'))
            : Text('$n',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
        )));
    }

    return [
      _heading(msgText('live_table_097', [_name(current)])),
      if (seats.length == 4) ...[
        Row(children:seats.take(2).map(seatButton).toList()),
        const SizedBox(height:4),
        Row(children:seats.skip(2).map(seatButton).toList()),
      ] else Row(children:seats.map(seatButton).toList()),
      const SizedBox(height:6),
      for(final start in [0,6])
        Row(children:[for(int n=start;n<start+6;n++)keyButton(n)]),
      const SizedBox(height:6),
      Semantics(liveRegion:true,child:Text(
        left<0?msgText('secretary_017', [-left]):
        invalidKitty?msgText('secretary_018'):
        inferred!=null?msgText('secretary_019', [_name(inferred), left]):
        missing.isEmpty && left==0?msgText('secretary_020'):
        msgText('secretary_021'),
        style:left<0 || invalidKitty ? _error : _note)),
    ];
  }

  List<Widget> _trickInputs() {
    final seats = _receivers;
    final left = _remaining;
    final missing = _missing;
    return [
      _heading(msgText('secretary_022')),
      Row(children:[for(int k=0;k<10;k++)Expanded(child:Container(
        height:5,margin:const EdgeInsets.fromLTRB(2,0,2,10),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(4),
          color:left<0?const Color(0xffffb3ac):k<10-left?brass:const Color(0xff316355))))]),
      for (final i in seats)...[
        Container(
          margin:const EdgeInsets.only(bottom:8),
          padding: const EdgeInsets.fromLTRB(12,5,0,5),
          decoration:BoxDecoration(
            color:_trickIssue(i)==null?const Color(0xff103f36):const Color(0xff50242a),
            borderRadius:BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(_name(i),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),
              if (i == _dealer && !_active.contains(i))
                Text(msgText('first_lesson_031'), style: _note),
            ])),
            IconButton(tooltip:msgText('secretary_023'),icon:const Icon(Icons.remove_circle_outline),
              onPressed:(int.tryParse(_tricks[i].text)??0)<=0?null:
                ()=>_update(()=>_tricks[i].text='${int.parse(_tricks[i].text)-1}')),
            SizedBox(width: 68, child: _number('sec-tricks-$i',msgText('secretary_024'),_tricks[i])),
            IconButton(tooltip:msgText('secretary_025'),icon:const Icon(Icons.add_circle_outline),
              color:brass,onPressed:left<=0 || (i==_dealer&&!_active.contains(i)&&(int.tryParse(_tricks[i].text)??0)>=2)
                ?null:()=>_update(()=>_tricks[i].text='${(int.tryParse(_tricks[i].text)??0)+1}')),
          ]),
        ),
        if(_trickIssue(i) case final String error)
          if(_message!=error)Semantics(liveRegion:true,child:Text(error,style:_error)),
      ],
      if (left < 0 && !seats.any((i)=>_trickIssue(i)!=null)) Text(msgText('secretary_017', [-left]), style: _error)
      else if(left<0)const SizedBox.shrink()
      else if (missing.length == 1 &&
          (_active.contains(missing.single)||left<=2))
        TextButton(
          onPressed: () => _update(() => _tricks[missing.single].text = '$left'),
          child: Text(msgText('secretary_019', [_names[missing.single], left])),
        )
      else Text(missing.isEmpty && left == 0 ? msgText('secretary_020') : msgText('live_table_025', [left]),style: _note),
    ];
  }

  List<Widget> _result() {
    final eligible = _eligible;
    final endings=_endings;
    final details = !_quick || _edit!=null || _draft.isNotEmpty;
    return [
      if (_edit != null)
        Text(msgText('secretary_026', [_state['deal'] - _history.length + _edit]),style: _gold),
      if(_edit==null && _draft.isEmpty)
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,
          children:[
            Text(_quick?msgText('secretary_027'):msgText('secretary_028'),style:_gold),
            TextButton.icon(key:const Key('sec-mode'),
              onPressed:(){
                FocusScope.of(context).unfocus();
                setState((){_quick=!_quick;_focusedSeat=null;_message=null;});
              },
              icon:Icon(_quick?Icons.tune_rounded:Icons.bolt_rounded,size:18),
              label:Text(_quick?msgText('secretary_029'):msgText('secretary_027'))),
          ])
      else _heading(msgText('secretary_030')),
      _choices({if (!_allPassed) 'play':msgText('secretary_031'),if (!_allPassed && _floor <= 8) 'misere':msgText('bid_picker_008'),'pass':msgText('first_lesson_060')},
        _kind,(v) => _update(() {_kind = v;_focusedSeat=null;}),prefix:'sec-kind'),
      if (_kind != 'pass') ...[
        _heading(msgText('secretary_032')),
        _choices({for (final i in _active) i:_name(i)}, _declarer,
          (v) => _update(() {
            if (v != _declarer) _whist.clear();
            _declarer = v;
            _focusedSeat = null;
          }), prefix:'sec-player'),
      ],
      if (_kind == 'play') ...[
        _heading(msgText('secretary_031')),
        _choices({for (var i = _floor; i <= 10; i++) i:'$i'}, _level,
          (v) => _update(() { _level = v; _returned = false; }),prefix:'sec-level'),
        _choices({for (final (i,s) in _suits.indexed) i:s}, _suit,
          (v) => _update(() => _suit = v),prefix:'sec-suit'),
      ],
      if (_rules['blind'] == true && (details || _multiplier!=1)) ...[
        _heading(msgText('secretary_033')),
        if(_kind=='pass') ...[
          Text(msgText('secretary_034', [_multiplier])),
          Wrap(spacing:6,children:[for(final s in _active)
            FilterChip(label:Text(_name(s)),selected:_darkPassers.contains(s),
              labelStyle:choiceStyle(_darkPassers.contains(s)),
              onSelected:(on)=>_update((){if(on){_darkPassers.add(s);}else{_darkPassers.remove(s);}}))]),
        ] else _choices(const {1:'×1',2:'×2'},_multiplier,
          (v) => _update(() => _multiplier = v)),
      ],
      if ((details || _noKitty) && _rules['no_kitty_misere'] == true &&
          (_kind == 'misere' || (_kind == 'play' && _level >= 9)))
        _switch(msgText('secretary_035'), _noKitty, (v) => _noKitty = v),
      if ((details || _shared) && _kind == 'misere' && _count >= 4 && (_fourTerms || !['nk','gdansk'].contains(_rules['profile'])) && _rules['shared_misere'] == true)
        _switch(msgText('secretary_036'), _shared, (v) => _shared = v),
      if ((details || _kitty!=0) && _kind == 'play' && !_noKitty && _premiums.length > 1) ...[
        ExpansionTile(tilePadding:EdgeInsets.zero,initiallyExpanded:_kitty!=0,
          title:Text(_kitty==0?msgText('game_config_008'):msgText('secretary_037', [_premiums[_kitty]])),
          children:[_choices(_premiums,_kitty,(v) => _update(() => _kitty = v))]),
      ],
      if(_tenChoice)...[
        _heading(msgText('secretary_038')),
        _choices({false:msgText('secretary_039'),true:msgText('secretary_040')},_checkTen,
          (v)=>_update(()=>_checkTen=v),prefix:'sec-ten'),
      ],
      if (details || _finish != 'played' || endings.containsKey('conceded')) ...[
        _heading(msgText('secretary_041')),
        _choices(details ? endings : {
          for(final e in endings.entries)
            if(e.key=='played' || e.key=='conceded' || e.key==_finish)e.key:e.value,
        },_finish,(v) => _update(() => _finish = v),prefix:'sec-finish'),
      ],
      if (_showWhist) ...[
        _heading(_finish == 'half' ? msgText('secretary_042') : msgText('secretary_012')),
        if ((details || _returned) && _count > 2 && _played && !_forced && (_level < 8 || _count >= 4))
          _switch(msgText('secretary_043'),_returned,(v) {
            _returned = v;
            _whist.clear();
          }),
        Wrap(spacing: 6, children: [
          for (final i in eligible)
            FilterChip(
              key: Key('sec-whist-$i'),
              label: Text('${_whist.contains(i) ? "№${_whist.indexOf(i)+1}  " : ""}${_name(i)}'),
              selected: _whist.contains(i),
              labelStyle: choiceStyle(_whist.contains(i)),
              onSelected: _forced ? null : (on) => _update(() {
                if (_finish == 'half' || _returned) _whist.clear();
                if (on) { _whist.add(i); } else { _whist.remove(i); }
              }),
            ),
        ]),
      ],
      if (_played) ...(details?_trickInputs():_quickTricks()),
      if (_rules['penalties'] == true && (details || _penalties.any((p)=>p.text.isNotEmpty)))
        ExpansionTile(title:Text(msgText('secretary_044')),tilePadding:EdgeInsets.zero,
          children:[
            for (var i = 0; i < _count; i++)
              Padding(padding:const EdgeInsets.only(bottom:12),
                child:_number('sec-penalty-$i',_name(i),_penalties[i],points:true)),
          ]),
      _button('sec-submit',_edit == null ? msgText('secretary_045') : msgText('secretary_046'),_submit),
      if(!details)Text(msgText('secretary_047'),style:_note),
    ];
  }

  void _afterEvent(List<_Json> old) {
    final events = _draft;
    final winners = events.where((a) => a['type'] == 'winner').toList();
    for (int i = 0; i < _count; i++) {
      final before = old.where((a) => a['type'] == 'winner' && a['seat'] == i).length;
      final after = winners.where((a) => a['seat'] == i).length;
      final current = int.tryParse(_tricks[i].text);
      if (current == null || current == before || current < after) {
        _tricks[i].text = after != 0 || winners.length == 10 ? '$after' : '';
      }
    }
    _card = null;
    _eventLabel.clear();
    _message = null;
    if (events.isEmpty) {
      _seat = _active.first;
      _action = 'bid';
      return;
    }
    final last = events.last;
    final int i = last['seat'];
    final at = _active.indexOf(i);
    _action = last['type'];
    if (_action == 'winner') {
      final indicator=_kind=='pass' && _rules['reveal_pass']==true && _count>2 && winners.length<=2;
      _seat = at < 0 || indicator ? _active.first : i;
      if(last['auto']==true || events.any((a)=>a['type']=='card')) _action='card';
    } else if (_action == 'card' || _action == 'bid' || _action == 'whist') {
      _seat = _active[(at + 1) % _active.length];
      if(_action=='bid'){
        final passed=events.where((a)=>a['type']=='bid'&&_isPass(a['label'])).map((a)=>a['seat']).toSet();
        for(int k=1;k<=_active.length;k++){
          final next=_active[(at+k)%_active.length];
          if(!passed.contains(next)){_seat=next;break;}
        }
        if(passed.length==_active.length){_kind='pass';_whist.clear();_action='winner';_seat=_active.first;}
      }
      if (_action == 'card' && events.reversed.takeWhile((a) => a['type'] != 'winner')
          .where((a) => a['type'] == 'card').length == _active.length) {
        _action = 'winner';
      }
    } else {
      _seat = i;
    }
  }

  String _describe(_Json e) {
    final info = e['type'] == 'card' ? _cardLabel(e['card']) : e['label'] == null || e['type']=='ruling' ? e['label'] : gameTerm(e['label']);
    return '${_name(e['seat'])}  ·  ${_actions[e['type']]}${info == null ? "" : " · $info"}';
  }

  void _append() {
    final raw = _eventLabel.text.trim();
    final label = const ['bid','order','whist','kitty'].contains(_action) ? actionLabel(raw) : raw;
    if (_action == 'card' && _card == null) return _fail(msgText('secretary_048'));
    if (!['winner','card'].contains(_action) && label.isEmpty) return _fail(msgText('secretary_049'));
    _send({'op':'event','event':{
      'seat': _seat, 'type': _action,
      if (_action == 'card') ...{'card': _card,'kind':_kind,'suit':_kind=='play'?_suit:4},
      if (!['winner','card'].contains(_action)) 'label': label,
    }});
  }

  List<Widget> _journal() {
    final seats = [..._active, if (_count >= 4 && !['card','bid'].contains(_action)) _dealer];
    final used = _draft.where((e) => e['type'] == 'card').map((e) => e['card']).toSet();
    final count = _draft.where((e) => e['type'] == 'winner').length;
    final quick = switch (_action) {
      'bid' => ['Пас','Здесь','Мизер'],
      'whist' => ['Вист','Пас','Полвиста','В светлую','Втёмную'],
      'order' => ['Мизер','Распасы'],
      'kitty' => ['Взят','Отказ'],
      _ => <String>[],
    };
    return [
      _heading(msgText('secretary_054', [count])),
      if(_action=='card')Text('${msgText('secretary_055', [_kind=="play"?_suits[_suit]:_kind=="pass"?msgText('secretary_056'):msgText('bid_picker_009')])}'
        '${msgText('secretary_057')}',style:_gold),
      if(_action=='card')Text(msgText('secretary_058'),style:_note),
      if (_draft.isNotEmpty) ...[
        const Divider(),
        Text(_describe(_draft.last),style:_gold),
        Align(alignment:Alignment.centerLeft,child:TextButton.icon(
          key:const Key('sec-undo'),onPressed:() => _send({'op':'undo'}),
          icon:const Icon(Icons.undo),label:Text(msgText('secretary_059')),
        )),
      ],
      _heading(msgText('secretary_060')),
      _choices(_actions,_action,(v) => _update(() {
        _action = v;
        if (['card','bid'].contains(v) && !_active.contains(_seat)) _seat = _active.first;
        _eventLabel.clear();
        _card = null;
      }),prefix:'sec-type'),
      _heading(msgText('secretary_061')),
      _choices({for (final i in seats) i:_name(i)},_seat,(i) => _update(() => _seat = i),prefix:'sec-seat'),
      const SizedBox(height:12),
      if (_action == 'card')
        for (int suit = 0; suit < 4; suit++)
          Wrap(spacing:4,children:[
            for (int id = suit * 8; id < suit * 8 + 8; id++)
              ChoiceChip(key:Key('sec-card-$id'),
                label:Text(_cardLabel(id)),
                selected:_card == id,showCheckmark:false,
                labelStyle:choiceStyle(_card == id),
                onSelected:used.contains(id) ? null : (on) => _update(() => _card = on ? id : null)),
          ])
      else if (_action != 'winner') ...[
        TextField(key:const Key('sec-label'),controller:_eventLabel,maxLength:100,
          decoration:InputDecoration(labelText:msgText('secretary_062'),border:OutlineInputBorder())),
        if (quick.isNotEmpty) Wrap(spacing:6,children:[
          for(final tag in quick) ActionChip(label:Text(gameTerm(tag)),onPressed:() => _eventLabel.text=gameTerm(tag)),
        ]),
      ],
      _button('sec-add',msgText('secretary_063'),_append),
      TextButton(onPressed:() => _navigate(_Page.result),child:Text(msgText('secretary_064'))),
      if (_draft.isNotEmpty)
        ExpansionTile(title:Text(msgText('secretary_065', [_draft.length])),tilePadding:EdgeInsets.zero,
          children:[for (final e in _draft.reversed)
            ListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text(_describe(e)))]),
      if(_draft.any((a)=>a['type']=='ruling'))
        OutlinedButton(onPressed:()=>_send({'op':'record','row':{
          'kind':'redeal','finish':'void','tricks':List.filled(_count,0),'multiplier':1},
          'penalties':List.filled(_count,0)}),child:Text(msgText('secretary_066'))),
    ];
  }

  void _fillPaper() {
    final _Json ledger = _state['ledger'];
    void put(String id, int value) {
      (_paper[id] ??= TextEditingController()).text = _points(value);
    }
    for (int i = 0; i < _count; i++) {
      put('pool-$i',ledger['pool'][i]);
      put('mountain-$i',ledger['mountain'][i]);
      for (int j = 0; j < _count; j++) {
        if (i != j) put('whists-$i-$j',ledger['whists'][i][j]);
      }
    }
  }

  void _import() {
    final entries = <String,int>{};
    for (final item in _paper.entries) {
      final value = _parsePoints(item.value.text);
      if (value == null || (!item.key.startsWith('mountain-') && value < 0)) {
        return _fail(msgText('secretary_067'));
      }
      entries[item.key] = value;
    }
    _send({
      'op':'import',
      'pool':[for(int i=0;i<_count;i++) entries['pool-$i']!],
      'mountain':[for(int i=0;i<_count;i++) entries['mountain-$i']!],
      'whists':[
        for(int i=0;i<_count;i++)
          [for (int j=0;j<_count;j++) i == j ? 0 : entries['whists-$i-$j']!],
      ],
    });
  }

  List<Widget> _paperForm() => [
    _heading(msgText('secretary_068')),
    Text(msgText('secretary_069'),style:_note),
    for (var i = 0; i < _count; i++) ...[
      _heading(_name(i)),
      Row(children:[
        Expanded(child:_number('sec-pool-$i',msgText('config_library_036'),_paper['pool-$i']!,points:true)),
        const SizedBox(width:8),
        Expanded(child:_number('sec-mountain-$i',msgText('online_068'),_paper['mountain-$i']!,points:true)),
      ]),
      for (var j = 0; j < _count; j++)
        if (i != j)
          Padding(padding:const EdgeInsets.only(top:10),
            child:_number('sec-whists-$i-$j',msgText('secretary_070', [_name(j)]),_paper['whists-$i-$j']!,points:true)),
      const Divider(height:24),
    ],
    _button('sec-apply-import',msgText('secretary_071'),_import),
  ];

  List<Widget> _corrections() => [
    _heading(msgText('secretary_072')),
    if (_history.isEmpty)
      Text(msgText('secretary_073'),style:_note)
    else Text(msgText('secretary_074'),style:_note),
    for (final (i,entry) in _history.indexed.toList().reversed)
      ListTile(
        key: Key('sec-edit-$i'),
        contentPadding:EdgeInsets.zero,
        title:Text(msgText('secretary_075', [_state['deal'] - _history.length + i, _short(entry['result'])])),
        subtitle: Text(msgText('scores_016', [_name(entry['dealer'])])),
        trailing:const Icon(Icons.edit_outlined,color:brass),
        onTap:() => _load(i),
      ),
  ];

  String _short(_Json row) => switch(row['kind']) {
    'redeal'=>msgText('scores_004'),
    'misere' => msgText('bid_picker_008'),
    'pass' => msgText('first_lesson_060'),
    _ => '${row['level']} ${_suits[row['suit']]}',
  };

  Widget _button(String key, String title, VoidCallback action) => Padding(
    padding: const EdgeInsets.symmetric(vertical:12),
    child: Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (_message != null)
        Semantics(liveRegion:true,child:Padding(padding:const EdgeInsets.only(bottom:8),
          child:Text(_message!,style:_error))),
      FilledButton(
        key:Key(key),onPressed:widget.busy ? null : action,
        style:FilledButton.styleFrom(backgroundColor:brass,foregroundColor:green,
          minimumSize:const Size(0,48)),
        child:Text(title,style:const TextStyle(fontWeight:FontWeight.w800)),
      ),
    ]),
  );

  Widget _balances(List balances) => Padding(
    padding:const EdgeInsets.only(top:10),
    child:Material(
      color:const Color(0xff103f36),borderRadius:BorderRadius.circular(14),
      child:InkWell(key:const Key('sec-score'),onTap:widget.onScore,
        borderRadius:BorderRadius.circular(14),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Expanded(child:Text(msgText('online_066'),style:_gold)),
              Icon(Icons.chevron_right_rounded,color:brass),
            ]),
            for(final i in _names.asMap().keys)
              Row(children:[
                Expanded(child:Text(_name(i),maxLines:1,overflow:TextOverflow.ellipsis)),
                Flexible(child:Align(alignment:Alignment.centerRight,
                  child:FittedBox(fit:BoxFit.scaleDown,child:Text(
                  '${balances[i]>0?"+":""}${whists(balances[i])}',
                  style:TextStyle(fontWeight:FontWeight.bold,
                    color:balances[i]<0?const Color(0xffffb3ac):ivory))))),
              ]),
            const SizedBox(height:4),
            Text(msgText('secretary_076'),style:_note),
          ]),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final waiting = [
      for (int i=0;i<_count;i++)
        if (i != _dealer && !_active.contains(i)) _name(i),
    ];
    return AbsorbPointer(absorbing:widget.busy,child:Align(
      alignment:Alignment.topCenter,
      child:ConstrainedBox(
        constraints: const BoxConstraints(maxWidth:620),
        child:SingleChildScrollView(
          controller:_scroll,
          keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
          padding:const EdgeInsets.fromLTRB(16,12,16,24),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,
              spacing:8,children:[
              Text(_edit != null ? msgText('secretary_077') : _closed ? msgText('secretary_078') : msgText('application_036', [_state['deal']]),style:_serif),
              if(_edit==null && !_closed && _rules['target']!=null && !['nk','gdansk'].contains(_rules['profile']))
                Text(msgText('secretary_079', [_rules['target']]),style:_gold),
            ]),
            const SizedBox(height:6),
            if(!_closed)Text(msgText('secretary_080', [_name(_dealer), _name(_active.first)]),style:_note),
            if (waiting.isNotEmpty) Text(msgText('secretary_081', [waiting.join("   ")]),style:_note),
            if(!_closed && _page==_Page.result && _edit==null &&
                widget.onScore!=null && _history.isNotEmpty && _state['balances'] is List)
              _balances(_state['balances']),
            if (_edit != null)
              TextButton(onPressed:() => setState(_reset),child:Text(msgText('secretary_082')))
            else if (_page == _Page.result && !_closed)
              Wrap(spacing:10,children:[
                TextButton.icon(key:const Key('sec-event'),
                  onPressed:() => _navigate(_Page.journal),icon:const Icon(Icons.list_alt),
                  label:Text(_draft.isEmpty?msgText('secretary_083'):msgText('secretary_084', [_draft.length]))),
                if (_draft.isEmpty && _history.isEmpty)
                  TextButton.icon(key:const Key('sec-import'),onPressed:() => _navigate(_Page.import),
                    icon:const Icon(Icons.note_alt_outlined),label:Text(msgText('secretary_085'))),
                if (_draft.isEmpty && _history.isNotEmpty)
                  TextButton.icon(key:const Key('sec-correct'),onPressed:() => _navigate(_Page.corrections),
                    icon:const Icon(Icons.edit_outlined),label:Text(msgText('secretary_086'))),
              ])
            else if (!_closed)
              Align(alignment:Alignment.centerLeft,child:TextButton.icon(
                key:const Key('sec-back'),
                onPressed:() => _navigate(_Page.result),icon:const Icon(Icons.arrow_back),
                label:Text(msgText('secretary_087')))),
            const Divider(height:12,color:Color(0x44e6c286)),
            if (_closed && _edit == null) ...[
              if(widget.summary!=null)widget.summary!,
              if(_history.isNotEmpty)ExpansionTile(
                title:Text(msgText('secretary_072')),tilePadding:EdgeInsets.zero,
                children:_corrections().skip(1).toList()),
            ] else ...switch (_page) {
              _Page.result => _result(),
              _Page.import => _paperForm(),
              _Page.corrections => _corrections(),
              _Page.journal => _journal(),
            },
          ]),
        ),
      ),
    ));
  }
}
