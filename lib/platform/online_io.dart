import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../online_contract.dart';
import '../online_version.dart';

typedef _Json = Map<String, dynamic>;

final class LocalTlsTransport implements OnlineTransport {
  LocalTlsTransport({required this.readBuild});
  final Future<ClientBuild> Function()? readBuild;
  ClientBuild? _build;
  RoomCompatibility? compatibility;
  HttpClient? _http;
  static const _timeout = Duration(seconds: 9);

  // Resolve the local build before persisting a request that could be sent.
  Future<ClientBuild> prepare() async {
    final read = readBuild;
    if (read == null) throw const OnlineError('build_unavailable');
    final cached = _build;
    if (cached != null) return cached;
    try {
      final build = await read().timeout(_timeout);
      build.headers(); // Reject invalid metadata before reserving a request.
      return _build = build;
    } on OnlineError {
      rethrow;
    } on TimeoutException {
      throw const OnlineError('connection');
    } catch (_) {
      throw const OnlineError('build_unavailable');
    }
  }

  static HttpClient _client() {
    if (!onlineEnabled) throw const OnlineError('connection');
    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(base64Decode(onlineRoot));
    return HttpClient(context: context)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 12);
  }

  @override
  Future<Map<String, dynamic>> post(String route, Map<String, dynamic> body, {
    required String? session,
    required bool Function() current,
  }) async {
    // HttpClient can open a fresh socket after an idle period, even if a
    // previous response is still available for the room's diagnostics.
    if (route == 'status') {
      if (session != null || body.isNotEmpty) throw const OnlineError('invalid_session');
    } else {
      await _exchange('status', const {}, session: null, current: current);
      if (!current()) throw const OnlineError('invalid_session');
      final verified = compatibility;
      if (verified == null) throw const OnlineError('connection');
      verified.requireRoute(route);
    }
    return _exchange(route, body, session: session, current: current);
  }

  Future<_Json> _exchange(String route, _Json body, {
    required String? session,
    required bool Function() current,
  }) async {
    Future<_Json> exchange() async {
      final build = await prepare();
      final versions = build.headers(route);
      if (!current()) throw const OnlineError('invalid_session');
      final client = _http ??= _client();
      final request = await client.postUrl(Uri.https('127.0.0.1:18655', '/v$onlineProtocol/$route'));
      if (!current()) {
        request.abort();
        throw const OnlineError('invalid_session');
      }
      request.followRedirects = false;
      versions.forEach((name, value) => request.headers.set(name, value));
      request.headers.contentType = ContentType.json;
      if (session != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $session');
      }
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 65536) throw const OnlineError('invalid_response');
        bytes.add(chunk);
      }
      if (!current()) throw const OnlineError('invalid_session');
      if (response.headers.contentType?.mimeType != 'application/json') {
        throw const OnlineError('invalid_response');
      }
      final data = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (data is! _Json) throw const OnlineError('invalid_response');
      if (response.statusCode != 200) {
        final reason = data['error'];
        if (response.statusCode == 426 || reason == 'unknown_operation') {
          compatibility = null;
          if (reason == 'unknown_operation' || reason == 'update_required') {
            throw const OnlineError('server_incompatible');
          }
        }
        throw OnlineError(reason is String ? reason : 'invalid_response');
      }
      // Check every response, including the first lobby read after restoring a seat.
      if (route == 'status' && (data.length != 1 || data['ok'] != true)) {
        throw const OnlineError('invalid_response');
      }
      final verified = RoomCompatibility.check(build, (name) => response.headers[name]);
      verified.requireRoute(route);
      compatibility = verified;
      return data;
    }
    try {
      return await exchange().timeout(_timeout);
    } on TimeoutException {
      disconnect();
      throw const OnlineError('connection');
    } on TlsException {
      compatibility = null;
      throw const OnlineError('certificate');
    } on IOException {
      compatibility = null;
      throw const OnlineError('connection');
    } on FormatException {
      compatibility = null;
      throw const OnlineError('invalid_response');
    } on OnlineError catch (error) {
      if (const {'server_incompatible', 'feature_mismatch', 'protocol_mismatch',
          'rules_mismatch', 'invalid_response'}.contains(error.code)) {
        compatibility = null;
      }
      rethrow;
    }
  }

  @override
  void disconnect() {
    compatibility = null;
    _http?.close(force: true);
    _http = null;
  }
}
