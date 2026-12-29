import 'dart:ui' show AppLifecycleState;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/platform/audio_output.dart';
import 'package:preferans/table_audio.dart';

class _TestAudio implements AudioOutput {
  final samples = <(String, double)>[];
  bool stopped = false;

  @override
  bool get supported => true;

  @override
  Future<bool> play(String name, double volume) async {
    samples.add((name, volume));
    return true;
  }

  @override
  Future<void> stop() async => stopped = true;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('Injected output respects sound options and lifecycle', () async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final output = _TestAudio();
    TableAudio.output = output;
    addTearDown(() {
      TableAudio.output = null;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    expect(TableAudio.supported, isTrue);
    expect(await TableAudio.play(Cue.tap, defaultSound), isTrue);
    expect(await TableAudio.play(Cue.tap, readSound({'ui': false})), isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await TableAudio.play(Cue.tap, defaultSound), isFalse);
    await TableAudio.stop();
    expect(output.samples, [('tap', defaultSound.volume)]);
    expect(output.stopped, isTrue);
  });

  test('Unsupported platforms use silent output', () async {
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() => debugDefaultTargetPlatformOverride = previous);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(TableAudio.supported, isFalse);
    expect(await defaultAudioOutput.play('tap', 1), isFalse);
    await defaultAudioOutput.stop();
  });

  test('A missing or failing mixer cannot interrupt a game', () async {
    const output = AndroidAudioOutput();
    const channel = MethodChannel('preferans/table_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final error in [
      MissingPluginException(),
      PlatformException(code: 'unavailable'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => throw error);
      expect(await output.play('tap', 1), isFalse);
      await output.stop();
    }
  });
}
