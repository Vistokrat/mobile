import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/live_table.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/platform/nearby_radio.dart';
import 'live_table_test.dart' show state;
import 'nearby_fixture.dart';

class _TableEngine implements Engine {
  @override
  final log = _Log();
  int creates = 0;
  int audits = 0;

  @override
  Future<Data> call(Data command) async {
    if (command['op'] == 'audit_table') {
      audits++;
      return {'audited': true};
    }
    expect(command['op'],anyOf('new','table'));
    if (command['op']=='new') creates++;
    final viewer = command['seat'] ?? 1;
    const zeros = [0,0,0];
    final view = state(actor:1,humans:3)
      ..addAll({
        'mode':'digital', 'viewer':viewer, 'closed':false, 'audited':true,
        'history':[], 'segments':[], 'balances':zeros, 'rules':nearbySochi,
        'ledger':{'stage':0,'pool':zeros,'mountain':zeros,'whists':[zeros,zeros,zeros]},
        'dealer':0,'active':[1,2,0],
      });
    view['game']['hand'] = [15+viewer];
    if (viewer!=1) view['game']['actions'] = <Data>[];
    return {'rev':1, 'state':view};
  }
}

class _Log extends ClientLog {
  _Log():super(Directory.current);
  @override
  void write(String kind,{String? token,Object? error,StackTrace? stack,Data? meta}){
    events.add({'kind':kind});
  }
}

// The link only records packets. Both endpoints run the actual Nearby widget,
// including the rules UI, wire parsing, seat checks and snapshot audit.
class _Radio implements NearbyRadio {
  _Radio(this.peer);
  final String peer;
  NearbyListener? _listener;
  final sent = <Data>[];
  final dropped = <String>[];

  @override
  bool get supported => true;

  @override
  void setListener(NearbyListener? listener) => _listener = listener;

  @override
  Future<void> command(String name, [Data? args]) async {
    if (name == 'send' && args!['peer'] == peer) {
      sent.add(jsonDecode(args['data']) as Data);
    }
    if (name == 'drop') dropped.add(args!['peer'] as String);
  }

  Future<void> event(String kind, [Data? frame, String? sender]) =>
      _listener!({
        'kind': kind, 'peer': sender ?? peer, 'name': sender ?? peer,
        if (frame != null) 'data': jsonEncode(frame),
      });

  Future<void> deliverTo(_Radio other) async {
    while (sent.isNotEmpty) {
      await other.event('data', sent.removeAt(0));
    }
  }
}

