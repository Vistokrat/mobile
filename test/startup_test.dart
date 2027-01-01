import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/main.dart';
import 'package:preferans/menu.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/guide.dart' show FirstLesson;
import 'package:preferans/setup.dart';
import 'package:preferans/l10n/strings.dart';
import 'package:preferans/player_hub.dart';
import 'package:preferans/clay.dart';
import 'support/table_fonts.dart';
import 'table_test.dart' show capture,shot;

class _FirstLaunch implements Engine {
  Data? saved;
  int writes=0;
  @override ClientLog get log=>throw StateError('Unexpected log access');
  @override Future<Data> call(Data command)async {
    if(command['op']=='catalog')return {'games':[], 'players':saved};
    if(command['op']=='players'){
      writes++;
      saved=command['players'];
      return {'saved':true};
    }
    throw StateError('Unexpected game operation');
  }
}

class _DelayedEngine implements Engine {
  final catalog = Completer<Data>();
  final create = Completer<Data>();
  int reads = 0, creates = 0;
  @override
  ClientLog get log => throw StateError('Unexpected log access');

  @override
  Future<Data> call(Data command) {
    switch (command['op']) {
      case 'catalog':
        if (++reads == 1) return Future.error(const EngineFailure('offline'));
        return catalog.future;
      case 'new':
        creates++;
        return create.future;
      default:
        throw StateError('Unexpected operation');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(loadTableFonts);
  testWidgets('First lesson follows the phone until the player saves a language',(t)async{
    final engine=_FirstLaunch();
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(390,844);
    addTearDown(t.view.reset);
    t.platformDispatcher.localeTestValue=const Locale('en','US');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    addTearDown(()=>appLanguage.value='ru');
    await t.pumpWidget(RepaintBoundary(key:shot,child:PreferansApp(engine:engine)));
    await t.pumpAndSettle();
    expect(find.text('Your first trick'),findsOneWidget);
    expect(engine.saved,isNull);
    final menu=find.byKey(const Key('language-menu'));
    expect(t.getSemantics(menu),isSemantics(
      label:'Language',value:'English',isButton:true,hasTapAction:true,
    ));
    expect(find.text('Русский'),findsNothing);
    await capture(t,'language-lesson');
    await t.tap(menu);
    await t.pumpAndSettle();
    expect(find.text('Русский').hitTestable(),findsOneWidget);
    expect(t.getSemantics(find.byKey(const Key('language-en'))),isSemantics(isSelected:true));
    await capture(t,'language-lesson-open');
    await t.tap(find.text('Русский'));
    await t.pumpAndSettle();
    expect(engine.writes,1);
    expect(find.text('Я уже умею'),findsOneWidget);
    expect(engine.saved!['language'],'ru');
    expect(engine.saved!['items']['main']['name'],'Игрок 1');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(PreferansApp(engine:engine));
    await t.pumpAndSettle();
    expect(find.text('Я уже умею'),findsOneWidget);
    expect(find.text('Русский'),findsOneWidget);
    expect(find.text('English'),findsNothing);
    await t.tap(menu);
    await t.pumpAndSettle();
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    expect(engine.writes,2);
    expect(engine.saved!['language'],'en');
    expect(find.text('Your first trick'),findsOneWidget);
    expect(engine.saved!['items']['main']['name'],'Player 1');
    expect(t.takeException(),isNull);
  });
  testWidgets('Dismiss language on a narrow phone without writing or skipping the lesson',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,568);
    t.platformDispatcher.textScaleFactorTestValue=2;
    t.platformDispatcher.localeTestValue=const Locale('ru');
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    addTearDown(()=>appLanguage.value='ru');
    final engine=_FirstLaunch();
    await t.pumpWidget(RepaintBoundary(key:shot,child:PreferansApp(engine:engine)));
    await t.pumpAndSettle();
    final field=find.byKey(const Key('language-menu'));
    await capture(t,'language-lesson-320');
    for(final back in [false,true]){
      await t.tap(field);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('language-ru')).hitTestable(),findsOneWidget);
      expect(find.byKey(const Key('language-en')).hitTestable(),findsOneWidget);
      if(back){
        await t.binding.handlePopRoute();
      }else{
        await capture(t,'language-lesson-open-320');
        await t.tapAt(const Offset(4,4));
      }
      await t.pumpAndSettle();
      expect(find.text('English'),findsNothing);
      expect(find.text('Ваша первая взятка'),findsOneWidget);
      expect(engine.writes,0);
      expect(engine.saved,isNull);
      expect(appLanguage.value,'ru');
    }
    expect(t.takeException(),isNull);
  });
  testWidgets('Keyboard selection in the lesson can be retried after a failed language save',(t)async{
    addTearDown(()=>appLanguage.value='ru');
    appLanguage.value='ru';
    final attempts=<String>[];
    await t.pumpWidget(MaterialApp(theme:clayTheme(),home:FirstLesson(
      progress:const {},
      onSave:(_)async=>fail('Language must not advance the lesson'),
      onStart:()async=>fail('Unexpected game'),
      onSkip:()async=>fail('Unexpected skip'),
      onLanguage:(code)async{
        attempts.add(code);
        if(attempts.length==1)throw const EngineFailure('write failed');
        appLanguage.value=code;
      },
    )));
    await t.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key)async{
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }
    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.tab);
    final field=find.byKey(const Key('language-menu'));
    expect(t.getSemantics(field),isSemantics(isFocused:true));
    await press(LogicalKeyboardKey.enter);
    final english=find.byKey(const Key('language-en'));
    expect(english.hitTestable(),findsOneWidget);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    expect(t.getSemantics(english),isSemantics(isFocused:true));
    await press(LogicalKeyboardKey.enter);
    expect(attempts,['en']);
    expect(appLanguage.value,'ru');
    final error=msgText('player_hub_002');
    expect(find.text(error).hitTestable(),findsOneWidget);
    expect(find.text('Ваша первая взятка'),findsOneWidget);
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(english);
    await t.pumpAndSettle();
    expect(attempts,['en','en']);
    expect(find.text(error),findsNothing);
    expect(find.text('Your first trick'),findsOneWidget);
  });
  test('Existing names and saved tables stay literal when language changes',(){
    final existing=<String,dynamic>{'selected':'main','items':<String,dynamic>{
      'main':<String,dynamic>{'name':'Игрок 1','favorite':{'names':['Игрок 1','Бот 1']}},
    }};
    final loaded=PlayerBook.onDevice(existing,'en');
    expect(loaded.language,'en');
    expect(loaded.withLanguage('en').items,existing['items']);
    expect(PlayerBook.onDevice(null,'es').language,'ru');
    final two=PlayerBook.onDevice(null,'ru').select('second',name:'Player 1');
    expect(two.withLanguage('en').items,two.items);
  });
  for (final locale in ['ru', 'en']) {
    testWidgets('Larger mode titles at 320 dp stack instead of breaking into columns ($locale)',(t)async {
      addTearDown(() => appLanguage.value = 'ru');
      appLanguage.value = locale;
      t.view.devicePixelRatio=1;
      t.view.physicalSize=const Size(320,569);
      t.platformDispatcher.textScaleFactorTestValue=1.45;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      var started=false;
      await t.pumpWidget(MaterialApp(theme:clayTheme(),home:Scaffold(
        bottomNavigationBar: MenuTabs(selected:1,onChanged:(_){}),
        body:LobbyTable(actions:[
          GoldAction(label:msgText('application_019'),subtitle:msgText('application_020', ['Sochi', 1]),onTap:()=>started=true),
          TextButton.icon(icon:const Icon(Icons.add_circle_outline),label:Text(msgText('application_021')),onPressed:()=>started=true),
          LobbyModes(online:(){},nearby:(){},manual:(){}),
        ]))));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text(msgText('application_037'))).dy,
          greaterThan(t.getBottomLeft(find.text(msgText('modeNearby'))).dy));
      expect(find.text(msgText('modeManual')).hitTestable(),findsOneWidget);
      expect(find.text(msgText('application_019')).hitTestable(),findsOneWidget);
      await t.tap(find.bySemanticsLabel(msgText('menu_004')));
      await t.pumpAndSettle();
      expect(started,isFalse);
      expect(t.takeException(),isNull);
    });
  }
  testWidgets('Modes fit above navigation at 320 dp and 130% without scrolling',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    t.platformDispatcher.textScaleFactorTestValue=1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(RepaintBoundary(key:shot,child:MaterialApp(
      debugShowCheckedModeBanner:false,theme:clayTheme(),home:Scaffold(
      bottomNavigationBar: MenuTabs(selected:1,onChanged:(_){}),
      body:LobbyTable(actions:[
        GoldAction(label:'Продолжить игру',subtitle:'Сочи  ·  Итог сдачи 1',onTap:(){}),
        const SizedBox(height:12),
        TextButton.icon(icon:const Icon(Icons.add_circle_outline),label:const Text('Новая игра'),onPressed:(){}),
        const SizedBox(height:16),
        LobbyModes(online:(){},nearby:(){},manual:(){}),
      ])))));
    await t.pumpAndSettle();
    await capture(t,'audit-home-320');
    expect(find.text('По Bluetooth').hitTestable(),findsOneWidget);
    expect(find.text('Счёт за столом').hitTestable(),findsOneWidget);
    expect(t.getBottomLeft(find.byKey(const Key('manual'))).dy,
      lessThanOrEqualTo(t.getTopLeft(find.byType(MenuTabs)).dy));
    expect(t.takeException(),isNull);
  });
  testWidgets('Narrow lobby keeps all tab indicators centered at large text scale', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    addTearDown(t.view.reset);
    int index = 1;
    await t.pumpWidget(MaterialApp(home: StatefulBuilder(builder: (context, update) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
        child: Scaffold(
          body: LobbyTable(actions: [
            GoldAction(label:'Продолжить игру', subtitle:'Сочи · Сдача 2', onTap:(){}),
            TextButton.icon(icon:const Icon(Icons.add_circle_outline),label:const Text('Новая игра'),onPressed:(){}),
            LobbyModes(nearby:(){},manual:(){}),
          ]),
          bottomNavigationBar: MenuTabs(selected:index, onChanged:(i)=>update(()=>index=i)),
        ),
      ))));
    await t.pumpAndSettle();
    expect(find.text('Vistokrat'), findsOneWidget);
    expect(find.text('Vistokrat'.toUpperCase()).evaluate().isNotEmpty, isFalse);
    await t.ensureVisible(find.text('Игра вживую'));
    expect(find.text('Игра вживую').hitTestable(), findsOneWidget);
    for(final i in [0,2,1]) {
      final tab = find.bySemanticsLabel(['Партии','Играть','Как играть'][i]);
      await t.tap(tab);
      await t.pumpAndSettle();
      expect(index,i);
      expect(t.getCenter(find.byKey(const Key('tab-indicator'))).dx,closeTo(t.getCenter(tab).dx,.01));
      expect(t.takeException(),isNull);
    }
  });
  testWidgets('Slow retry and double taps produce a single new game request', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 915);
    addTearDown(t.view.reset);
    final engine = _DelayedEngine();
    await t.pumpWidget(PreferansApp(engine:engine));
    await t.pumpAndSettle();
    final title = t.widget<MaterialApp>(find.byType(MaterialApp)).title;
    expect(title, 'Vistokrat');
    final retry = find.text('Повторить');
    final start = find.byKey(const Key('new-game'));
    await t.tap(retry);
    await t.tap(retry);
    await t.pump(const Duration(seconds:1));
    expect(engine.reads, 2);
    expect(start, findsNothing);
    engine.catalog.complete({
      'players':<String,dynamic>{'selected':'main','language':'ru','items':<String,dynamic>{
        'main':<String,dynamic>{'name':'Игрок 1'}}},
      'games':[], 'variants':<String,dynamic>{},
      'profiles':[<String,dynamic>{
        'profile':'sochi','progress':[1,2],'starts':[6,7],'target':20,
        'escape':0,'zero':'mountain',
        for(final key in ['stalingrad','whist_ten','half','gentle','return_half',
          'second_responsible','open_lead','kitty_bonus','reject_kitty',
          'no_kitty_misere','shared_misere','blind','repeat_pass','exit_on_loss',
          'reveal_pass','dealer_zero'])key:false,
      }],
    });
    await t.pumpAndSettle();
    final playTab = find.bySemanticsLabel('Играть');
    for (final label in ['Партии', 'Играть', 'Как играть']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(find.text(label), findsOneWidget);
    }
    await t.tap(playTab);
    await t.tap(playTab);
    await t.pumpAndSettle();
    expect(engine.creates, 0);
    expect(find.byType(Setup), findsNothing);
    final indicator = find.byKey(const Key('tab-indicator'));
    expect(t.getCenter(indicator).dx, closeTo(t.getCenter(playTab).dx, .01));
    expect(t.getSize(indicator).height, lessThanOrEqualTo(3));
    expect(t.getTopLeft(indicator).dy, t.getTopLeft(playTab).dy);
    final openAgain = t.widget<FilledButton>(start).onPressed!;
    await t.tap(start);
    openAgain();
    await t.pumpAndSettle();
    expect(find.byType(Setup, skipOffstage:false), findsOneWidget);
    final submit = find.byKey(const Key('setup-submit'));
    final submitAgain = t.widget<FilledButton>(submit).onPressed!;
    await t.tap(submit);
    submitAgain();
    await t.pump();
    await t.pump(const Duration(milliseconds:600));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.tap(start);
    await t.tap(find.bySemanticsLabel('Как играть'));
    await t.pump(const Duration(milliseconds:400));
    expect(find.byType(TableScreen), findsNothing);
    expect(find.byType(Setup), findsNothing);
    expect(engine.creates, 1);
    engine.create.completeError(const EngineFailure('retry'));
    await t.pumpAndSettle();
    expect(find.text('retry'), findsOneWidget);
    await t.tap(start);
    await t.pumpAndSettle();
    expect(find.byType(Setup), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
