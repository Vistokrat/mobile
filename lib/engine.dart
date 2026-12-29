import 'engine_types.dart';
import 'platform/native_engine.dart';

export 'engine_types.dart';
export 'platform/native_engine.dart' show ClientLog;

/// Screen-facing contract. Widget tests can supply an Engine without loading FFI.
class Engine {
  Engine._(this._runtime);
  final NativeEngine _runtime;

  ClientLog get log => _runtime.log;
  Future<Data> call(Data command) => _runtime.call(command);

  static Future<Engine> start({NativeDirectory? testFolder, String? library}) async =>
      Engine._(await NativeEngine.start(testFolder: testFolder, library: library));
}
