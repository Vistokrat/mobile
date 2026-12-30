import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/config/config_store.dart';
import 'package:preferans/config/game_config.dart';
import 'package:preferans/setup.dart' show Setup;
import 'package:preferans/engine_types.dart';

final presets = [
  for (final profile in profiles.keys)
    <String,dynamic>{
      'profile':profile,'target':20,'zero':'mountain','escape':0,
      'book_014':true,'hard':false,'progress':[1],'starts':[6],
      for(final key in ruleOptions.keys)key:key == 'whist_ten' ||
          key == 'reveal_pass' && profile!='rostov',
    },
];

GameConfig example({ConfigMode mode=ConfigMode.local,String profile='sochi'}) =>
    GameConfig.capture(mode:mode,presets:presets,humans:mode==ConfigMode.local?1:3,
      dealer:1,noDummy:false,timed:mode!=ConfigMode.live,peek:mode!=ConfigMode.live,
      bots:mode==ConfigMode.local?[0,3]:[],
      rules:{...presets.firstWhere((m)=>m['profile']==profile),
        'progress':[2,5,7],'starts':[6,7,10],'gentle':true,
        if(mode==ConfigMode.live)'penalties':true,
        if(profile=='peter')'hard':true,
      });

void main() {
  test('all conventions and modes round-trip without user or engine metadata',(){
    for(final mode in ConfigMode.values){
      for(final profile in profiles.keys){
        final config=example(mode:mode,profile:profile);
        final data=jsonDecode(config.encode()) as Data;
        expect(data.keys, isNot(contains('name')));
        expect(data.keys, isNot(contains('book_014')));
        final copy=GameConfig.parse(config.encode(),mode,presets);
        expect(copy.encode(),config.encode());
        expect(copy.rules['book_014'],true);
        expect(copy.rules['progress'],[2,5,7]);
        expect(copy.rules['starts'],[6,7,10]);
        expect(copy.rules['gentle'],true);
        expect(copy.rules['penalties'],mode==ConfigMode.live);
        expect(copy.rules['hard'],profile=='peter');
      }
    }
  });

  test('reject malformed, oversized, repeated and inapplicable values',(){
    final src=example().encode();
    final map=jsonDecode(src) as Data;
    final bad=<String>[
      '', 'null', '[]', '{}', '[$src]', '$src{}', ' '*8193 + src,
      '['*4000+']'*4000, '{"op":"act","payload":"file:///x"}',
      src.replaceFirst('{','{"version":1,'),
      src.replaceFirst('{',r'{"v\u0065rsion":1,'),
      src.replaceFirst('[2,5,7]', '[[1]]'),
      src.replaceFirst('"target":20,',''),
      for(final change in <Data>[
        {'path':'file:///x'},{'name':'Ada'},{'command':'x'},{'book_014':false},
        {'version':2},{'version':1.0},{'mode':'live'},{'hard':true},
        {'bots':[0,4]},{'bots':[false,2]}, {'bots':[]},{'dealer':4},{'dealer':0},
        {'target':0},{'target':101},{'target':20.0},{'humans':0},{'humans':7},
        {'starts':[]},{'starts':[5]},{'progress':[0]},{'progress':[101]},
        {'progress':List.filled(13,1)}, {'progress':['7']},{'timer':1},
        {'escape':2.0},{'escape':1},{'zero':'eval()'}, {'no_dummy':true},
        {'profile':'unknown'}, {'profile':'rostov','enabled':['reveal_pass']},
        {'profile':'gdansk','enabled':['whist_ten']},
        {'profile':'nk','target':1},{'enabled':['blind','blind']},
        {'enabled':['penalties']},{'enabled':['<script>']},{'enabled':[null]},
        {'enabled':{'escape':true}},
      ])jsonEncode({...map,...change}),
    ];
    for(final text in bad){
      expect(()=>GameConfig.parse(text,ConfigMode.local,presets),throwsFormatException,
        reason:'case ${bad.indexOf(text)}');
    }
    expect(validConfigName('Сочи · 3'),true);
    for(final text in ['','../x','x\n','<script>','x\u202ey']){
      expect(validConfigName(text),isFalse);
    }
  });

  test('local two-player settings distinguish hussar and a third robot',(){
    final data=jsonDecode(example().encode()) as Data;
    data.addAll({'humans':2,'bots':[],'no_dummy':true,'peek':false});
    final two=GameConfig.parse(jsonEncode(data),ConfigMode.local,presets);
    expect(two.count,2);
    expect(two.noDummy,true);
    final third=GameConfig.parse(jsonEncode({...data,'no_dummy':false,'bots':[2]}),
        ConfigMode.local,presets);
    expect(third.count,3);
    expect(third.bots,[2]);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  const channel=MethodChannel('preferans/config-files');
  String? saved, incoming, exported;
  int writes=0;
  int imports=0;
  setUp((){
    saved=null;
    incoming=null;
    exported=null;
    writes=0;
    imports=0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel,(call)async{
      switch(call.method){
        case 'read': return saved;
        case 'write':
          final args=call.arguments as Map;
          if(args['previous']!=saved)return false;
          saved=args['value'];
          writes++;
          return true;
        case 'import':
          imports++;
          return incoming;
        case 'export': exported=call.arguments as String;return true;
        default:throw MissingPluginException();
      }
    });
  });
  tearDown((){
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel,null);
  });
  test('a stale library cannot overwrite a more recent save',()async{
    final a=ConfigStore(ConfigMode.local,presets);
    final b=ConfigStore(ConfigMode.local,presets);
    await a.read();
    await b.read();
    expect(await a.save('A',example()),true);
    expect(await b.save('B',example()),false);
    expect(writes,1);
    expect(b.items,isEmpty);
    await b.read();
    expect(b.items.keys,['A']);
    expect(()=>b.save('A',example()),throwsFormatException);
    expect(await b.remove('A'),true);
    await a.read();
    expect(a.items,isEmpty);
  });

  testWidgets('Reselecting seats and convention preserves the dealer and custom target',(t)async{
    Data? game;
    await t.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:()async{
        game=await Navigator.push<Data>(context,MaterialPageRoute(
          builder:(_)=>Setup(presets:presets,variants:const {},manual:true)));
      },child:const Text('Open'))))));
    Future<void> tap(Finder f)async{
      if(f.hitTestable().evaluate().isEmpty)await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    await tap(find.text('Open'));
    await tap(find.text('Сдавать').first);
    await tap(find.byKey(const Key('people-3')));
    final target=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Размер пули');
    await t.scrollUntilVisible(target,160,scrollable:find.byType(Scrollable).first);
    await t.enterText(target,'50');
    await tap(find.text('Сочи'));
    expect(t.widget<TextField>(target).controller!.text,'50');
    await tap(find.text('Ростов'));
    expect(t.widget<TextField>(target).controller!.text,'50');
    await tap(find.text('Сочи'));
    await tap(find.byKey(const Key('setup-submit')));
    expect(game!['dealer'],1);
    expect(game!['rules']['profile'],'sochi');
    expect(game!['rules']['target'],50);
    expect(t.takeException(),isNull);
  });

  testWidgets('save, copy, export, cancel replacement or deletion, reject bad import',
      (tester)async{
    await tester.pumpWidget(MaterialApp(home: Setup(presets:presets,
        variants:const {},manual:false,playerName:'Игрок Проверка')));
    Future<void> tap(Finder f)async{
      await tester.tap(f);await tester.pumpAndSettle();
    }
    await tap(find.byKey(const Key('config-library')));
    Future<void> save()async{
      await tap(find.byKey(const Key('config-save')));
      await tester.enterText(find.byKey(const Key('config-name')),'Свой стол');
      await tap(find.text('Сохранить'));
    }
    await save();
    expect(writes,1);
    expect(saved,isNot(contains('Игрок Проверка')));
    await save();
    await tap(find.text('Отмена'));
    await tap(find.byTooltip('Действия · Свой стол'));
    await tap(find.text('Удалить'));
    await tap(find.text('Отмена'));
    expect(writes,1);
    await tap(find.byTooltip('Действия · Свой стол'));
    await tap(find.text('Экспорт в JSON'));
    expect(exported,isNotNull);
    expect(exported,isNot(contains('Свой стол')));
    expect(exported,isNot(contains('Игрок Проверка')));
    await tap(find.byTooltip('Действия · Свой стол'));
    await tap(find.text('Создать копию'));
    await tap(find.text('Сохранить'));
    expect(writes,2);
    expect(find.text('Свой стол · 2'),findsOneWidget);
    final before=saved;
    final json = example().encode();
    for (final input in [
      '{"secret":"not a setup"}',
      json.substring(0, json.length - 1),
      json.replaceFirst('{', r'{"\u0074arget":20,'),
      json.replaceFirst('{', '{"extra":true,'),
      '$json${' ' * maxConfigBytes}',
    ]) {
      incoming = input;
      final previousImports = imports;
      await tap(find.byKey(const Key('config-import')));
      expect(imports, previousImports + 1);
      expect(saved,before);
      expect(writes,2);
      expect(find.byKey(const Key('config-confirm')),findsNothing);
      expect(find.text('Свой стол'),findsOneWidget);
    }
    expect(tester.takeException(),isNull);
  });

  testWidgets('import is read-only until confirmed and never starts a deal',
      (tester)async{
    tester.view.physicalSize=const Size(320,640);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      builder: (context,child)=>MediaQuery(data:MediaQuery.of(context)
          .copyWith(textScaler:TextScaler.linear(1.3)),child:child!),
      home:Setup(presets:presets,variants:const {},manual:false)));
    Future<void> tap(Finder f)async{
      await tester.tap(f);await tester.pumpAndSettle();
    }
    await tap(find.byKey(const Key('config-library')));
    incoming=example().encode();
    await tap(find.byKey(const Key('config-import')));
    expect(find.text('Проверка настроек'),findsOneWidget);
    expect(writes,0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(writes,0);
    await tap(find.byKey(const Key('config-import')));
    await tap(find.byKey(const Key('config-confirm')));
    await tester.enterText(find.byKey(const Key('config-name')),'Импорт');
    await tap(find.text('Сохранить'));
    expect(writes,1);
    await tap(find.text('Импорт'));
    await tap(find.byKey(const Key('config-confirm')));
    expect(find.byKey(const Key('setup-submit')),findsOneWidget);
    expect(find.text('Новичок  ·  Эксперт'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
