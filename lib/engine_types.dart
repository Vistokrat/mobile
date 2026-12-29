import 'l10n/catalog.dart';
import 'dart:math';

typedef Data = Map<String, dynamic>;
Map<String,String> get profiles => {
  'sochi':msgText('engine_types_001'), 'peter':msgText('engine_types_002'), 'rostov':msgText('engine_types_003'),
  'nk':msgText('engine_types_004'), 'gdansk':msgText('engine_types_005'),
};
final _random = Random.secure();
String uniqueId() => List.generate(4, (_) =>
    _random.nextInt(1<<32).toRadixString(16).padLeft(8,'0')).join();

class EngineFailure implements Exception {
  const EngineFailure(this.message);
  final String message;
  @override
  String toString() => message;
}
