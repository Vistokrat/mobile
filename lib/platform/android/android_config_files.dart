import 'package:flutter/services.dart';

/// No URI, filename or external storage path crosses the platform channel.
class ConfigFiles {
  static const _channel = MethodChannel('preferans/config-files');

  Future<String?> read(String mode) =>
      _channel.invokeMethod<String>('read', {'mode': mode});

  Future<bool> write(String mode, String? previous, String value) async =>
      await _channel.invokeMethod<bool>('write', {
        'mode': mode,
        'previous': previous,
        'value': value,
      }) == true;

  Future<String?> importFile() => _channel.invokeMethod<String>('import');

  Future<bool> exportFile(String value) async =>
      await _channel.invokeMethod<bool>('export', value) == true;
}
