import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:preferans/main.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/bridge/frb_generated.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/secretary.dart';
import 'package:preferans/scores.dart';
import 'package:preferans/pool_board.dart';
import 'table_test.dart' show capture,shot;
import 'journey_probe.dart';
import 'package:flutter/services.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for(final font in ['Manrope','Lora','MaterialIcons']){
      final loader=FontLoader(font)..addFont(rootBundle.load(
        font=='MaterialIcons'?'fonts/MaterialIcons-Regular.otf':'assets/fonts/$font.ttf'));
      await loader.load();
    }
  });
  testWidgets('Score sheet adapts from traditional layout to six on 320px', (t) async {
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,640);
    addTearDown(t.view.reset);
    for(final n in [3,4,6]){
      final names=['Иван','Софья','Георгий','Мария','Ярослав','Александр'];
      final data=<String,dynamic>{
        'names':names.take(n).toList(),'history':[],'closed':false,'audited':true,
        'balances':switch(n){3=>[640,-320,-320],4=>[840,-120,-120,-600],_=>[1040,80,80,-400,-400,-400]},'segments':[],
        'rules':{'profile':'sochi','target':20},'ledger':{
          'pool':[4,...List.filled(n-1,0)],'mountain':List.filled(n,0),
          'whists':List.generate(n,(i)=>List.generate(n,(j)=>j==0 && (i==1||i==2)?8:0)),
        },
      };
      await t.pumpWidget(RepaintBoundary(key:shot,child:MaterialApp(
        debugShowCheckedModeBanner:false,
        theme:ThemeData.dark().copyWith(textTheme:ThemeData.dark().textTheme.apply(fontFamily:'Manrope')),
        home:Scaffold(backgroundColor:const Color(0xff092e28),body:SingleChildScrollView(
          padding:const EdgeInsets.all(14),child:Sheet(key:ValueKey(n),data:data))))));
      await t.pumpAndSettle();
      expect(find.text(switch(n){3=>'+5 1/3',4=>'+7',_=>'+8 2/3'}),findsOneWidget);
      if(n<5){
        await t.tap(find.byKey(const Key('paper-view')));
        await t.pumpAndSettle();
        await Scrollable.ensureVisible(t.element(find.byType(PoolBoard)),alignment:.87);
        await t.pumpAndSettle();
        await capture(t,'sheet-$n');
      }else{
        expect(find.byKey(const Key('paper-view')),findsNothing);
        await t.tap(find.text('Кто на кого записал'));
        await t.pumpAndSettle();
        expect(find.descendant(of:find.byType(ExpansionTile),matching:find.text('Александр')),findsNWidgets(5));
        expect(find.text('Александр'),findsNWidgets(6));
      }
      expect(t.takeException(),isNull);
    }
  });
  testWidgets('Real Flutter root, secretary preview, save, reopen, live deal', (t)async{
    t.platformDispatcher.localeTestValue=const Locale('ru');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(390,844);
    addTearDown(t.view.reset);
    final folder=Directory('build/test_native/${uniqueId()}')..createSync(recursive:true);
    final engine=(await t.runAsync(()=>Engine.start(testFolder:folder,
      library:File('../engine/target/debug/preferans_engine.dll').absolute.path)))!;
    addTearDown(()async{
      await engine.log.flush();
      RustLib.dispose();
      for(final file in folder.listSync().whereType<File>()){file.deleteSync();}
      folder.deleteSync();
    });
    // A previous menu can be visible while Rust is still refreshing its catalog.
    // pumpAndSettle alone advances virtual time, not the native worker.
    Future<void> waitForNative()async{
      final deadline=Stopwatch()..start();
      while(engine.log.active!=null && deadline.elapsed<const Duration(seconds:15)){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
        await t.pump(const Duration(milliseconds:100));
      }
      expect(engine.log.active,isNull,reason:'Native request did not complete');
    }
    final probe=JourneyProbe(engine,'full');
    Future<void> waitFor(Finder f)=>probe.wait(t,f);
    Finder key(String k)=>find.byKey(Key(k));
    Future<void> tap(String k)async{
      await t.ensureVisible(key(k));
      await t.pumpAndSettle();
      await t.tap(key(k));
      await t.pump();
      await t.pump(const Duration(milliseconds:400));
    }
    await t.pumpWidget(RepaintBoundary(key:shot,child:PreferansApp(engine:engine)));
    await waitFor(find.text('Я уже умею'));
    await t.tap(find.text('Я уже умею'));
    await t.pump();
    await waitFor(key('manual'));
    expect(find.byTooltip('Диагностика'),findsNothing);
    await capture(t,'lobby');
    await tap('manual');
    await tap('setup-submit');
    await waitFor(find.byType(Secretary));
    await capture(t,'secretary');
    await tap('guide');
    await t.pumpAndSettle();
    expect(find.text('Договорённости'), findsOneWidget);
    await capture(t,'help');
    await t.tapAt(const Offset(20,50));
    await t.pumpAndSettle();
    await tap('sec-kind-pass');
    await tap('sec-seat-count-0');
    await tap('sec-digit-4');
    await tap('sec-digit-3');
    expect(t.testTextInput.isVisible,isFalse);
    await tap('sec-submit');
    await waitFor(key('commit'));
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(t.widget<Secretary>(find.byType(Secretary)).state['history'],isEmpty);
    await tap('sec-mode');
    for(int i=0;i<2;i++){
      await t.ensureVisible(key('sec-tricks-$i'));
      await t.enterText(key('sec-tricks-$i'),['4','3'][i]);
    }
    await tap('sec-submit');
    await waitFor(key('commit'));
    await capture(t,'review');
    expect(find.text('Счёт проверен'),findsOneWidget);
    expect(find.text('Как посчитали'),findsOneWidget);
    await tap('paper-view');
    await t.pumpAndSettle();
    await t.ensureVisible(find.textContaining('От центра к краю'));
    await t.pumpAndSettle();
    await capture(t,'paper');
    final preview=probe.mark;
    await tap('commit');
    await probe.wait(t,find.textContaining('Сдача 2'),operation:'record',after:preview);
    expect(key('sec-score'),findsOneWidget);
    final recorded=probe.mark;
    await t.tap(find.byType(BackButton).hitTestable());
    await probe.wait(t,find.textContaining('Сочи  ·  Сдача 2'),operation:'catalog',after:recorded);
    expect(find.text('Продолжить запись'),findsOneWidget);
    expect(find.textContaining('Сочи  ·  Сдача 2'),findsOneWidget);
    await t.tap(find.textContaining('Сочи  ·  Сдача 2'));
    await waitFor(find.byType(Secretary));
    expect(t.widget<Secretary>(find.byType(Secretary)).state['history'],hasLength(1));
    final manual=t.widget<Secretary>(find.byType(Secretary)).state;
    expect(manual['history'][0]['result']['tricks'],[4,3,3]);
    expect(manual['balances'],[-800,400,400]);
    await t.tap(find.byType(BackButton).hitTestable());
    await waitFor(key('new-game'));
    await waitForNative();
    await tap('new-game');
    await waitFor(key('setup-submit'));
    await tap('setup-submit');
    await waitFor(find.byType(LiveTable));
    await waitFor(key('live-action-pass'));
    await capture(t,'live');
    if(key('live-more').evaluate().isNotEmpty){
      await tap('live-more');
      await t.pumpAndSettle();
      await capture(t,'auction');
      await t.tapAt(const Offset(10,80));
      await t.pumpAndSettle();
    }
    await tap('live-action-pass');
    for(int i=0;i<250;i++){
      await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
      await t.pump(const Duration(milliseconds:400));
      if(find.byType(LiveTable).evaluate().isEmpty)break;
      final table=t.widget<LiveTable>(find.byType(LiveTable));
      if(table.busy||table.state['bot']==true)continue;
      final actions=table.state['game']['actions'] as List;
      final act=actions.firstWhere((a)=>a['id']=='pass',orElse:()=>actions.first);
      table.send({'op':'act','id':act['id']});
    }
    await waitFor(find.text('Следующая сдача'));
    t.view.physicalSize=const Size(320,600);
    t.platformDispatcher.textScaleFactorTestValue=1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    final title=find.text('Итог сдачи 1');
    expect(title,findsOneWidget);
    final bounds=t.getRect(title);
    expect(bounds.left,greaterThanOrEqualTo(t.getRect(find.byType(BackButton)).right));
    expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines,isFalse);
    expect(bounds.right,lessThanOrEqualTo(t.getRect(key('guide')).left));
    expect(t.takeException(),isNull);
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize=const Size(390,844);
    await t.pumpAndSettle();
    await capture(t,'after');
    // Both records share the test database. Clearing the lost game must
    // preserve the unfinished secretary sheet, even after reopening it.
    // The score sheet keeps its determinate pool bars visible behind dialogs.
    // Only an indeterminate indicator represents a pending action here.
    final pending=find.byWidgetPredicate(
      (widget)=>widget is LinearProgressIndicator && widget.value==null,
      description:'pending table action',
    );
    Future<void> click(Finder target)async{
      await waitFor(target);
      await waitForNative();
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pump();
      await t.pump(const Duration(milliseconds:450));
      for(int i=0;i<140 && pending.evaluate().isNotEmpty;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
        await t.pump(const Duration(milliseconds:100));
      }
      expect(pending,findsNothing);
    }
    await click(find.byTooltip('Меню партии'));
    await click(find.text('Сдаться'));
    await click(find.text('Назад'));
    expect(find.text('Следующая сдача'),findsOneWidget);
    await click(find.byTooltip('Меню партии'));
    await click(find.text('Сдаться'));
    await click(find.text('Сдаться'));
    await click(find.text('В главное меню'));
    await waitFor(find.text('Продолжить запись'));
    t.view.physicalSize=const Size(320,600);
    await t.pumpAndSettle();
    await click(find.bySemanticsLabel('Партии'));
    await click(find.byTooltip('Очистить историю'));
    await click(find.text('Назад'));
    expect(find.textContaining('Вы сдались'),findsOneWidget);
    await click(find.byTooltip('Очистить историю'));
    await click(find.text('Очистить'));
    await waitFor(find.byType(ListTile));
    expect(find.textContaining('Вы сдались'),findsNothing);
    await click(find.bySemanticsLabel('Играть'));
    await click(find.text('Продолжить запись'));
    await waitFor(find.byType(Secretary));
    expect(t.widget<Secretary>(find.byType(Secretary)).state['balances'],[-800,400,400]);
    await click(find.byTooltip('Меню партии'));
    expect(find.text('Сдаться'),findsNothing);
    await click(find.text('Отменить партию'));
    await click(find.text('Отменить партию'));
    await waitFor(find.byType(FilledButton).hitTestable());
    await click(find.bySemanticsLabel('Партии'));
    await waitFor(find.textContaining('Здесь появятся'));
    await click(find.bySemanticsLabel('Как играть'));
    await waitFor(find.text('Научиться играть'));
    expect(find.text('Разобрать сдачу'),findsOneWidget);
    await click(find.bySemanticsLabel('Партии'));
    expect(find.textContaining('Здесь появятся'),findsOneWidget);
    expect(t.takeException(),isNull);
    await t.pumpWidget(const SizedBox.shrink());
  },skip:!Platform.isWindows);
}
