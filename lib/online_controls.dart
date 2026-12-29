part of 'online.dart';

const _voteTitle = TextStyle(
  color: ivory, fontSize: 21, height: 1.2, fontWeight: FontWeight.w700,
);
Map<String,String> get _voteNames => {
  'pause': msgText('online_019'),
  'end': msgText('online_021'),
  'round': msgText('online_020'),
};

String _endNote(Data state) => state['game'] == null
    ? msgText('online_controls_001')
    : msgText('online_controls_002');

/// A panel inside the table route cannot outlive a vote or a room. Polling
/// continues while it is visible. The server alone can release the table.
class _TablePanel extends StatelessWidget {
  const _TablePanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xbb001512),
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 410),
          child: Material(
            color: _panel,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: Color(0xff467767)),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(padding: const EdgeInsets.all(18), child: child),
          ),
        ),
      ),
    ),
  );
}

class _Countdown extends StatelessWidget {
  const _Countdown(this.milliseconds, this.limit);
  final int milliseconds;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final seconds = (milliseconds / 1000).ceil();
    final display = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Semantics(
      label: msgText('online_controls_003', [seconds]),
      excludeSemantics: true,
      child: Row(children: [
        Expanded(child: LinearProgressIndicator(
          value: (milliseconds / (limit * 1000)).clamp(0, 1),
          color: brass,
          backgroundColor: green,
          borderRadius: BorderRadius.circular(4),
          minHeight: 6,
        )),
        const SizedBox(width: 14),
        Text(display, style: const TextStyle(
          fontSize: 20, color: brass, fontWeight: FontWeight.bold,
          fontFeatures: [FontFeature.tabularFigures()],
        )),
      ]),
    );
  }
}

class _PauseNotice extends StatelessWidget {
  const _PauseNotice({required this.milliseconds});
  final int milliseconds;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.pause_circle_outline_rounded, color: brass, size: 44),
      const SizedBox(height: 12),
      Text(msgText('online_controls_004'), style: _voteTitle),
      const SizedBox(height: 12),
      _Countdown(milliseconds, 90),
      const SizedBox(height: 12),
      Text(msgText('online_controls_005'), style: _small, textAlign: TextAlign.center),
    ],
  );
}

class _Ballot extends StatelessWidget {
  const _Ballot({super.key, required this.vote, required this.state, required this.onCast});
  final Data vote;
  final Data state;
  final ValueChanged<bool>? onCast;

