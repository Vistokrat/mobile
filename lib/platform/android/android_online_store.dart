import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../bridge/api.dart' as native;
import '../../online_contract.dart';
import '../../online_version.dart';

/// Read the installed flavor and the common build number, before ABI offsets.
Future<String?> readAndroidRelease() async {
  try {
    return await const AndroidOnlineStore()._invoke<String>('release');
  } on OnlineError {
    return null;
  }
}

/// 0.1.0 can report its own version only through diagnostics. Probe an empty
/// private temporary directory, never the player's database or its traces.
Future<ClientBuild> readAndroidBuild() async {
  try {
    final name = await const AndroidOnlineStore()._invoke<String>('version');
    final version = name?.replaceFirst(RegExp(r'-local$'), '');
    if (version == null) throw const OnlineError('build_unavailable');
    final folder = await Directory.systemTemp.createTemp('vistokrat-build-');
    try {
      Future<dynamic> ask(String op) async => jsonDecode(await native.dispatch(
          directory: folder.path, request: jsonEncode({'op': op})));
      final result = await ask('compatibility');
      if (result is Map && result['ok'] == true &&
          result['engine'] is String && result['rules_version'] is int) {
        return ClientBuild(app: version, engine: result['engine'], rules: result['rules_version']);
      }
      if (result is Map && result['ok'] == false) {
        final legacy = await ask('logs');
        if (legacy is Map && legacy['ok'] == true && legacy['engine'] == '0.1.0') {
          return ClientBuild(app: version, engine: legacy['engine'], rules: 1);
        }
      }
      throw const OnlineError('build_unavailable');
    } finally {
      await folder.delete(recursive: true);
    }
  } on Exception {
    throw const OnlineError('build_unavailable');
  }
}

class AndroidOnlineStore implements OnlineStore {
  const AndroidOnlineStore() : _channel = const MethodChannel('preferans/online-seat');
  const AndroidOnlineStore.profile() : _channel = const MethodChannel('preferans/online-profile');
  final MethodChannel _channel;

  Future<T?> _invoke<T>(String method, [String? value]) async {
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on PlatformException {
      throw const OnlineError('storage');
    } on MissingPluginException {
      throw const OnlineError('storage');
    }
  }

  @override
  Future<String?> read() => _invoke<String>('restore');

  @override
  Future<void> save(String? value) => _invoke<void>(
      value == null ? 'forget' : 'remember', value);
}
