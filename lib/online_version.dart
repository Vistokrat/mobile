import 'online_contract.dart';
import 'version_mismatch.dart';

const onlineProtocol = 2;
const supportedServer = '0.3.0';
const friendsVersion = 1;
const chatVersion = 1;
const fillVersion = 1;
const _prefix = 'X-Vistokrat-';
final _version = RegExp(r'^(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$');

/// Metadata describes interoperability, not device identity or attestation.
final class ClientBuild {
  const ClientBuild({required this.app, required this.engine, required this.rules});
  final String app;
  final String engine;
  final int rules;

  // Only this dependency rebuild was checked against the previous protocol.
  // Keep the native build intact for diagnostics and reject unknown suffixes.
  String get _wireEngine => engine == '0.1.1+2' ? '0.1.1' : engine;

  Map<String, String> headers([String route = '']) {
    if (!_version.hasMatch(app) || !_version.hasMatch(_wireEngine) ||
        rules < 1 || rules > 65535) {
      throw const OnlineError('build_unavailable');
    }
    return {
      '${_prefix}App': app,
      '${_prefix}Engine': _wireEngine,
      '${_prefix}Protocol': '$onlineProtocol',
      '${_prefix}Rules': '$rules',
      if (route == 'friends' || route == 'pulse' || route == 'messages')
        '${_prefix}Friends': '$friendsVersion',
      if (route == 'messages') '${_prefix}Chat': '$chatVersion',
      if (route == 'fill') '${_prefix}Fill': '$fillVersion',
    };
  }
}

final class RoomCompatibility {
  const RoomCompatibility._(this.client, this.serverEngine, this.recommended,
      this.server, this.engineBuild, this.friends, this.chat, this.fill);
  final ClientBuild client;
  final String serverEngine;
  final bool recommended;
  final String server;
  final String engineBuild;
  final int friends;
  final int chat;
  final int fill;

  void requireRoute(String route) {
    if ((route == 'fill' && fill != fillVersion) ||
        (route == 'messages' && chat != chatVersion) ||
        ((route == 'friends' || route == 'pulse' || route == 'messages') &&
            friends != friendsVersion)) {
      throw const OnlineError('feature_mismatch');
    }
  }

  static RoomCompatibility check(ClientBuild local, List<String>? Function(String) values) {
    String read(String key) {
      final items = values('$_prefix$key');
      if (items == null || items.length != 1) {
        throw const OnlineError('server_incompatible');
      }
      return items.single;
    }

    int number(String key) {
      final raw = read(key);
      final n = int.tryParse(raw);
      if (n == null || n < 1 || n > 65535 || raw != n.toString()) {
        throw const OnlineError('server_incompatible');
      }
      return n;
    }

    final protocol = number('Protocol');
    final rules = number('Rules');
    if (versionMismatches(onlineProtocol, protocol, local.rules, rules) != 0) {
      throw OnlineError(protocol != onlineProtocol ? 'protocol_mismatch' : 'rules_mismatch');
    }
    final engine = read('Engine');
    final update = read('Update');
    // The local server release has been tested with these two wire versions.
    // A newer server must explicitly join the compatibility matrix.
    if (engine != '0.1.1' ||
        !((local._wireEngine == engine && update == 'current') ||
            (local._wireEngine == '0.1.0' && update == 'recommended'))) {
      throw const OnlineError('server_incompatible');
    }
    final server = read('Server');
    final build = read('Engine-Build');
    if (server != supportedServer || build != '0.1.1+2') {
      throw const OnlineError('server_incompatible');
    }
    return RoomCompatibility._(local, engine, update == 'recommended', server,
        build, number('Friends'), number('Chat'), number('Fill'));
  }
}
