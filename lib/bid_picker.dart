part of 'live_table.dart';

const _suitMarks = {
  'пики': '♠', 'трефы': '♣', 'бубны': '♦', 'червы': '♥', 'БК': 'БК',
};

/// Local selection only. Submit the engine's original action, never a derived ID.
class _BidPicker extends StatefulWidget {
  const _BidPicker({
    required this.header,
    required this.special,
    required this.cells,
    required this.pass,
    required this.order,
    required this.onSubmit,
  });

  final List<Widget> header;
  final List<Widget> special;
  final Map<(String, String), _Json> cells;
  final _Json? pass;
  final bool order;
  final ValueChanged<_Json> onSubmit;

  @override
  State<_BidPicker> createState() => _BidPickerState();
}

class _BidPickerState extends State<_BidPicker> {
  late (String, String) _selection = widget.cells.keys.first;

  void _level(String value) {
    final sameSuit = (value, _selection.$2);
    setState(() {
      _selection = widget.cells.containsKey(sameSuit)
          ? sameSuit
          : widget.cells.keys.firstWhere((key) => key.$1 == value);
    });
  }

  Widget _choice(String key, String title, String label, bool active,
      VoidCallback? onTap, {bool red = false}) {
    final foreground = red
        ? (active ? const Color(0xffa51b3b) : const Color(0xffff9aab))
        : (active ? green : ivory);
    final symbol = _suits.where((suit) => key == 'bid-strain-${suit.label}').firstOrNull;
    return Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: DecoratedBox(
        decoration: active
            ? clayPearl(radius: 40)
            : claySurface(radius: 40, inset: onTap == null),
        child: Semantics(
          selected: active,
          child: FilledButton(
            key: Key(key),
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 8),
              minimumSize: const Size(0, 48),
              animationDuration: Duration.zero,
              elevation: 0,
              shadowColor: Colors.transparent,
              backgroundColor: Colors.transparent,
              foregroundColor: foreground,
              disabledBackgroundColor: Colors.transparent,
              disabledForegroundColor: const Color(0xff7b9b91),
            ),
            onPressed: onTap,
            child: symbol != null
                ? Semantics(label: label, child: CustomPaint(
                    size: const Size.square(22),
                    painter: _SuitIcon(symbol,
                      onTap == null ? const Color(0xff7b9b91) : foreground)))
                : FittedBox(fit: BoxFit.scaleDown,
              child: Text(title, semanticsLabel: label,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final (level, suit) = _selection;
    final action = widget.cells[_selection]!;
    final label = action['label'] as String;
    final verb = widget.order ? msgText('bid_picker_006') : msgText('bid_picker_007');
    final bid = level == 'Мизер' ? msgText('bid_picker_009') : '$level${gameTerm(_suitMarks[suit]!)}';
    final pass = widget.pass;
    final levels = [
      for (final value in const ['6', '7', '8', '9', '10', 'Мизер'])
        _choice('bid-level-$value', value == 'Мизер' ? msgText('bid_picker_010') : value,
          gameTerm(value), level == value, widget.cells.keys.any((key) => key.$1 == value)
              ? () => _level(value) : null),
    ];
    final submit = DecoratedBox(
      decoration: claySurface(radius: 40, gold: true),
      child: FilledButton(
        key: Key('live-action-${action['id']}'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          shape: const StadiumBorder(),
          elevation: 0,
          shadowColor: Colors.transparent,
          backgroundColor: Colors.transparent,
          foregroundColor: green,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        ),
        onPressed: () {
          if (mounted && identical(widget.cells[_selection], action)) {
            widget.onSubmit(action);
          }
        },
        child: Text('$verb $bid', semanticsLabel: '$verb ${gameTerm(label)}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      ),
    );
    final choices = <Widget>[
      ...widget.header,
      if (label.endsWith(' втёмную'))
        Padding(padding: EdgeInsets.only(bottom: 8),
          child: Text(msgText('bid_picker_012'), style: _gold, textAlign: TextAlign.center)),
      if (MediaQuery.sizeOf(context).height >= 650)
        Padding(padding:const EdgeInsets.fromLTRB(6,0,6,6),child:Text(msgText('auctionLevel'),style:_light)),
      LayoutBuilder(builder: (context, size) {
        // Each choice has a 48 dp hit target and 2 dp of padding on either side.
        if (size.maxWidth >= levels.length * (kMinInteractiveDimension + 4) &&
            MediaQuery.textScalerOf(context).scale(18) <= 23) {
          return Row(children: levels);
        }
        return Column(children: [
          Row(children: levels.take(3).toList()),
          const SizedBox(height: 4),
          Row(children: levels.skip(3).toList()),
        ]);
      }),
      if (MediaQuery.sizeOf(context).height >= 650)
        Padding(padding:const EdgeInsets.fromLTRB(6,10,6,6),
          child:Text(level=='Мизер' ? msgText('live_table_010') : msgText('auctionSuit'),style:_light))
      else const SizedBox(height:8),
      Row(children: [
        for (final entry in _suitMarks.entries)
          _choice('bid-strain-${entry.key}', gameTerm(entry.value),
            entry.key == 'БК' ? msgText('bid_picker_013') : gameTerm(entry.key), suit == entry.key,
            widget.cells.containsKey((level, entry.key))
                ? () => setState(() => _selection = (level, entry.key)) : null,
            red: entry.key == 'червы' || entry.key == 'бубны'),
      ]),
      ...widget.special,
      const SizedBox(height: 8),
    ];
    final actions = Row(children: [
        if (pass != null) ...[
          Expanded(flex: 2, child: DecoratedBox(
            decoration: claySurface(radius: 40),
            child: OutlinedButton(
              key: const Key('bid-pass'),
              style: OutlinedButton.styleFrom(
                foregroundColor: ivory,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                elevation: 0,
                shadowColor: Colors.transparent,
                backgroundColor: Colors.transparent,
                minimumSize: const Size(0, 54),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              ),
              onPressed: () => widget.onSubmit(pass),
              child: Text(gameTerm(pass['label'] as String), textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          )),
          const SizedBox(width: 10),
        ],
        Expanded(flex: 3, child: submit),
      ]);
    // Keep the actual bid and pass available even when long names or a clock
    // make the sheet scroll. A very short split-screen can scroll as a whole.
    return LayoutBuilder(builder: (context, size) {
      if (size.maxHeight < 200) {
        return ListView(shrinkWrap: true, children: [...choices, actions]);
      }
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: ListView(shrinkWrap: true, children: choices)),
        const SizedBox(height: 6),
        actions,
      ]);
    });
  }
}
