import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

part 'android/android_audio_output.dart';

abstract interface class AudioOutput {
  bool get supported;
  Future<bool> play(String name, double volume);
  Future<void> stop();
}

AudioOutput get defaultAudioOutput =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? const AndroidAudioOutput()
    : const SilentAudioOutput();

final class SilentAudioOutput implements AudioOutput {
  const SilentAudioOutput();

  @override
  bool get supported => false;

  @override
  Future<bool> play(String name, double volume) async => false;

  @override
  Future<void> stop() async {}
}
