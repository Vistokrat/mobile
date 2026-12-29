import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/menu.dart';
import 'package:preferans/live_table.dart';
import 'dart:ui' show SemanticsAction;
import 'live_table_test.dart' show screen,state;

void main(){
  void perform(WidgetTester t, Finder target, SemanticsAction action) {
    final node=t.getSemantics(target);
    expect(node.getSemanticsData().hasAction(action),isTrue);
    node.owner!.performAction(node.id, action);
  }
  testWidgets('A semantic hold is timed and the face is hidden on release',(t)async{
    final sent=<Map<String,dynamic>>[];
    final view=state()..['peek']=<String,dynamic>{'pending':true,'card':31,'target':1,'watch_ms':1250};
    await t.pumpWidget(screen(view,sent));
    final card=find.byKey(const Key('corner-card'));
    final face=find.bySemanticsLabel('Туз червей');
    expect(face,findsNothing);
    perform(t,card,SemanticsAction.longPress);
    await t.pump(const Duration(milliseconds:300));
    expect(face,findsNothing);
    await t.pump(const Duration(milliseconds:250));
    expect(face,findsOneWidget);
    perform(t,card,SemanticsAction.tap);
    await t.pump();
    expect(face,findsNothing);
    expect(sent.single['revealed'],isTrue);
    expect(sent.single['op'],'peek_finish');
    expect(sent.single['held_ms'],isNonNegative);
  });
  testWidgets('A short tap away from the corner spends the attempt without revealing',(t)async{
    final sent=<Map<String,dynamic>>[];
    final view=state()..['peek']=<String,dynamic>{'pending':true,'card':31,'target':1,'watch_ms':1250};
    await t.pumpWidget(screen(view,sent));
    final card=find.byKey(const Key('corner-card'));
    await t.tapAt(t.getTopLeft(card)+const Offset(5,5));
    await t.pump(const Duration(seconds:1));
    expect(sent.single['revealed'],isFalse);
    expect(find.bySemanticsLabel('Туз червей'),findsNothing);
  });
  testWidgets('Holding away from the corner counts elapsed time from first contact',(t)async{
    final sent=<Map<String,dynamic>>[];
    final view=state()..['peek']=<String,dynamic>{'pending':true,'card':31,'target':1,'watch_ms':1250};
    await t.pumpWidget(screen(view,sent));
    final card=find.byKey(const Key('corner-card'));
    final point=t.getTopLeft(card)+const Offset(24,24);
    final hold=await t.startGesture(point);
    await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:80)));
    await t.pump(const Duration(milliseconds:100));
    expect(find.bySemanticsLabel('Туз червей'),findsNothing);
    await t.pump(const Duration(milliseconds:550));
    expect(find.bySemanticsLabel('Туз червей'),findsOneWidget);
    await hold.up();
    await t.pump();
    expect(sent.single['held_ms'],greaterThanOrEqualTo(70));
    expect(sent.single['revealed'],isTrue);
    expect(find.bySemanticsLabel('Туз червей'),findsNothing);
  });
  testWidgets('A nearby non-corner drag starts immediately but cannot unfold',(t)async{
    final actions=<String>[];
    await t.pumpWidget(MaterialApp(home:NetworkCorner(
      name:'Игрок 3',card:null,onLift:()=>actions.add('lift'),
      onReveal:()=>actions.add('unfold'),onClose:()=>actions.add('close'))));
    final card=find.byKey(const Key('nearby-corner'));
    final touch=await t.startGesture(t.getCenter(card));
    expect(actions,['lift']);
    await touch.moveBy(const Offset(-100,-100));
    await t.pump(const Duration(milliseconds:600));
    expect(actions,['lift']);
    await touch.up();
    await t.pump();
    expect(actions,['lift','close']);
  });
  testWidgets('A nearby semantic hold waits for host authorization and ignores late replies',(t)async{
    final actions=<String>[];
    Future<void> display(int? id)=>t.pumpWidget(MaterialApp(home:NetworkCorner(
      name:'Игрок 3',card:id,onLift:()=>actions.add('lift'),
      onReveal:()=>actions.add('unfold'),onClose:()=>actions.add('close'))));
    await display(null);
    final card=find.byKey(const Key('nearby-corner'));
    final face=find.bySemanticsLabel('Туз червей');
    perform(t,card,SemanticsAction.longPress);
    await t.pump(const Duration(milliseconds:300));
    expect(actions,['lift']);
    expect(face,findsNothing);
    await t.pump(const Duration(milliseconds:250));
    expect(actions,['lift','unfold']);
    expect(face,findsNothing);
    await display(31);
    expect(face,findsOneWidget);
    perform(t,card,SemanticsAction.tap);
    await t.pump();
    await display(31);
    expect(face,findsNothing);
    expect(actions,['lift','unfold','close']);
  });
  for(final mode in ['early','late','cancel','short','background']){
    testWidgets('one corner attempt: $mode',(t)async{
      final sent=<Map<String,dynamic>>[];
      final view=state()..['peek']=<String,dynamic>{'pending':true,'card':31,'target':1,'watch_ms':1250};
      await t.pumpWidget(screen(view,sent));
      expect(find.text('Туз червей'),findsNothing);
      final card=find.byKey(const Key('corner-card'));
      final g=await t.startGesture(t.getBottomRight(card)-const Offset(20,20));
      if(mode!='short')await g.moveBy(const Offset(-100,-100));
      await t.pump();
      if(mode=='late'){
        // The game measures real monotonic time, independent of Flutter's frame clock.
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds:1300)));
        await t.pump(const Duration(milliseconds:30));
        expect(sent.single['held_ms'],greaterThanOrEqualTo(1250));
      }
      if(mode=='background'){
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      if(mode=='cancel'){await g.cancel();}else{await g.up();}
      await t.pump();
      expect(sent.single['op'],'peek_finish');
      expect(sent.single['revealed'],mode=='early'||mode=='late');
    });
  }
  testWidgets('press responds on down, cancellation never opens a game',(t)async{
    int calls=0;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:GoldAction(label:'Старт',onTap:()=>calls++))));
    final g=await t.startGesture(t.getCenter(find.text('Старт')));
    await t.pump();
    expect(t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,lessThan(1));
    expect(calls,0);
    await g.cancel();
    await t.pumpAndSettle();
    expect(calls,0);
    expect(t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,1);
  });
}
