import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

part 'android/android_nearby_radio.dart';

typedef NearbyListener = Future<void> Function(Map<String, dynamic> event);

enum NearbyRadioFailure implements Exception { unavailable, failed }

/// One active table owns the listener. Detach it before stopping the radio.
abstract interface class NearbyRadio {
  bool get supported;
  void setListener(NearbyListener? listener);
  Future<void> command(String name, [Map<String, dynamic>? args]);
}

NearbyRadio get defaultNearbyRadio =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? const AndroidNearbyRadio()
    : const UnavailableNearbyRadio();

final class UnavailableNearbyRadio implements NearbyRadio {
  const UnavailableNearbyRadio();

  @override
  bool get supported => false;

  @override
  void setListener(NearbyListener? listener) {}

  @override
  Future<void> command(String name, [Map<String, dynamic>? args]) async {
    if (name != 'stop') throw NearbyRadioFailure.unavailable;
  }
}
