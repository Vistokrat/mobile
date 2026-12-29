import 'dart:convert';
import '../platform/android/android_config_files.dart';
import 'game_config.dart';

/// Keep the opened snapshot intact until Android confirms an atomic write.
/// Imported documents never contain the private names used in this library.
class ConfigStore {
  ConfigStore(this.mode, this.presets, {ConfigFiles? files})
      : files = files ?? ConfigFiles();

  final ConfigMode mode;
  final List presets;
  final ConfigFiles files;
  String? _source;
  Map<String, GameConfig>? _items;

  Map<String, GameConfig> get items => _items!;

  Future<void> read() async {
    final text = await files.read(mode.name);
    final items = <String, GameConfig>{};
    if (text != null) {
      if (text.length > maxLibraryBytes || utf8.encode(text).length > maxLibraryBytes) {
        throw const FormatException();
      }
      final data = jsonDecode(text);
      if (data is! List || data.length > maxConfigs) throw const FormatException();
      for (final row in data) {
        if (row is! List || row.length != 2 || row[0] is! String || row[1] is! String ||
            !validConfigName(row[0]) || items.containsKey(row[0])) {
          throw const FormatException();
        }
        items[row[0]] = GameConfig.parse(row[1], mode, presets);
      }
    }
    _source = text;
    _items = Map.unmodifiable(items);
  }

  Future<bool> _write(Map<String,GameConfig> next) async {
    if (_items == null || next.length > maxConfigs ||
        !next.keys.every(validConfigName) || next.values.any((c) => c.mode != mode)) {
      throw const FormatException();
    }
    final text = jsonEncode([for(final e in next.entries) [e.key,e.value.encode()]]);
    if (utf8.encode(text).length > maxLibraryBytes) throw const FormatException();
    if (!await files.write(mode.name, _source, text)) return false;
    _items = Map.unmodifiable(next);
    _source = text;
    return true;
  }

  Future<bool> save(String name, GameConfig config, {bool replace = false}) {
    if (items.containsKey(name) != replace) throw const FormatException();
    return _write({...items, name: config});
  }

  Future<bool> remove(String name) {
    if (!items.containsKey(name)) throw const FormatException();
    return _write({...items}..remove(name));
  }

  Future<GameConfig?> importFile() async {
    final source = await files.importFile();
    if (source == null) return null;
    return GameConfig.parse(source, mode, presets);
  }

  Future<bool> exportFile(String name) => files.exportFile(items[name]!.encode());
}
