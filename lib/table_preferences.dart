import 'l10n/catalog.dart';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'clay_switch.dart';
import 'deck.dart';
import 'table_audio.dart';

enum TableConfirmation { off, smart, always }

enum TableSpeed { regular, quick, relaxed }

@immutable
class TablePreferences {
  const TablePreferences({
    this.sound = defaultSound,
    this.alternate = true,
    this.descending = false,
    this.spread = false,
    this.pause = false,
    this.single = false,
    this.speed = TableSpeed.regular,
    this.confirmation = TableConfirmation.off,
  });

  final bool alternate, descending, spread, pause, single;
  final TableSpeed speed;
  final SoundOptions sound;
  final TableConfirmation confirmation;

  @override
  bool operator ==(Object other) =>
      other is TablePreferences &&
      sound == other.sound &&
      alternate == other.alternate &&
      descending == other.descending &&
      spread == other.spread &&
      pause == other.pause &&
      single == other.single &&
      speed == other.speed &&
      confirmation == other.confirmation;

  @override
  int get hashCode =>
      Object.hash(alternate, descending, spread, pause, single, speed, confirmation, sound);

  factory TablePreferences.fromJson(Map<String, dynamic> data) =>
      TablePreferences(
        sound: readSound(data['sound']),
        alternate: data['alternate'] != false,
        descending: data['descending'] == true,
        spread: data['spread'] == true,
        pause: data['pause'] == true,
        single: data['single'] == true,
        speed: TableSpeed.values.where((e) => e.name == data['speed']).firstOrNull ??
            TableSpeed.regular,
        confirmation: TableConfirmation.values
                .where((e) => e.name == data['confirmation'])
                .firstOrNull ??
            TableConfirmation.off,
      );

  Map<String, dynamic> toJson() => {
    'sound': {'enabled':sound.enabled,'cards':sound.cards,'ui':sound.ui,'volume':sound.volume},
    'alternate': alternate,
    'descending': descending,
    'spread': spread,
    'pause': pause,
    'single': single,
    'speed': speed.name,
    'confirmation': confirmation.name,
  };

  TablePreferences copyWith({
    SoundOptions? sound,
    bool? alternate,
    bool? descending,
    bool? spread,
    bool? pause,
    bool? single,
    TableSpeed? speed,
    TableConfirmation? confirmation,
  }) => TablePreferences(
    sound:sound ?? this.sound,
    alternate: alternate ?? this.alternate,
    descending: descending ?? this.descending,
    spread: spread ?? this.spread,
    pause: pause ?? this.pause,
    single: single ?? this.single,
    speed: speed ?? this.speed,
    confirmation: confirmation ?? this.confirmation,
  );

  Duration duration(Duration original) => switch (speed) {
    TableSpeed.quick => original * .55,
    TableSpeed.relaxed => original * 1.4,
    TableSpeed.regular => original,
  };

  // Use the card id, never a visual position, as the selection and action key.
  List<int> arrange(List<int> ids) {
    final order = alternate ? const [0,2,1,3] : const [0,1,2,3];
    return [...ids]..sort((a,b) {
      final bySuit = order.indexOf(a ~/ 8).compareTo(order.indexOf(b ~/ 8));
      if (bySuit != 0) return bySuit;
      return descending ? b.compareTo(a) : a.compareTo(b);
    });
  }
}

Future<TablePreferences?> showTablePreferences(
  BuildContext context,
  TablePreferences current,
) => showModalBottomSheet<TablePreferences>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: green,
  showDragHandle: true,
  builder: (context) => _PreferenceSheet(current),
);

class _PreferenceSheet extends StatefulWidget {
  const _PreferenceSheet(this.initial);
  final TablePreferences initial;

  @override
  State<_PreferenceSheet> createState() => _PreferenceSheetState();
}

class _PreferenceSheetState extends State<_PreferenceSheet> {
  late TablePreferences value = widget.initial;
  static const heading = TextStyle(fontFamily: 'Lora', fontSize: 21, color: ivory);
  static const note = TextStyle(color: Color(0xffc7e0d5), height: 1.4);

