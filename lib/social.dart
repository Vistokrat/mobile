// Public IDs identify players. They are never login credentials.
// A contact response and a chat response have deliberately disjoint schemas.
import 'dart:convert';
import 'dart:math';

import 'online_contract.dart';

typedef _Json = Map<String, dynamic>;
final _profileId = RegExp(r'^[A-Z2-7]{12}$');
final _opaque = RegExp(r'^[a-zA-Z2-7]{26,64}$');
final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069\ufffd\ud800-\udfff]',unicode:true);

bool validPublicId(String id) => _profileId.hasMatch(id);
bool validPrivateMessage(String text) =>
    text.isNotEmpty && text.trim() == text && text.runes.length <= 240 &&
    !_controls.hasMatch(text) &&
    // The Go JSON writer also escapes <, >, and & when encoding strings.
    utf8.encode(jsonEncode(text).replaceAll(RegExp('[<>&]'),r'\u0000')).length <= 1024;

Never _invalid() => throw const OnlineError('invalid_response');

final class FriendContact {
  const FriendContact._(this.id,this.relation,this.nick,{this.status,this.channel,this.unread=0});
  final String id, relation;
  final String? nick, status, channel;
  final int unread;
  bool get mutual => relation=='friend';

  factory FriendContact._parse(dynamic data){
    if(data is! _Json) _invalid();
    final id=data['id'],nick=data['nick'],kind=data['relation'];
    if(id is! String || !validPublicId(id)) _invalid();
    if(kind=='blocked' && data.length==2) return FriendContact._(id,'blocked',null);
    if(nick is! String || !validNickname(nick)) _invalid();
    if((kind=='outgoing'||kind=='incoming') && data.length==3) {
      return FriendContact._(id,kind as String,nick);
    }
    final status=data['status'],remaining=data['unread'],channel=data['channel'];
    if(kind!='friend'|| data.length!=6 || status is! String ||
       !const {'online','offline','recent','hour','day','hidden'}.contains(status)||
       remaining is! int || remaining<0 || remaining>50 ||
       channel is! String || !_opaque.hasMatch(channel)) {
      _invalid();
    }
    return FriendContact._(id,'friend',nick,status:status,channel:channel,unread:remaining);
  }
}

final class FriendBook {
  const FriendBook._(this.visible,this.contacts);
  final bool visible;
  final List<FriendContact> contacts;

  FriendContact? find(String id) => contacts.where((c)=>c.id==id).firstOrNull;
  bool get hasNews => contacts.any((c)=>c.unread>0 || c.relation=='incoming');

  factory FriendBook.parse(Map<String,dynamic> data){
    final list=data['contacts'],visible=data['visible'];
    if(data.length!=2||list is! List||list.length>144||visible is! bool) _invalid();
    final contacts=list.map(FriendContact._parse).toList(growable:false);
    final ids=<String>{}, channels=<String>{};
    for(final c in contacts){
      if(!ids.add(c.id)||(c.channel!=null && !channels.add(c.channel!))) _invalid();
    }
    return FriendBook._(visible,List.unmodifiable(contacts));
  }
}

// Retain the same id only while this exact draft is awaiting confirmation.
final class ChatDraft {
  ChatDraft(this.text):request=_requestId(){
    if(!validPrivateMessage(text)) throw const OnlineError('bad_message');
  }
  final String text, request;
  static String _requestId(){
    final random=Random.secure();
    return List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }
}

final class ChatLine {
  const ChatLine._(this.id,this.mine,this.text,this.time);
  final String id,text;
  final bool mine;
  final DateTime time;
  factory ChatLine._parse(dynamic data){
    if(data is! _Json || data.length!=4) _invalid();
    final id=data['id'],text=data['text'],mine=data['mine'],at=data['at'];
    if(id is! String||!_opaque.hasMatch(id)||text is! String||!validPrivateMessage(text)||
       mine is! bool||at is! int||at<0||at>253402300799) {
      _invalid();
    }
    return ChatLine._(id,mine,text,DateTime.fromMillisecondsSinceEpoch(at*1000));
  }
}

final class ChatPage {
  const ChatPage._(this.lines,this.unread);
  final List<ChatLine> lines;
  final int unread;
  factory ChatPage.parse(Map<String,dynamic> data,String channel,{String? sent}){
    final list=data['messages'],unread=data['unread'],accepted=data['accepted'];
    if(data['channel']!=channel || !_opaque.hasMatch(channel) ||
       list is! List || list.length>50 || unread is! int || unread<0 ||
       (sent==null? data.length!=3:data.length!=4||accepted is! String)) {
      _invalid();
    }
    final lines=list.map(ChatLine._parse).toList(growable:false);
    if(lines.map((m)=>m.id).toSet().length!=lines.length ||
       unread>lines.where((m)=>!m.mine).length ||
       (sent!=null && !lines.any((m)=>m.mine && m.id==accepted && m.text==sent))) {
      _invalid();
    }
    return ChatPage._(List.unmodifiable(lines),unread);
  }
}
