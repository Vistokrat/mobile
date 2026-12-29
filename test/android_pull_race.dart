// Android-only test target. Run on a disposable emulator with a touchscreen
// swipe from the printed READY coordinates towards the centre of the table.
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/application.dart';
import 'package:preferans/engine.dart';

Rect? locate(String name) {
  Rect? result;
  void visit(Element e) {
    if (e.widget.key == Key(name)) {
      final box = e.findRenderObject() as RenderBox;
      result = box.localToGlobal(Offset.zero) & box.size;
      return;
    }
    e.visitChildren(visit);
  }
  visit(WidgetsBinding.instance.rootElement!);
  return result;
}

class _Monitor implements Engine {
  _Monitor(this.engine);
  final Engine engine;
  @override
  ClientLog get log => engine.log;
  Offset? pointer;
  bool over = false;
  int timeouts = 0, manual = 0;
  @override
  Future<Data> call(Data command) async {
    if (command['op'] == 'timeout') {
      timeouts++;
      final target = locate('pull-target');
      over = pointer != null && target != null && target.contains(pointer!);
      debugPrint('RACE expiry over=$over rect=$target position=$pointer');
    }
    if (command['op'] == 'act') manual++;
    return engine.call(command);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final root = await Directory.systemTemp.createTemp('pref-race-');
  final engine = await Engine.start(testFolder: root);
  final monitor = _Monitor(engine);
  final id = uniqueId();
  int revision = 0;
  Future<Data> send(String op, [Data extra = const {}]) async {
    final result = await engine.call({'op':op,'game':id,'rev':revision,...extra});
    revision = result['rev'] ?? revision;
    return result;
  }
  var current = await send('new', {
    'humans':1, 'dealer':2, 'manual':false, 'timed':true,
    'names':['Лев','Анна','Игорь'], 'rules':{'profile':'sochi'},
  });
  for (int step=0; step<40; step++) {
    final data = current['state'];
    final game = data['game'];
    if (game == null) throw StateError('No play phase');
    if (data['bot']) {
      current = await send('bot');
    } else if (game['phase']=='play') {
      break;
    } else {
      final ids = (game['actions'] as List).map((a)=>a['id']).toList();
      final pick = ['whist','pass','closed'].firstWhere(ids.contains,orElse:()=>ids.first);
      current = await send('act',{'elapsed_ms':0,'id':pick});
    }
  }
  await send('clock_save',{'elapsed_ms':312000});
  final loaded = await send('load');
  final card = loaded['state']['game']['actions'][0]['card'];
  if (card == null) throw StateError('Expected a legal card');
  runApp(MaterialApp(home:Center(child:SizedBox(width:320,child:Listener(
    onPointerDown:(e)=>monitor.pointer=e.position,
    onPointerMove:(e)=>monitor.pointer=e.position,
    onPointerCancel:(_)=>monitor.pointer=null,
    onPointerUp:(_)async{
      monitor.pointer=null;
      await Future<void>.delayed(const Duration(seconds:3));
      final replay = await send('replay');
      final last = await send('load');
      final ok = monitor.over && monitor.timeouts==1 && monitor.manual==0 &&
          replay['verified']==last['rev'] && last['state']['reserves'][0]==0;
      debugPrint('RACE result=$ok timeout=${monitor.timeouts} act=${monitor.manual} '
          'replay=${replay["verified"]} rev=${last["rev"]}');
    },
    child:MatchScreen(engine:monitor,initial:loaded,presets:const [],variants:const {}),
  )))));
  await Future<void>.delayed(const Duration(milliseconds:800));
  await WidgetsBinding.instance.endOfFrame;
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final center = locate('live-card-$card')!.center * view.devicePixelRatio;
  debugPrint('RACE READY ${center.dx.round()} ${center.dy.round()}');
}
