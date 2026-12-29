import 'dart:io';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/main.dart';
import 'package:preferans/deck.dart';

const shot=Key('frame');
Future<void> capture(WidgetTester t,String name) async {
  if(!const bool.fromEnvironment('PREVIEW')) return;
  await t.runAsync(() async {
    final box=t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    final image=await box.toImage(pixelRatio:1.5);
    final data=await image.toByteData(format:ui.ImageByteFormat.png);
    final file=File('preview/$name.png');
    file.parent.createSync(recursive:true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for(final font in ['Manrope','Lora','MaterialIcons']){
      final loader=FontLoader(font)..addFont(rootBundle.load(
        font=='MaterialIcons'?'fonts/MaterialIcons-Regular.otf':'assets/fonts/$font.ttf'));
      await loader.load();
    }
  });
  for(final size in const [Size(390,844),Size(320,640)]){
    testWidgets('Table ${size.width}',(t)async{
      t.view.devicePixelRatio=1;
      t.view.physicalSize=size;
      addTearDown(t.view.reset);
      await t.pumpWidget(const RepaintBoundary(key:shot,child:PreferansApp(training:true)));
      await t.pumpAndSettle();
      expect(t.takeException(),isNull);
      await capture(t,'table-${size.width.toInt()}');
      await t.tapAt(Offset(10,size.height/2));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(find.byKey(const Key('play'))).onPressed,isNull);
      Future<void> tapCard(String key) async{
        final rect=t.getRect(find.byKey(Key(key)));
        await t.tapAt(rect.topLeft+Offset(14,rect.height*.33));
        await t.pumpAndSettle();
      }
      await tapCard('queen-diamond');
      expect(find.text('Сначала нужно ответить в масть'),findsOneWidget);
      await t.tapAt(t.getCenter(find.byKey(const Key('ace-spade'))));
      await t.pumpAndSettle();
      expect(find.text('Туз пик'),findsOneWidget);
      expect(t.getBottomLeft(find.text('Туз пик')).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('ace-spade'))).dy));
      await capture(t,'selected-${size.width.toInt()}');
      await t.tapAt(t.getTopLeft(find.byKey(const Key('ace-spade')))+const Offset(11,7));
      await t.pumpAndSettle();
      expect(find.text('Выберите пику'),findsOneWidget);
      await tapCard('ace-spade');
      await t.tap(find.byKey(const Key('play')));
      await t.pumpAndSettle();
      expect(find.text('Ваша взятка'),findsOneWidget);
      await capture(t,'result-${size.width.toInt()}');
      await t.tap(find.byTooltip('Счёт'));
      await t.pumpAndSettle();
      expect(find.text('Счёт взяток'),findsOneWidget);
      expect(find.text('1'),findsOneWidget);
      await t.tapAt(const Offset(15,35));
      await t.pumpAndSettle();
      await t.tap(find.text('Ещё раз'));
      await t.pumpAndSettle();
      await tapCard('eight-spade');
      await t.tap(find.byKey(const Key('play')));
      await t.pumpAndSettle();
      expect(find.text('Взятка Льва'),findsOneWidget);
      await t.tap(find.byTooltip('Колода'));
      await t.pumpAndSettle();
      final deck=t.widget<GridView>(find.byType(GridView)).childrenDelegate as SliverChildListDelegate;
      expect(deck.children.cast<FlipCard>().map((c)=>c.card).toSet().length,32);
      await t.tap(find.byType(FlipCard).first);
      await t.pumpAndSettle();
      expect(t.widget<CardModel>(find.byType(CardModel).first).flip,greaterThan(3));
      await capture(t,'deck-${size.width.toInt()}');
      await t.tap(find.byType(FlipCard).first);
      await t.pumpAndSettle();
      expect(t.widget<CardModel>(find.byType(CardModel).first).flip,0);
      await t.drag(find.byType(GridView),const Offset(0,-1200));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('7 бубны'),findsOneWidget);
      expect(t.takeException(),isNull);
    });
  }
}
