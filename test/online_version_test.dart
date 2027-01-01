import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/online_api.dart';

void main() {
  const local = ClientBuild(app: '0.1.15', engine: '0.1.1', rules: 1);
  const older = ClientBuild(app: '0.1.15', engine: '0.1.0', rules: 1);
  const refreshed = ClientBuild(app: '0.1.15', engine: '0.1.1+2', rules: 1);
  const headers = {
    'X-Vistokrat-Server': ['0.3.0'],
    'X-Vistokrat-Engine-Build': ['0.1.1+2'],
    'X-Vistokrat-Friends': ['1'],
    'X-Vistokrat-Chat': ['1'],
    'X-Vistokrat-Fill': ['1'],
    'X-Vistokrat-Protocol': ['2'],
    'X-Vistokrat-Rules': ['1'],
    'X-Vistokrat-Engine': ['0.1.1'],
    'X-Vistokrat-Update': ['current'],
  };

  Matcher refused(String code) =>
      throwsA(isA<OnlineError>().having((e) => e.code, 'code', code));

  RoomCompatibility check(ClientBuild build, String key, List<String>? value) =>
      RoomCompatibility.check(build, (name) => name == key ? value : headers[name]);

  test('send the running engine version and allow the documented pairs', () {
    expect(older.headers(), {
      'X-Vistokrat-App': '0.1.15',
      'X-Vistokrat-Protocol': '2',
      'X-Vistokrat-Rules': '1',
      'X-Vistokrat-Engine': '0.1.0',
    });
    expect(RoomCompatibility.check(local, (key) => headers[key]).recommended, isFalse);
    final info = check(older, 'X-Vistokrat-Update', ['recommended']);
    expect(info.recommended, isTrue);
    expect(info.serverEngine, '0.1.1');
    expect(info.client, same(older));
  });

  test('only the approved rebuild shares the existing wire version', () {
    expect(refreshed.engine, '0.1.1+2');
    expect(refreshed.headers(), local.headers());
    final info = RoomCompatibility.check(refreshed, (key) => headers[key]);
    expect(info.client, same(refreshed));
    expect(info.serverEngine, '0.1.1');
    expect(info.recommended, isFalse);
    for (final tag in ['0.1.1+3', '0.1.1+02', '0.1.0+2', '0.1.1+2\n']) {
      final build = ClientBuild(app: '0.1.15', engine: tag, rules: 1);
      expect(build.headers, refused('build_unavailable'));
      expect(() => RoomCompatibility.check(build, (key) => headers[key]),
          refused('server_incompatible'));
    }
    expect(() => check(refreshed, 'X-Vistokrat-Engine', ['0.1.1+2']),
        refused('server_incompatible'));
    expect(() => check(refreshed, 'X-Vistokrat-Update', ['recommended']),
        refused('server_incompatible'));
  });

  test('missing, duplicate or unrecognised response headers cannot admit a seat', () {
    for (final entry in headers.entries) {
      for (final invalid in [null, <String>[], [...entry.value, ...entry.value], ['']]) {
        expect(() => check(local, entry.key, invalid), refused('server_incompatible'));
      }
    }
    for (final tag in ['9.9.9', '0.1.0', '0.1.1-local', '00.1.1']) {
      expect(() => check(local, 'X-Vistokrat-Engine', [tag]), refused('server_incompatible'));
    }
    expect(() => check(older, 'X-Vistokrat-Update', ['current']), refused('server_incompatible'));
    expect(() => check(local, 'X-Vistokrat-Update', ['recommended']), refused('server_incompatible'));
    expect(() => check(local, 'X-Vistokrat-Update', ['unknown']), refused('server_incompatible'));
  });

  test('Features negotiate independently before sharing any credentials', () {
    const app = ClientBuild(app:'0.1.16', engine:'0.1.1+2', rules:1);
    final ordinary = app.headers();
    expect(app.headers('status'), ordinary);
    expect(app.headers('friends'), {...ordinary, 'X-Vistokrat-Friends':'1'});
    expect(app.headers('pulse'), app.headers('friends'));
    expect(app.headers('messages'), {...app.headers('friends'), 'X-Vistokrat-Chat':'1'});
    expect(app.headers('fill'), {...ordinary, 'X-Vistokrat-Fill':'1'});
    for (final feature in ['Friends', 'Chat', 'Fill']) {
      final info = check(app, 'X-Vistokrat-$feature', ['2']);
      info.requireRoute('create');
      if (feature != 'Fill') {
        expect(() => info.requireRoute('messages'), refused('feature_mismatch'));
        info.requireRoute('fill');
      } else {
        expect(() => info.requireRoute('fill'), refused('feature_mismatch'));
        info.requireRoute('messages');
      }
      if (feature == 'Friends') {
        expect(() => info.requireRoute('pulse'), refused('feature_mismatch'));
        expect(() => info.requireRoute('friends'), refused('feature_mismatch'));
      }
    }
    expect(() => check(app, 'X-Vistokrat-Server', ['0.2.1']), refused('server_incompatible'));
    expect(() => check(app, 'X-Vistokrat-Engine-Build', ['0.1.1+3']), refused('server_incompatible'));
  });

  test('invalid edition, protocol or build fails with a stable explanation', () {
    expect(() => check(local, 'X-Vistokrat-Protocol', ['1']), refused('protocol_mismatch'));
    expect(() => check(local, 'X-Vistokrat-Rules', ['2']), refused('rules_mismatch'));
    for (final raw in ['0', '01', '-1', '+1', '65536', '1,1']) {
      expect(() => check(local, 'X-Vistokrat-Rules', [raw]), refused('server_incompatible'));
    }
    for (final build in const [
      ClientBuild(app: '0.1.14-local', engine: '0.1.1', rules: 1),
      ClientBuild(app: '0.1.14', engine: '', rules: 1),
      ClientBuild(app: '0.1.14', engine: '0.1.1', rules: 0),
    ]) {
      expect(build.headers, refused('build_unavailable'));
    }
  });
}