void main() {
  for (final recreated in [false, true]) {
    testWidgets(recreated
        ? 'Fresh guest widget must confirm before receiving the same private hand'
        : 'Intact guest widget resumes the same deal without another tap', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(900, 1600);
      addTearDown(t.view.reset);
      final host = _Radio('guest');
      final guest = _Radio('host');
      final hostEngine = _TableEngine();
      final guestEngine = _TableEngine();
      Widget table(_Radio radio, Engine engine, Key key) => Expanded(
        child: MaterialApp(home: Nearby(key: key, radio: radio,
          engine: engine, presets: const [nearbySochi], variants: const {})),
      );
      const hostKey = Key('host-table');
      var guestKey = UniqueKey();
      Future<void> showPhones({bool hideGuest=false}) => t.pumpWidget(Row(
        textDirection: TextDirection.ltr,
        children: [table(host, hostEngine, hostKey), if(hideGuest) const Expanded(child:SizedBox()) else table(guest, guestEngine, guestKey)],
      ));
      Finder onGuest(Finder child) => find.descendant(of:find.byKey(guestKey), matching:child);
      Future<void> connect() async {
        await t.tap(find.text('Присоединиться'));
        await t.pump(const Duration(milliseconds: 350));
        await guest.event('device');
        await guest.event('service');
        await guest.event('scanDone');
        await t.pump();
        await t.tap(find.text('host'));
        await t.pump();
      }
      Future<void> handshake() async {
        await host.event('connected');
        await guest.event('connected');
        await guest.deliverTo(host);
        await host.deliverTo(guest);
        await t.pump();
      }
      await showPhones();
      await t.tap(find.descendant(of:find.byKey(hostKey),matching:find.text('Создать стол')));
      await t.pumpAndSettle();
      await t.tap(find.text('Открыть стол'));
      await t.pumpAndSettle();
      await connect();
      await handshake();
      await host.event('connected', null, 'other');
      await host.event('data', {'type':'hello','version':1,'club':3}, 'other');
      final offer = host.sent.last;
      await host.event('data', {
        'type':'consent', 'room':offer['room'], 'key':offer['key'],
      }, 'other');
      await host.deliverTo(guest);
      await t.pump();
      await t.tap(find.text('Готов к игре'));
      await t.pump();
      await guest.deliverTo(host);
      await host.deliverTo(guest);
      await t.pump();
      await t.tap(find.text('Раздать карты'));
      await t.pumpAndSettle();
      final original = host.sent.singleWhere((f) => f['type']=='state');
      expect(original['state']['viewer'],1);
      expect(original['state']['game']['hand'],[16]);
      await host.deliverTo(guest);
      await t.pumpAndSettle();
      expect(onGuest(find.text('Сдача 1')), findsOneWidget);
      expect(guestEngine.audits,1);

      final previous = t.state(find.byKey(guestKey));
      await host.event('lost');
      await guest.event('lost');
      await t.pump();
      expect(find.text('Ждём возвращения игрока'), findsOneWidget);
      if (recreated) {
        await showPhones(hideGuest:true);
        guestKey = UniqueKey();
        await showPhones();
        expect(previous.mounted,isFalse);
        await connect();
      } else {
        await t.tap(find.text('Подключиться снова'));
        await t.pump();
      }
      await handshake();
      expect(guest.dropped, isEmpty);
      if (recreated) {
        expect(guest.sent, isEmpty);
        expect(onGuest(find.byType(LiveTable)), findsNothing);
        expect(onGuest(find.text('Готов к игре')), findsOneWidget);
        expect(find.text('Ждём возвращения игрока'), findsOneWidget);
        expect(guestEngine.audits,1);
        await t.tap(find.text('Готов к игре'));
        await t.pump();
        expect(onGuest(find.byType(LiveTable)), findsNothing);
      }
      expect(guest.sent.single['type'],'resume');
      expect(guest.sent.single['seat'],1);
      expect(guest.sent.single['room'],offer['room']);
      expect(guest.sent.single['key'],offer['key']);
      await guest.deliverTo(host);
      expect(host.sent.first['type'],'rules');
      expect(host.sent.first['accepted'],isTrue);
      expect(host.sent.singleWhere((f) => f['type']=='state'),original);
      await host.deliverTo(guest);
      await t.pumpAndSettle();
      expect(guest.dropped, isEmpty);
      expect(host.dropped, isEmpty);
      expect(find.text('Ждём возвращения игрока'), findsNothing);
      expect(onGuest(find.text('Сдача 1')), findsOneWidget);
      expect(onGuest(find.byType(LiveTable)), findsOneWidget);
      expect(hostEngine.creates,1);
      expect(guestEngine.audits,2);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('A pending seat rejects stale, changed and downgraded confirmations', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(450, 1600);
    addTearDown(t.view.reset);
    final host = _Radio('guest');
    await t.pumpWidget(MaterialApp(home: Nearby(radio:host,engine:_TableEngine(),
      presets:const [nearbySochi],variants:const {})));
    await t.tap(find.text('Создать стол'));
    await t.pumpAndSettle();
    await t.tap(find.text('Открыть стол'));
    await t.pumpAndSettle();
    const hello = {'type':'hello','version':1,'club':3,'rejoin':true,'clock':true};
    for(final peer in ['guest','other']){
      await host.event('connected',null,peer);
      await host.event('data',hello,peer);
    }
    final rules=host.sent.last;
    final consent={'type':'consent','key':rules['key'],'room':rules['room']};
    for(final peer in ['guest','other']){
      await host.event('data',consent,peer);
    }
    await t.pump();
    await t.tap(find.text('Раздать карты'));
    await t.pumpAndSettle();
    expect(host.sent.last['type'],'state');
    String? stale;
    for (final change in ['seat','key','room','stale','consent','downgrade']) {
      await host.event('lost');
      host.sent.clear();
      host.dropped.clear();
      await host.event('connected');
      if(change=='downgrade') {
        await host.event('data',{...hello}..remove('rejoin'));
      } else {
        await host.event('data',hello);
        expect(host.sent.map((f)=>f['type']),['welcome','rules']);
        final challenge=host.sent.last['challenge'];
        expect(challenge,isNotNull);
        expect(challenge,isNot(stale));
        await host.event('data',change=='consent'?consent:{
          'type':'resume',
          'room':change=='room'?'1'*32:rules['room'],
          'key':change=='key'?'other':rules['key'],
          'seat':change=='seat'?2:1,
          'challenge':change=='stale'?stale:challenge,
        });
        stale=challenge;
      }
      await t.pump();
      expect(host.dropped,['guest'],reason:change);
      expect(host.sent.where((f)=>f['type']=='state'),isEmpty,reason:change);
      expect(find.text('Ждём возвращения игрока'),findsOneWidget,reason:change);
    }
    await host.event('connected',null,'stranger');
    expect(host.dropped,contains('stranger'));
    await t.pumpWidget(const SizedBox());
  });
}
