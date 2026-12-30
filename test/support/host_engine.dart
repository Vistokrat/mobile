import 'dart:io';

// Windows developers always run the integration tests. A Linux CI build
// explicitly opts in before the first test loads the shared library.
final bool runHostEngineTests =
    Platform.isWindows || const bool.fromEnvironment('VISTOKRAT_TEST_NATIVE');

String get hostEnginePath {
  final name = switch (Platform.operatingSystem) {
    'windows' => 'preferans_engine.dll',
    'linux' => 'libpreferans_engine.so',
    _ => throw UnsupportedError('Build the host engine on Linux or Windows'),
  };
  return File('../engine/target/debug/$name').absolute.path;
}
