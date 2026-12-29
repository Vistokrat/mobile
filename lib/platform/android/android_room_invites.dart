import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../online_contract.dart';

class RoomInvites extends ValueNotifier<String?> {
  RoomInvites() : super(null);
  static const _channel = MethodChannel('preferans/room-invites');
  bool _closed = false;
  String? _owner;
  Object _generation = Object();

  // A platform callback started under one player cannot authorize the next.
  void bindOwner(String owner) {
    final previous = _owner;
    _owner = owner;
    if (previous != null && previous != owner) {
      _generation = Object();
      value = null;
    }
  }
  void listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await _take();
    });
    _take();
  }

  Future<void> _take() async {
    final generation = _generation;
    try {
      final code = await _channel.invokeMethod<String>('take');
      if (generation != _generation) return;
      if (!_closed && code != null && RegExp(r'^[A-Za-z0-9_-]{20,128}$').hasMatch(code)) {
        value = code;
      }
    } on MissingPluginException {
      // Widget tests and the offline build have no invitation channel.
      return;
    } on PlatformException {
      if (!_closed) onFailure?.call();
    }
  }

  VoidCallback? onFailure;
  Future<void> share(String code) async {
    try {
      await _channel.invokeMethod<void>('share', code);
    } on Exception {
      throw const OnlineError('unavailable');
    }
  }

  @override
  void dispose() {
    _closed = true;
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
