part of '../nearby_radio.dart';

final class AndroidNearbyRadio implements NearbyRadio {
  const AndroidNearbyRadio();

  static const _channel = MethodChannel('preferans/nearby');

  @override
  bool get supported => true;

  @override
  void setListener(NearbyListener? listener) {
    if (listener == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      final event = call.arguments;
      if (call.method != 'event' ||
          event is! Map ||
          event.keys.any((key) => key is! String) ||
          event['kind'] is! String ||
          event['peer'] is! String? ||
          event['name'] is! String? ||
          (event['kind'] == 'error' && event['message'] is! String)) {
        return;
      }
      // The table validates the data frame and handles bad payloads by
      // dropping the link or requesting a fresh snapshot.
      await listener(Map<String, dynamic>.from(event));
    });
  }

  @override
  Future<void> command(String name, [Map<String, dynamic>? args]) async {
    try {
      await _channel.invokeMethod<void>(name, args);
    } on PlatformException {
      throw NearbyRadioFailure.failed;
    } on MissingPluginException {
      throw NearbyRadioFailure.unavailable;
    }
  }
}
