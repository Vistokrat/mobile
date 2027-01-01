import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online_api.dart';
import 'package:preferans/online_player.dart';
import 'package:preferans/social.dart';

typedef _Map = Map<String, dynamic>;
const peer = 'ABCDEF234567';
const inbox = 'ABCDEFFFFF2345672345672345';
const receipt = 'MNOPQRSTUV2345672345672345';

Map<String,dynamic> row() => {
  'id':peer,'nick':'Маша','relation':'friend','channel':inbox,'status':'hidden','unread':1,
};
Map<String,dynamic> note() => {'id':receipt,'mine':false,'text':'Привет ♠','at':1800000001};
Map<String,dynamic> history() => {'channel':inbox,'unread':1,'messages':[note()]};
Map<String,dynamic> book() => {'visible':false,'contacts':[row()]};

class _Profile implements OnlineStore {
  int writes=0;
  @override
  Future<String?> read() async => jsonEncode({'key':'c'*64});
  @override
  Future<void> save(String? value) async => writes++;
}

class _Transport implements OnlineTransport {
  List<String> routes=[];
  _Map Function(String route, _Map body)? response;
  @override
  Future<_Map> post(String route,_Map body,{required String? session,required bool Function() current})async{
    routes.add(route);
    expect(current(),isTrue);
    if(route=='create')return {'token':'b'*26,'seat':0,'room':'123456'};
    expect(session,isNull);
    expect(body.remove('profileKey')=='c'*64,isTrue);
    return response!(route,body);
  }
  @override
  void disconnect(){}
}

void main(){
  final invalid = throwsA(isA<OnlineError>().having((e)=>e.code,'code','invalid_response'));
  test('contacts only expose presence and channels after mutual consent',(){
    final parsed=FriendBook.parse(book());
    expect(parsed.visible,isFalse);
    expect(parsed.find(peer)?.nick,'Маша');
    expect(parsed.find(peer)?.status,'hidden');
    expect(parsed.find(peer)?.unread,1);
    expect(parsed.find('')?.channel,isNull);
    for(final relation in ['blocked','incoming','outgoing']){
      final limited={'id':peer,'relation':relation,if(relation!='blocked') 'nick':'Nina'};
      expect(FriendBook.parse({'contacts':[limited],'visible':false}).find(peer)?.channel,isNull);
      for(final key in ['status','unread','channel']){
        expect(()=>FriendBook.parse({'contacts':[{...limited,key:row()[key]}],'visible':false}),invalid);
      }
    }
    for(final bad in [
      {...book(),'contacts':[row(),row()]},{...book(),'visible':null},
      {...book(),'contacts':[null]},{...book(),'contacts':null},
      {...book(),'token':'x'},
      for(final patch in [
        {'relation':'admin'},{'status':'Online right now'},{'id':'wrong'},
        {'unread':-1},{'unread':51},{'nick':'\n'},{'channel':''},{'key':'secret'}
      ]){...book(),'contacts':[{...row(),...patch}]},
    ]){
      expect(()=>FriendBook.parse(bad),invalid);
    }
  });

  test('messages stay in their channel with bounded plain text and a valid receipt',(){
    expect(ChatPage.parse(history(),inbox).lines.single.text,'Привет ♠');
    for(final bad in [
      {...history(),'channel':receipt},{...history(),'messages':[note(),note()]},
      {...history(),'unread':2},{...history(),'accepted':receipt},
      {...history(),'messages':List.filled(51,note())},
      for(final patch in [
        {'at':-1},{'id':'bad'},{'mine':'true'},{'text':null},{'text':'x\nx'},
        {'text':'x\u202ex'},{'text':'🎴'*241},{'text':' '},{'token':'t'},
      ]){...history(),'messages':[{...note(),...patch}]},
    ]){
      expect(()=>ChatPage.parse(bad,inbox),invalid);
    }
    expect(()=>ChatPage.parse(history(),inbox,sent:'Hi'),invalid);
    expect(()=>ChatPage.parse({...history(),'accepted':receipt},inbox,sent:'Привет ♠'),invalid);
    expect(()=>ChatPage.parse({...history(),'messages':[{...note(),'mine':true}],
        'unread':0,'accepted':receipt},inbox,sent:'Different'),invalid);
  });

  test('authenticated social calls never send a table credential or touch persistent stores',()async{
    final transport=_Transport(),profile=_Profile();
    final api=OnlineApi(transport:transport);
    final player=OnlinePlayer(api,profile);
    addTearDown(api.close);
    await api.create(6,5);
    transport.response=(route,args){
      expect(route,'friends'); expect(args,{'action':'list'});
      return book();
    };
    final person=(await player.friends()).find(peer)!;
    transport.response=(route,args){
      expect(route,'pulse');expect(args,{'active':false});return {'ok':true};
    };
    await player.pulse(false);
    final draft=ChatDraft('За стол?');
    transport.response=(route,args){
      expect(route,'messages');expect(args,{'peer':peer,'channel':inbox,'text':'За стол?','request':draft.request});
      return {'channel':inbox,'accepted':receipt,'unread':0,'messages':[{...note(),'mine':true,'text':'За стол?'}]};
    };
    for(var i=0;i<2;i++){
      final answer=await player.messages(person,draft:draft);
      expect(answer.lines.single.text,'За стол?');
    }
    transport.response=(route,args){
      expect(route,'messages');expect(args,{'peer':peer,'channel':inbox,'seen':receipt});return history();
    };
    await player.messages(person,seen:receipt);
    expect(transport.routes,['create','friends','pulse','messages','messages','messages']);
    expect(api.connected,isTrue);
    expect(profile.writes,0);
    expect(()=>ChatDraft('x'*241),throwsA(isA<OnlineError>()));
    await expectLater(player.friends(action:'request',peer:'bad!'),throwsA(isA<OnlineError>()));
    expect(transport.routes,hasLength(6));
  });
}