  Widget _preview() {
    const suits = [Suit.spade, Suit.club, Suit.diamond, Suit.heart];
    final sample = value.arrange(const [0,7,10,14,17,21,30]);
    return LayoutBuilder(builder: (context, box) {
      final gap = value.spread ? 6.0 : 0.0;
      final width = math.min(53.0, (box.maxWidth - 3 * gap) / sample.length);
      return ExcludeSemantics(child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final (i,id) in sample.indexed) ...[
            if (i > 0 && sample[i-1] ~/ 8 != id ~/ 8) SizedBox(width:gap),
            SizedBox(width:width,child:Center(child:CardModel((
              rank:Rank.values[id % 8], suit:suits[id ~/ 8],
            ),width:width*.95))),
          ],
        ],
      ));
    });
  }

  Widget _toggle(String title,bool selected,ValueChanged<bool> change,{String? subtitle}) =>
    ClaySwitchTile(
      contentPadding:EdgeInsets.zero,
      title:Text(title),
      subtitle:subtitle == null ? null : Text(subtitle, style:note),
      value:selected,
      onChanged:change,
    );

  Widget _choice<T>(Map<T,String> labels, T selected, ValueChanged<T> change) =>
    Wrap(spacing:8,children:[
      for (final entry in labels.entries)
        ChoiceChip(label:Text(entry.value),selected:selected==entry.key,
          labelStyle:choiceStyle(selected==entry.key),
          onSelected:(_)=>change(entry.key)),
    ]);

  @override
  Widget build(BuildContext context) => SafeArea(
    top:false,
    child:FractionallySizedBox(heightFactor:.9,child:Padding(
      padding:const EdgeInsets.fromLTRB(20,0,20,12),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Expanded(child:ListView(children:[
          Text(msgText('table_preferences_001'),style:heading),
          const SizedBox(height:14),
          _preview(),
          const SizedBox(height:10),
          _toggle(msgText('table_preferences_002'),value.alternate,
              (v)=>setState(()=>value=value.copyWith(alternate:v))),
          _toggle(msgText('table_preferences_003'),value.descending,
              (v)=>setState(()=>value=value.copyWith(descending:v))),
          _toggle(msgText('table_preferences_004'),value.spread,
              (v)=>setState(()=>value=value.copyWith(spread:v))),
          const Divider(height:26),
          Text(msgText('table_preferences_005'),style:heading),
          const SizedBox(height:8),
          _choice({
            TableSpeed.relaxed:msgText('table_preferences_006'),
            TableSpeed.regular:msgText('table_preferences_007'),
            TableSpeed.quick:msgText('table_preferences_008'),
          },value.speed,(v)=>setState(()=>value=value.copyWith(speed:v))),
          _toggle(msgText('table_preferences_009'),value.pause,
              (v)=>setState(()=>value=value.copyWith(pause:v)),
              subtitle:msgText('table_preferences_010')),
          _toggle(msgText('table_preferences_011'),value.single,
              (v)=>setState(()=>value=value.copyWith(single:v)),
              subtitle:msgText('table_preferences_012')),
          const Divider(height:26),
          Text(msgText('table_preferences_013'),style:heading),
          const SizedBox(height:8),
          _choice({
            TableConfirmation.off:msgText('config_library_033'),
            TableConfirmation.smart:msgText('table_preferences_014'),
            TableConfirmation.always:msgText('table_preferences_015'),
          },value.confirmation,(v)=>setState(()=>value=value.copyWith(confirmation:v))),
          Text(switch(value.confirmation) {
            TableConfirmation.off=>msgText('table_preferences_016'),
            TableConfirmation.smart=>msgText('table_preferences_017'),
            TableConfirmation.always=>msgText('table_preferences_018'),
          },style:note),
          const SizedBox(height:16),
        ])),
        const SizedBox(height:8),
        FilledButton(key:const Key('save-table-settings'),
          onPressed:()=>Navigator.pop(context,value),child:Text(msgText('config_library_029'))),
      ]),
    )),
  );
}
