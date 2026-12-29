import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/nearby.dart';
import 'package:preferans/platform/nearby_radio.dart';
import 'nearby_fixture.dart';

class _NoGame implements Engine {
  @override
  ClientLog get log => throw StateError('No game should be started');

  @override
  Future<Data> call(Data command) => throw StateError('Unexpected engine call');
}

class _TestRadio implements NearbyRadio {
  NearbyListener? listener;
  final calls = <String>[];

  @override
  bool get supported => true;

  @override
  void setListener(NearbyListener? listener) {
    this.listener = listener;
    calls.add(listener == null ? 'detach' : 'attach');
  }

  @override
  Future<void> command(String name, [Data? args]) async {
    calls.add(name);
    if (name == 'scan') throw NearbyRadioFailure.failed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('preferans/nearby');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('Retry after refusal and detach before stop', (tester) async {
    final radio = _TestRadio();
    await tester.pumpWidget(
      MaterialApp(
        home: Nearby(
          engine: _NoGame(),
          presets: const [nearbySochi],
          variants: const {},
          radio: radio,
        ),
      ),
    );
    await tester.tap(find.text('Присоединиться'));
    await tester.pumpAndSettle();
    expect(
      find.text('Не удалось включить связь. Проверьте Bluetooth.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Искать снова'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(radio.calls, ['attach', 'scan', 'scan', 'detach', 'stop']);
    expect(radio.listener, isNull);
  });

  test('Unsupported platforms refuse discovery', () async {
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() => debugDefaultTargetPlatformOverride = previous);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final radio = defaultNearbyRadio;
    expect(radio.supported, isFalse);
    await expectLater(
      radio.command('scan'),
      throwsA(NearbyRadioFailure.unavailable),
    );
    await radio.command('stop');
  });

  test('Android forwards bad JSON to table validation', () async {
    const radio = AndroidNearbyRadio();
    final events = <Data>[];
    radio.setListener((event) async => events.add(event));
    addTearDown(() => radio.setListener(null));
    Future<void> send(String method, Object? args) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, args)),
        (reply) => channel.codec.decodeEnvelope(reply!),
      );
    }
    await send('wrong', {'kind': 'hosting'});
    await send('event', 'bad envelope');
    await send('event', {'kind': 'device', 'peer': 42});
    await send('event', {'kind': 'error'});
    const event = {'kind': 'data', 'peer': 'guest', 'data': 'bad json'};
    await send('event', event);
    expect(events, [event]);
  });

  test('Android distinguishes missing plugin from platform errors', () async {
    const radio = AndroidNearbyRadio();
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw MissingPluginException(),
    );
    await expectLater(
      radio.command('scan'),
      throwsA(NearbyRadioFailure.unavailable),
    );
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'denied'),
    );
    await expectLater(radio.command('scan'), throwsA(NearbyRadioFailure.failed));
  });
}
