import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/engine.dart';

/// Only report operation names and completion times. The gate consumes stdout
/// as JSON and must never receive profile names, request IDs or table contents.
class JourneyProbe {
  JourneyProbe(this.engine, this.group);
  final Engine engine;
  final String group;

  Data? get mark => engine.log.events.lastOrNull;

  String _recent() => engine.log.events.reversed
      .where((event) => event['kind'] == 'bridge.end')
      .take(4)
      .map((event) => "${event['op']} ok=${event['ok']} at ${event['time']}")
      .join(', ');

  Future<void> wait(WidgetTester tester, Finder target,
      {String? operation, Data? after}) async {
    final watch = Stopwatch()..start();
    bool ready() {
      if (engine.log.active != null || target.evaluate().isEmpty) return false;
      if (operation == null) return true;
      final events = engine.log.events;
      final start = after == null ? 0 : events.indexOf(after) + 1;
      if (after != null && start == 0) return false;
      return events.skip(start).any((event) =>
          event['kind'] == 'bridge.end' && event['ok'] == true &&
          event['op'] == operation);
    }

    while (watch.elapsed < const Duration(seconds: 15)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) {
        await tester.pump(const Duration(milliseconds: 500));
        if (ready()) return;
      }
    }
    fail('Flutter group $group, stage ${operation ?? "UI"}, '
        'active=${engine.log.active != null}, matches=${target.evaluate().length}. '
        'Native completions: ${_recent()}');
  }
}
