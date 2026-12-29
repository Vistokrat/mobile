part of '../audio_output.dart';

final class AndroidAudioOutput implements AudioOutput {
  const AndroidAudioOutput();

  static const _channel = MethodChannel('preferans/table_audio');

  @override
  bool get supported => true;

  @override
  Future<bool> play(String name, double volume) async {
    try {
      return await _channel.invokeMethod<bool>('play', {
        'name': name,
        'volume': volume,
      }) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('Audio unavailable: ${e.code}');
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException catch (e) {
      debugPrint('Audio stop failed: ${e.code}');
    }
  }
}
