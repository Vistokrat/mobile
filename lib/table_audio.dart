import 'l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'clay_switch.dart';
import 'platform/audio_output.dart';
import 'deck.dart' show brass,green,ivory;

typedef SoundOptions = ({bool enabled, bool cards, bool ui, double volume});
const defaultSound = (enabled:true,cards:true,ui:true,volume:0.65);

SoundOptions readSound(Object? raw) {
  if (raw is! Map) return defaultSound;
  final v = raw['volume'];
  return (enabled:raw['enabled']!=false,cards:raw['cards']!=false,ui:raw['ui']!=false,
    volume:v is num && v.isFinite ? v.clamp(0,1).toDouble() : defaultSound.volume);
}

enum Cue {
  deal(['deal_a','deal_b','deal_c']),
  play(['play_a','play_b','play_c']),
  pickup(['pickup']), discard(['discard']), collect(['collect']),
  tap(['tap'],ui:true), finish(['finish'],ui:true);
  const Cue(this.samples,{this.ui=false});
  final List<String> samples;
  final bool ui;
}

class TableAudio {
  static AudioOutput? _output;
  static AudioOutput get output => _output ?? defaultAudioOutput;
  static set output(AudioOutput? value) => _output=value;
  static bool get supported => output.supported;
  static final _previous = <Cue,int>{};
  static Future<bool> play(Cue cue,SoundOptions options) async {
    if (!options.enabled || options.volume<=0 || !(cue.ui ? options.ui : options.cards) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    final index = ((_previous[cue] ?? -1)+1) % cue.samples.length;
    _previous[cue]=index;
    return output.play(cue.samples[index],options.volume);
  }

  static Future<void> stop() => output.stop();
}

Future<SoundOptions?> showSoundOptions(BuildContext context,SoundOptions initial) {
  var value=initial;
  bool unavailable=false;
  return showModalBottomSheet<SoundOptions>(
    context:context,backgroundColor:green,useSafeArea:true,showDragHandle:true,
    isScrollControlled:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh){
      final (enabled:on,cards:cards,ui:ui,volume:level)=value;
      void edit({bool? enabled,bool? cardSounds,bool? effects,double? volume}) {
        if(enabled==false || cardSounds==false || effects==false || volume==0) TableAudio.stop();
        refresh((){
          unavailable=false;
          value=(enabled:enabled??on,cards:cardSounds??cards,ui:effects??ui,volume:volume??level);
        });
      }
      return SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(22,0,22,18),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(msgText('table_audio_001'),
            style:TextStyle(fontFamily:'Lora',fontSize:22,color:ivory)),
            value:on,onChanged:(v)=>edit(enabled:v)),
          if(on)...[
            const Divider(),
            ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(msgText('table_audio_002')),
              subtitle:Text(msgText('table_audio_003')),value:cards,onChanged:(v)=>edit(cardSounds:v)),
            ClaySwitchTile(contentPadding:EdgeInsets.zero,title:Text(msgText('table_audio_004')),
              subtitle:Text(msgText('table_audio_005')),value:ui,onChanged:(v)=>edit(effects:v)),
            const SizedBox(height:12),
            Text(msgText('table_audio_006', [(level*100).round()]),style:const TextStyle(color:ivory)),
            Slider(value:level,activeColor:brass,divisions:20,onChanged:(v)=>edit(volume:v)),
            TextButton.icon(icon:const Icon(Icons.volume_up_rounded),label:Text(msgText('table_audio_007')),
              onPressed:level==0||(!cards&&!ui)?null:()async{
                final played=await TableAudio.play(cards?Cue.play:Cue.tap,value);
                if(ctx.mounted)refresh(()=>unavailable=!played);
              }),
            if(unavailable)Text(msgText('table_audio_008')),
          ],
          const SizedBox(height:12),
          FilledButton(onPressed:()=>Navigator.pop(ctx,value),child:Text(msgText('table_audio_009'))),
        ])));
    }));
}
