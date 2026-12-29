import 'dart:math' as math;

import 'catch_window.dart';
import 'engine.dart' show Data;
import 'trick_total.dart';

/// Only hidden hands in this deal. Seats sitting out, dummy, public defence
/// and a hand which has finished its last trick cannot be selected.
List<int> coveredSeats(Data view) {
  final game = view['game'];
  if (game == null || game['phase'] != 'play') return const [];
  final actor = game['actor'];
  final public = <int>{actor,game['playing'],for(final row in game['open']) row['seat']};
  final tricks = trickTotal((game['tricks'] as List).cast<int>());
  if (tricks >= 9) {
    for (final row in game['table']) {
      public.add(row['seat']);
    }
  }
  return (view['active'] as List).cast<int>().where((s)=>!public.contains(s)).toList();
}

/// Host-only, transient. No hidden hand or rank is kept in the public snapshot.
/// The current actor may have several turns in one trick in open defence.
class TableWatch {
  final _banned=<int>{}, _used=<int>{}, _accused=<int>{};
  int? _deal, _trick;
  int? actor, target;
  int? _release;
  bool revealed=false;
  int _serial=0;
  bool get active=>actor!=null;
  bool get lifting=>active && _release==null;
  bool inTime(int now) {
    if(!active)return false;
    final released=_release;
    // Saturation only merges times strictly past the last accepted microsecond.
    return catchWindow(released==null?0:1,released==null?0:(now-released).clamp(0,500001))==1;
  }
  void clearAttempt() {
    actor=null;
    target=null;
    _release=null;
    revealed=false;
  }
  void sync(Data view) {
    final game=view['game'];
    if(_deal!=view['deal']){
      _deal=view['deal'];
      _banned.clear();
      _trick=null;
    }
    final trick=game==null?null:trickTotal((game['tricks'] as List).cast<int>());
    if(trick!=_trick){
      _trick=trick;
      _used.clear();
      _accused.clear();
    }
    clearAttempt();
  }
  bool begin(Data view,int seat,int other) {
    if(active || _banned.contains(seat) || _used.contains(seat) ||
        view['game']?['actor']!=seat || !coveredSeats(view).contains(other)){return false;}
    _used.add(seat);
    actor=seat;
    target=other;
    _serial++;
    return true;
  }
  bool release(int seat,int now) {
    if(!lifting || actor!=seat)return false;
    _release=now;
    return true;
  }
  /// null = refused, false = unsuccessful, true = caught.
  bool? accuse(Data view,int seat,int now) {
    if(view['game']?['phase']!='play'||view['game']['actor']==seat ||
        seat<0 || seat>=view['humans'] || !_accused.add(seat)){return null;}
    if(!inTime(now))return false;
    _banned.add(actor!);
    clearAttempt();
    return true;
  }
  // No query for an entire hand is accepted from a remote player.
  int? draw(int seat,Data projection) {
    if(!lifting || actor!=seat || revealed || projection['viewer']!=target ||
        projection['deal']!=_deal || projection['game']?['actor']!=actor ||
        !coveredSeats(projection).contains(target)){return null;}
    final cards=projection['game']['hand'] as List;
    if(cards.isEmpty)return null;
    revealed=true;
    return cards[math.Random.secure().nextInt(cards.length)] as int;
  }
  Data forSeat(int seat)=> <String,dynamic>{
    'used':_used.contains(seat),'banned':_banned.contains(seat),
    'reported':_accused.contains(seat),'serial':_serial,'settling':actor==seat&&!lifting,
    if(lifting)'moving':target,
  };
}

bool validWatch(dynamic value,Data view) {
  if(value is! Data || value['serial'] is! int || value['serial']<0 ||
      !['used','banned','reported','settling'].every((k)=>value[k] is bool) ||
      value.keys.any((k)=>!const {'used','banned','reported','serial','moving','settling'}.contains(k))){return false;}
  return !value.containsKey('moving')||
      (value['moving'] is int && coveredSeats(view).contains(value['moving']));
}
