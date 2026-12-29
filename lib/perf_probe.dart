import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, PlatformDispatcher;
import 'package:flutter/widgets.dart';

// Opt-in release measurements. No coordinates, card IDs or user data.
const measurePerformance = bool.fromEnvironment('PREF_PERF');

void _emit(String event) {
  // ignore: avoid_print
  print('PREFPERF $event');
}

void perfMark(String name) {
  if (!measurePerformance) return;
  _emit('mark $name ${Timeline.now} ${DateTime.now().microsecondsSinceEpoch}');
}

void installProbe() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final display = PlatformDispatcher.instance.views.first.display;
  _emit('hz ${display.refreshRate}');
  perfMark('main');
  binding.pointerRouter.addGlobalRoute((event) {
    if (event is PointerUpEvent) {
      _emit('up ${event.timeStamp.inMicroseconds} ${Timeline.now}');
    }
  });
  binding.addTimingsCallback((batch) {
    final lines = <String>[];
    for (final f in batch) {
      lines.add([
        f.timestampInMicroseconds(FramePhase.vsyncStart),
        f.timestampInMicroseconds(FramePhase.buildStart),
        f.timestampInMicroseconds(FramePhase.buildFinish),
        f.timestampInMicroseconds(FramePhase.rasterFinish),
        f.timestampInMicroseconds(FramePhase.rasterFinishWallTime),
        f.rasterDuration.inMicroseconds,
      ].join(','));
      if (lines.length == 9) {
        _emit('frames ${lines.join(';')}');
        lines.clear();
      }
    }
    if (lines.isNotEmpty) _emit('frames ${lines.join(';')}');
  });
}