  @override
  Widget build(BuildContext context) {
    final kind = vote['kind'] as String;
    final mine = vote['mine'] as String;
    final names = state['names'] as List;
    final by = vote['by'] as int;
    final proposal = by == state['viewer'] ? msgText('online_controls_006') : msgText('online_controls_007', [names[by]]);
    final label = switch (kind) {
      'round' => msgText('online_controls_008'),
      'end' => msgText('online_controls_009'),
      _ => msgText('online_controls_010'),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(msgText('online_controls_011'), style: _voteTitle)),
        const SizedBox(height: 6),
        _Countdown(vote['leftMs'] as int, 30),
        const SizedBox(height: 12),
        Text('$proposal $label.', style: const TextStyle(color: ivory, fontSize: 17)),
        if (kind == 'end') ...[
          const SizedBox(height: 8),
          Text(_endNote(state), style: _small),
        ],
        if (kind == 'round') ...[
          const SizedBox(height: 12),
          Text(msgText('live_table_024'), style: _small),
          for (final (seat, total) in (vote['tricks'] as List).indexed)
            if ((state['active'] as List).contains(seat) || total != 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text(names[seat], style: const TextStyle(color: ivory))),
                  Text('$total', style: const TextStyle(color: brass, fontWeight: FontWeight.bold)),
                ]),
              ),
        ],
        const SizedBox(height: 16),
        Text(msgText('online_controls_012', [vote['yes'], vote['needed'], vote['no']]), style: _small),
        if (kind != 'pause')
          Text(msgText('online_controls_013'), style: _small),
        const SizedBox(height: 16),
        if (mine.isEmpty)
          _DecisionButtons(
            left: msgText('online_controls_014'), right: msgText('online_controls_015'),
            onLeft: onCast == null ? null : () => onCast!(false),
            onRight: onCast == null ? null : () => onCast!(true),
          )
        else
          Text(mine == 'yes' ? msgText('online_controls_016') : msgText('online_controls_017'),
            textAlign: TextAlign.center, style: const TextStyle(color: brass, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class _DecisionButtons extends StatelessWidget {
  const _DecisionButtons({required this.left, required this.right, required this.onLeft, required this.onRight});
  final String left, right;
  final VoidCallback? onLeft, onRight;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.end,
    spacing: 10,
    overflowSpacing: 8,
    children: [
      OutlinedButton(
        onPressed: onLeft,
        style: OutlinedButton.styleFrom(
          foregroundColor: ivory,
          minimumSize: const Size(110, 50),
          side: const BorderSide(color: Color(0xff87a99e)),
        ),
        child: Text(left),
      ),
      FilledButton(
        onPressed: onRight,
        style: FilledButton.styleFrom(
          foregroundColor: green, backgroundColor: brass,
          minimumSize: const Size(110, 50),
        ),
        child: Text(right),
      ),
    ],
  );
}

class _Proposal extends StatefulWidget {
  const _Proposal({
    super.key,
    required this.kind,
    required this.state,
    required this.onCancel,
    required this.onConfirm,
  });

  final String kind;
  final Data state;
  final VoidCallback onCancel;
  final ValueChanged<List<int>?>? onConfirm;

  @override
  State<_Proposal> createState() => _ProposalState();
}

class _ProposalState extends State<_Proposal> {
  late final _won = (widget.state['game']['tricks'] as List).cast<int>();
  late final _totals = [..._won];
  int get _remaining => 10 - _totals.fold<int>(0, (a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    final round = widget.kind == 'round';
    final pause = widget.kind == 'pause';
    final voters = widget.state['humans'] as int? ?? (widget.state['names'] as List).length;
    final needed = voters ~/ 2 + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${_voteNames[widget.kind]}?', style: _voteTitle),
        const SizedBox(height: 12),
        if (pause)
          Text('${msgText('online_controls_018', [needed, voters])}'
              '${msgText('online_controls_019')}', style: _small)
        else if (round) ...[
          Text(msgText('online_controls_020'), style: _small),
          const SizedBox(height: 12),
          Text(msgText('live_table_025', [_remaining]),
              style: const TextStyle(color: brass, fontWeight: FontWeight.w700)),
          // Won tricks are immutable, including kitty tricks credited to a
          // waiting dealer. Only active seats can receive more.
          for (final seat in (widget.state['active'] as List).cast<int>())
            _allocation(seat),
          for (final (seat, count) in _won.indexed)
            if (count > 0 && !(widget.state['active'] as List).contains(seat))
              Text(msgText('online_controls_021', [widget.state['names'][seat], count]), style: _small),
        ] else
          Text(_endNote(widget.state), style: _small),
        const SizedBox(height: 12),
        Text(pause ? msgText('online_controls_022') : msgText('online_controls_023'),
            style: _small),
        const SizedBox(height: 16),
        _DecisionButtons(
          left: msgText('application_046'),
          right: msgText('online_controls_024'),
          onLeft: widget.onCancel,
          onRight: widget.onConfirm == null || (round && _remaining != 0) ? null
              : () => widget.onConfirm!(round ? List<int>.of(_totals) : null),
        ),
      ],
    );
  }

  Widget _allocation(int seat) {
    final name = widget.state['names'][seat] as String;
    final available = _remaining > 0;
    void giveAll() => setState(() => _totals[seat] += _remaining);
    final controls = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: msgText('online_controls_025', [name]),
        onPressed: _totals[seat] <= _won[seat] ? null : () => setState(() => _totals[seat]--),
        icon: const Icon(Icons.remove_rounded),
      ),
      Text('${_totals[seat]}', style: const TextStyle(color: ivory, fontWeight: FontWeight.bold, fontSize: 17)),
      IconButton(
        tooltip: msgText('online_controls_026', [name]),
        onPressed: available ? () => setState(() => _totals[seat]++) : null,
        icon: const Icon(Icons.add_rounded),
      ),
      Semantics(
        label: msgText('online_controls_027', [name]), button: true, enabled: available,
        onTap: available ? giveAll : null,
        child: ExcludeSemantics(child: TextButton(
          onPressed: available ? giveAll : null,
          style: TextButton.styleFrom(foregroundColor: brass, minimumSize: const Size(48, 48)),
          child: Text(msgText('application_026')),
        )),
      ),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        children: [Text(name, style: const TextStyle(color: ivory)), controls],
      ),
    );
  }
}
