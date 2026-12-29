import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online_api.dart';
import 'package:preferans/platform/online_store.dart';

class _Network implements OnlineTransport {
  final reply = Completer<Map<String, dynamic>>();
  bool stopped = false;
  @override
  void disconnect() => stopped = true;

  @override
  Future<Map<String, dynamic>> post(String route, Map<String, dynamic> body, {
    required String? session,
    required bool Function() current,
  }) {
    expect(current(), isTrue);
    expect(route, 'create');
    expect(session, isNull);
    expect(body['seats'], 3);
    return reply.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('preferans/online-seat');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() => debugDefaultTargetPlatformOverride = previous);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.windows]) {
    test('Only Android uses the seat and version channel on $platform', () async {
      debugDefaultTargetPlatformOverride = platform;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final api = OnlineApi(store: defaultOnlineStore, readBuild: defaultBuildReader);
      addTearDown(api.close);
      await api.restore();
      await expectLater(api.create(3, 10), throwsA(
          isA<OnlineError>().having((e) => e.code, 'code', 'build_unavailable')));
      expect(api.connected, isFalse);
      expect(calls, platform == TargetPlatform.android ? ['restore', 'version'] : isEmpty);
    });
  }

  test('Android restores and removes a seat through the existing channel', () async {
    final store = defaultOnlineStore!;
    String? saved;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'restore': return saved;
        case 'remember': saved = call.arguments as String; return null;
        case 'forget': saved = null; return null;
        default: fail('Unexpected method');
      }
    });
    await store.save('test-seat');
    expect(await store.read(), 'test-seat');
    await store.save(null);
    expect(await store.read(), isNull);
  });

  test('Storage failure is explicit', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    await expectLater(defaultOnlineStore!.read(), throwsA(
        isA<OnlineError>().having((e) => e.code, 'code', 'storage')));
  });

  test('A delayed reply cannot restore a closed session', () async {
    final network = _Network();
    final api = OnlineApi(transport: network);
    final pending = api.create(3, 10);
    api.close();
    expect(network.stopped, isTrue);
    network.reply.complete({'room': '123456', 'seat': 0, 'token': 'x' * 24});
    await expectLater(pending, throwsA(
        isA<OnlineError>().having((e) => e.code, 'code', 'invalid_session')));
    expect(api.connected, isFalse);
  });
}
