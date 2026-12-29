import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'deck.dart' show brass, choiceStyle, green, ivory;
import 'engine.dart';
import 'setup.dart' show header, muted;
import 'clay.dart';

class PlayerStats extends StatefulWidget {
  const PlayerStats({
    super.key,
    required this.engine,
    required this.owner,
    required this.name,
  });

  final Engine engine;
  final String owner, name;

  @override
  State<PlayerStats> createState() => _PlayerStatsState();
}

class _Record {
  int played = 0, made = 0;
  void add(bool success) {
    played++;
    if (success) made++;
  }

  String get ratio => played == 0 ? '—' : msgText('player_stats_001', [made, played]);
}

class _Totals {
  final contracts = _Record(), misere = _Record();
  final levels = {for (var i = 6; i <= 10; i++) i: _Record()};
  int deals = 0, conceded = 0, half = 0, escaped = 0;
  int whisted = 0, whistTricks = 0, tookHalf = 0;
  int passes = 0, passTricks = 0, cleanPasses = 0;

  // Only an actual play or an agreed result carries a trick count.
  // An unopposed contract or a half-whist earns the contract automatically.
  void add(Data row) {
    final mine = row['mine'] as bool;
    final tricks = row['tricks'] as int;
    final finish = row['finish'] as String;
    final played = finish == 'played' || finish == 'agreed';
    if (tricks < 0 || tricks > 10 || (!played && tricks != 0)) {
      throw const FormatException('tricks');
    }
    deals++;
    switch (row['kind']) {
      case 'pass' when played:
        passes++;
        passTricks += tricks;
        if (tricks == 0) cleanPasses++;
      case 'misere' when played:
        if (mine) misere.add(tricks == 0);
      case 'play':
        final level = row['level'] as int;
        final record = levels[level];
        if (record == null) throw const FormatException('level');
        final made = switch (finish) {
          'played' || 'agreed' => tricks >= level,
          'conceded' || 'half' => true,
          'escape' => false,
          _ => throw const FormatException('finish'),
        };
        if (mine) {
          contracts.add(made);
          record.add(made);
          if (finish == 'conceded') conceded++;
          if (finish == 'half') half++;
          if (finish == 'escape') escaped++;
        } else if (row['whist'] as bool) {
          if (finish == 'half') {
            tookHalf++;
          } else if (played) {
            whisted++;
            whistTricks += tricks;
          }
        }
      default:
        throw const FormatException('kind');
    }
  }

  String get average => passes == 0
      ? '—'
      : displayDecimal((passTricks / passes).toStringAsFixed(2));
}

class _PlayerStatsState extends State<PlayerStats> {
  Future<Map<String, _Totals>>? _data;
  String _selected = '';

  Future<Map<String, _Totals>> _load() async {
    final response = await widget.engine.call({
      'op': 'statistics',
      'owner': widget.owner,
    });
    final results = {'': _Totals()};
    for (final Data row in response['rows'] as List) {
      final profile = row['profile'] as String;
      if (!profiles.containsKey(profile)) throw const FormatException('profile');
      results['']!.add(row);
      results.putIfAbsent(profile, _Totals.new).add(row);
    }
    return results;
  }

  @override
  void didUpdateWidget(PlayerStats oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.engine != widget.engine || oldWidget.owner != widget.owner) {
      _selected = '';
      _data = null;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(msgText('player_hub_016'), style: header)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: FutureBuilder(
            future: _data ??= _load(),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _message(msgText('player_stats_002'), retry: true);
              }
              final results = snapshot.requireData;
              if (results['']!.deals == 0) {
                return _message(
                  msgText('player_stats_003'),
                );
              }
              return _report(results);
            },
          ),
        ),
      ),
    ),
  );

  Widget _message(String text, {bool retry = false}) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(spacing: 16, children: [
      Text(widget.name, style: header, textAlign: TextAlign.center),
      Text(text, style: muted, textAlign: TextAlign.center),
      if (retry)
        FilledButton(
          onPressed: () => setState(() => _data = null),
          child: Text(msgText('application_017')),
        ),
    ]),
  );

  Widget _report(Map<String, _Totals> results) {
    final totals = results[_selected]!;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(widget.name, style: header),
          Text(msgText('player_stats_004', [totals.deals]), style: muted),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final id in ['', ...profiles.keys.where(results.containsKey)])
              ChoiceChip(
                selected: _selected == id,
                label: Text(profiles[id] ?? msgText('application_026')),
                labelStyle: choiceStyle(_selected == id),
                onSelected: (_) => setState(() => _selected = id),
              ),
          ]),
          _section(msgText('player_stats_005'), [
            _metric(msgText('player_stats_006'), totals.contracts.ratio),
            for (final entry in totals.levels.entries)
              if (entry.value.played != 0)
                _level(entry.key, entry.value),
            if (totals.conceded + totals.half + totals.escaped > 0) ...[
              const Divider(color: Color(0x44609983)),
              Text(msgText('player_stats_007'), style: muted),
              if (totals.conceded > 0)
                _metric(msgText('player_stats_008'), '${totals.conceded}'),
              if (totals.half > 0)
                _metric(msgText('player_stats_009'), '${totals.half}'),
              if (totals.escaped > 0)
                _metric(msgText('player_stats_010'), '${totals.escaped}'),
              Text(
                msgText('player_stats_011'),
                style: muted,
              ),
            ],
          ]),
          _section(msgText('player_stats_012'), [
            _metric(msgText('player_stats_013'), '${totals.whisted}'),
            _metric(msgText('player_stats_014'), '${totals.whistTricks}'),
            _metric(msgText('player_stats_015'), '${totals.tookHalf}'),
          ]),
          _section(msgText('bid_picker_008'), [
            _metric(msgText('player_stats_016'), totals.misere.ratio),
            Text(msgText('player_stats_017'), style: muted),
          ]),
          _section(msgText('first_lesson_060'), [
            _metric(msgText('player_stats_018'), '${totals.passes}'),
            _metric(msgText('player_stats_016'), '${totals.cleanPasses}'),
            _metric(msgText('player_stats_019'), totals.average),
          ]),
          Text(msgText('player_stats_020'), style: muted),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => DecoratedBox(
    decoration: claySurface(radius:20),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(title, style: header.copyWith(fontSize: 21, color: brass)),
            ...children,
          ],
        ),
      ),
    ),
  );

  Widget _metric(String label, String value) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(label, style: const TextStyle(color: ivory, fontSize: 16)),
      Text(value, style: const TextStyle(
        color: ivory, fontSize: 17, fontWeight: FontWeight.w700,
      )),
    ],
  );

  Widget _level(int level, _Record record) => Column(
    spacing: 6,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _metric(msgText('player_stats_021', [level]), record.ratio),
      ExcludeSemantics(child: LinearProgressIndicator(
        value: record.made / record.played,
        minHeight: 5,
        borderRadius: BorderRadius.circular(4),
        backgroundColor: green,
        color: brass,
      )),
    ],
  );
}
