import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/scores.dart';
import 'package:preferans/secretary.dart';
import 'package:preferans/guide.dart';
import 'package:preferans/setup.dart';
import 'package:preferans/engine.dart';

Data _manual()=> {
  'names':['Лев','Анна','Игорь'],'humans':3,'active':[0,1,2],'dealer':2,
  'closed':false,'deal':1,'history':[],'draft':[],'segments':[],'_rev':1,
  'rules':<String,dynamic>{'profile':'sochi','target':20,'starts':[6],
    'stalingrad':false,'whist_ten':true,'escape':0,'return_half':false},
  'ledger':<String,dynamic>{'stage':0},
};

void main(){
  test('An observed balance change never survives a correction or a missed deal',(){
    final first=_manual()..['balances']=[0,0,0];
    final second=_manual()..['balances']=[-320,640,-320]..['history']=[{}];
    final third=_manual()..['balances']=[-140,520,-380]..['history']=[{},{}];
    final change=dealChange(first,second,null);
    expect(change,[-320,640,-320]);
    expect(dealChange(second,third,change),[180,-120,-60]);
    expect(dealChange(second,second,change),change);
    expect(dealChange(first,third,null),isNull);
    expect(dealChange(null,second,change),isNull);
    expect(dealChange(second,third,change,reset:true),isNull);
  });
  testWidgets('11 tricks identify the seat even when two values are empty', (t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,600);
    addTearDown(t.view.reset);
    final sent=<Data>[];
    await t.pumpWidget(MaterialApp(home:Scaffold(
      body:Secretary(state:_manual(),send:sent.add,busy:false))));
    await t.tap(find.byKey(const Key('sec-mode')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sec-kind-pass')));
    await t.pumpAndSettle();
    final field=find.byKey(const Key('sec-tricks-1'));
    await t.ensureVisible(field);
    await t.enterText(field,'11');
    await t.pumpAndSettle();
    final submit=find.byKey(const Key('sec-submit'));
    await t.ensureVisible(submit);
    await t.tap(submit);
    await t.pumpAndSettle();
    expect(sent,isEmpty);
    expect(find.text('Анна · не больше 10 взяток'),findsOneWidget);
    expect(find.textContaining('включая нули'),findsNothing);
    expect(t.takeException(),isNull);
  });
  testWidgets('Large type keeps lesson and setup reachable on a narrow phone',(t)async{
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(320,568);
    addTearDown(t.view.reset);
    Widget page(Widget child)=>MaterialApp(home:child,builder:(context,page)=>MediaQuery(
      data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(1.6)),
      child:page!));
    await t.pumpWidget(page(Guide(exercise:const SizedBox(),onFinish:(){})));
    final button=find.text('Начать обучение');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byType(Lesson),findsOneWidget);
    expect(t.takeException(),isNull);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pumpWidget(page(Setup(manual:false,presets:[
      <String,dynamic>{'profile':'sochi','progress':[1],'starts':[6],
      'target':20,'escape':0,'zero':'mountain',
        for(final key in ['stalingrad','whist_ten','half','gentle','return_half',
          'second_responsible','open_lead','kitty_bonus','reject_kitty',
          'no_kitty_misere','shared_misere','blind','repeat_pass','exit_on_loss',
          'reveal_pass','dealer_zero'])key:false,
      }],variants:const {})));
    await t.pumpAndSettle();
    expect(find.text('Раздать карты').hitTestable(),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}
