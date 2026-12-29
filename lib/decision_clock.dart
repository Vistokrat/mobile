import 'l10n/catalog.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'clay_switch.dart';
import 'deck.dart';
import 'engine.dart' show Data;
import 'time_reserve.dart';

const graceMs = 20000;
const initialReserveMs = 300000;

String minuteClock(int ms) {
  final seconds = (ms + 999) ~/ 1000;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// One stopwatch per table. Rendering and Bluetooth use samples, never a tick count.
/// The host alone resolves expiry against the same revision as a manual tap.
class DecisionClock {
  DecisionClock({required this.onExpire, this.onSample, int Function()? now}) {
    final watch = Stopwatch()..start();
    _now = now ?? () => watch.elapsedMilliseconds;
  }

  final void Function(int revision) onExpire;
  final void Function(int revision, int elapsed, bool running)? onSample;
  late final int Function() _now;
  final tick = ValueNotifier<int>(0);
  Timer? _timer;
  int? _started;
  int _offset = 0;
  int _revision = -1;
  int _budget = 0;
  bool _fired = false;
  bool _mirror = false;
  bool _remoteRunning = false;
  bool _allowed = false;
  int _published = -1;

  int get elapsed => (_offset + (_started == null ? 0 : _now() - _started!))
      .clamp(0, graceMs + _budget);
  int get reserve => remainingReserve(_budget, elapsed);
  int get free => (graceMs - elapsed).clamp(0, graceMs);
  bool get expired => elapsed >= graceMs + _budget;
  bool get running => _started != null;
  bool get enabled => _revision >= 0;
  bool boundTo(int revision) => enabled && revision == _revision;

  void bind(Data state, int revision, {required bool ready, bool mirror = false}) {
    final values = state['reserves'];
    final seat = state['game']?['actor'];
    if (values is! List || seat is! int || seat < 0 || seat >= values.length) {
      reset();
      return;
    }
    if (_revision != revision || mirror != _mirror) {
      reset();
      _revision = revision;
      _budget = values[seat] as int;
      _offset = state['elapsed_ms'] as int? ?? 0;
      _mirror = mirror;
    }
    _allowed = ready;
    if (!ready || (_mirror && !_remoteRunning)) {
      pause();
    } else {
      _start();
    }
  }

  void _start() {
    if (!enabled || running || _fired) return;
    _started = _now();
    _timer = Timer.periodic(const Duration(milliseconds:100), (_) => sample());
    _publish(true);
  }

  void _publish(bool immediate) {
    if (_mirror || onSample == null || !enabled) return;
    if (!immediate && _published >= 0 && _now() - _published < 1000) return;
    _published = _now();
    onSample!(_revision, elapsed, running);
  }

  void sample() {
    if (!running) return;
    final seconds = (elapsed ~/ 1000);
    if (seconds != tick.value) tick.value = seconds;
    _publish(false);
    if (!expired || _fired) return;
    _fired = true;
    pause();
    if (!_mirror) onExpire(_revision);
  }

  void receive(int revision, int spent, bool active) {
    if (!_mirror || revision != _revision || spent < 0 || spent > _budget + graceMs) return;
    _offset = spent;
    _started = null;
    _timer?.cancel();
    _remoteRunning = active;
    _fired = false;
    if (_allowed && active) _start();
    tick.value = spent ~/ 1000;
  }

  void pause() {
    if (!running) return;
    _offset = elapsed;
    _started = null;
    _timer?.cancel();
    _publish(true);
  }

  void reset() {
    _timer?.cancel();
    _started = null;
    _offset = 0;
    _revision = -1;
    _fired = false;
    _remoteRunning = false;
    _published = -1;
  }

  void dispose() {
    reset();
    tick.dispose();
  }
}

class ClockOption extends StatelessWidget {
  const ClockOption({super.key,required this.value,required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => ClaySwitchTile(
    key: const Key('turn-clock'),
    contentPadding: EdgeInsets.zero,
    title: Text(msgText('decision_clock_001')),
    subtitle: Text(value
      ? msgText('decision_clock_002')
      : msgText('decision_clock_003')),
    value: value, onChanged: onChanged,
  );
}

class ClockFace extends StatelessWidget {
  const ClockFace({super.key,required this.clock,required this.name});
  final DecisionClock clock;
  final String name;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable:clock.tick,
    builder:(context,_,child){
      final extra = clock.free == 0;
      final color = extra ? const Color(0xffffb38a) : brass;
      return Container(
        margin:const EdgeInsets.fromLTRB(12,2,12,4),
        padding:const EdgeInsets.symmetric(vertical:6,horizontal:10),
        decoration:BoxDecoration(color:const Color(0xcc042721),borderRadius:BorderRadius.circular(14)),
        child:Row(children:[
          Icon(Icons.timer_outlined,color:color,size:17),
          const SizedBox(width:5),
          Expanded(child:Text(name,style:const TextStyle(color:ivory,fontSize:13),
            maxLines:1,overflow:TextOverflow.ellipsis)),
          Flexible(flex:2,child:FittedBox(fit:BoxFit.scaleDown,child:Text(
            msgText('decision_clock_004', [minuteClock(clock.free), minuteClock(clock.reserve)]),
            style:TextStyle(fontSize:14,color:color,fontWeight:FontWeight.w700,
              fontFeatures:const [FontFeature.tabularFigures()])))),
        ]),
      );
    });
}
