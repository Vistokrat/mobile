import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/table_audio.dart';
import 'package:preferans/table_preferences.dart';
import 'live_table_test.dart' show state;
import 'table_preferences_test.dart' show screen;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel=MethodChannel('preferans/table_audio');
  final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final events=<String>[];
  setUp((){
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    events.clear();
    messenger.setMockMethodCallHandler(channel,(call)async{
      if(call.method=='stop'){events.add('stop');return null;}
      expect(call.method,'play');
      expect(call.arguments['volume'],inInclusiveRange(0.01,1.0));
      events.add(call.arguments['name'] as String);
      return true;
    });
  });
  tearDown(()=>messenger.setMockMethodCallHandler(channel,null));

  testWidgets('Mute, categories, zero and background block sound, failures do not break a move',(t)async{
    for(final opt in [readSound({'enabled':false}),readSound({'volume':0}), readSound({'cards':false,'ui':false})]){
      for(final cue in Cue.values){expect(await TableAudio.play(cue,opt),isFalse);}
    }
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await TableAudio.play(Cue.tap,defaultSound),isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(events,isEmpty);
    final prefs=TablePreferences.fromJson({'sound':{'ui':false,'volume':0.35}});
    expect(TablePreferences.fromJson(prefs.toJson()),prefs);
    expect(await TableAudio.play(Cue.tap,prefs.sound),isFalse);
    expect(await TableAudio.play(Cue.play,prefs.sound),isTrue);
    expect(await TableAudio.play(Cue.play,readSound({'cards':false})),isFalse);
    expect(events,hasLength(1));
    messenger.setMockMethodCallHandler(channel,(call)async=>throw MissingPluginException());
    expect(await TableAudio.play(Cue.tap,defaultSound),isFalse);
  });

  testWidgets('Deal follows the animation, rebuild and cancelled bid are silent',(t)async{
    final sent=<Map<String,dynamic>>[];
    final data=state(phase:'bid',actions:[{'id':'pass','label':'Пас'}]);
    await t.pumpWidget(screen(data,sent,deal:true));
    for(int i=0;i<35;i++){await t.pump(const Duration(milliseconds:45));}
    await t.pumpAndSettle();
    expect(events,hasLength(8));
    expect(events.toSet(),containsAll(['deal_a','deal_b','deal_c']));
    events.clear();
    await t.pumpWidget(screen(data,sent,deal:true));
    await t.tap(find.byKey(const Key('live-action-pass')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('decision-cancel')));
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    expect(events,isEmpty);
  });

  testWidgets('Only accepted cards, no sound on selection or duplicate state',(t)async{
    final sent=<Map<String,dynamic>>[];
    await t.pumpWidget(screen(state(),sent));
    await t.tap(find.byKey(const Key('live-card-9')));
    await t.pumpAndSettle();
    expect(events,isEmpty);
    for(int i=0;i<2;i++){
      final data=state(actor:1);
      data['game']['table']=<Map<String,dynamic>>[{'card':9,'seat':0}];
      await t.pumpWidget(screen(data,sent));
      await t.pumpAndSettle();
    }
    expect(events.single,startsWith('play_'));
    events.clear();
    final data=state();
    data['game']['last']=<Map<String,dynamic>>[{'card':9,'seat':0},{'card':10,'seat':1},{'card':12,'seat':2}];
    data['game']['last_winner']=2;
    await t.pumpWidget(screen(data,sent));
    await t.pumpAndSettle();
    expect(events,[startsWith('play_'),'collect']);
  });

  testWidgets('Preview, mute and save survive reopening settings',(t)async{
    var value=defaultSound;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()async{value=await showSoundOptions(context,value)??value;},child:const Text('Звук'))))));
    Future<void> tap(String text)async{await t.tap(find.text(text));await t.pumpAndSettle();}
    await tap('Звук');
    await tap('Послушать');
    expect(events.single,startsWith('play_'));
    await tap('Звук в игре');
    expect(events.last,'stop');
    await tap('Сохранить звук');
    await tap('Звук');
    expect(find.text('Послушать'),findsNothing);
    expect(value.enabled,isFalse);
  });
}
