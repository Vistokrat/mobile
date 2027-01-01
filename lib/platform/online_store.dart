import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../online_contract.dart';
import '../online_version.dart';
import 'android/android_online_store.dart';

const ownerStoreVersion = 1;
bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<String?> installedRelease() async =>
    _isAndroid ? await readAndroidRelease() : null;

OnlineStore? get defaultOnlineStore =>
    _isAndroid ? const AndroidOnlineStore() : null;

OnlineStore? get defaultProfileStore =>
    _isAndroid ? const AndroidOnlineStore.profile() : null;

Future<ClientBuild> Function()? get defaultBuildReader =>
    _isAndroid ? readAndroidBuild : null;

/// One encrypted Android file per purpose, with independent local owners.
/// Serialize read-modify-write even when a previous route is still closing.
final class ScopedOnlineStore implements OnlineStore {
  ScopedOnlineStore(this._store, this._owner, {this.singleOwner = false});

  final OnlineStore _store;
  final String _owner;
  final bool singleOwner;
  static Future<void>? _tail;

  Future<T> _access<T>(Future<T> Function(Map<String, dynamic>) action) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      if (previous != null) await previous;
      if (_owner.isEmpty) throw const OnlineError('storage');
      final text = await _store.read();
      if (text == null) return await action({});
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) throw const OnlineError('storage');
      // Older records were unversioned. Refuse unknown envelopes even on
      // logout, so an older installation cannot overwrite another owner.
      if (decoded.containsKey('version') &&
          (decoded['version'] is! int || decoded['version'] != ownerStoreVersion ||
              !decoded.containsKey('owners'))) {
        throw const OnlineError('storage');
      }
      if (!decoded.containsKey('owners')) {
        if (!decoded.containsKey('root') && !decoded.containsKey('key')) {
          throw const OnlineError('storage');
        }
        return await action({'': decoded});
      }
      final owners = decoded['owners'];
      if (owners is! Map<String, dynamic> ||
          owners.values.any((item) => item is! Map<String, dynamic>)) {
        throw const OnlineError('storage');
      }
      return await action(owners);
    } on FormatException {
      throw const OnlineError('storage');
    } finally {
      if (identical(_tail, done.future)) _tail = null;
      done.complete();
    }
  }

  Future<void> _save(Map<String, dynamic> owners) async {
    final text = owners.isEmpty ? null :
        jsonEncode({'version': ownerStoreVersion, 'owners': owners});
    // Keep every other owner intact if the Android OnlineSeat limit is reached.
    if (text != null && utf8.encode(text).length > 4096) {
      throw const OnlineError('storage');
    }
    await _store.save(text);
  }

  bool _legacy(Map<String, dynamic> owners) =>
      _owner == 'main' && owners.containsKey('');

  Future<void> claimLegacy() => _access((owners) async {
    if (!_legacy(owners)) return;
    if (owners.containsKey(_owner)) throw const OnlineError('storage');
    owners[_owner] = owners.remove('');
    await _save(owners);
  });

  @override
  Future<String?> read() => _access((owners) async {
    if (_legacy(owners)) {
      if (!singleOwner) throw const OnlineError('legacy_profile');
      if (owners.containsKey(_owner)) throw const OnlineError('storage');
      owners[_owner] = owners.remove('');
      await _save(owners);
    }
    return owners.containsKey(_owner) ? jsonEncode(owners[_owner]) : null;
  });

  @override
  Future<void> save(String? value) => _access((owners) async {
    if (_legacy(owners)) throw const OnlineError('legacy_profile');
    if (value == null) {
      owners.remove(_owner);
    } else {
      final record = jsonDecode(value);
      if (record is! Map<String, dynamic>) throw const OnlineError('storage');
      owners[_owner] = record;
    }
    await _save(owners);
  });
}
