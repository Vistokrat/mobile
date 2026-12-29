import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;
import '../bridge/frb_generated.dart';
import '../bridge/api.dart' as native;
import '../perf_probe.dart';
import '../engine_types.dart';

typedef NativeDirectory = Directory;

/// Keep stack symbols only. Never persist arguments, file paths or widget strings.
class ClientLog {
  ClientLog(this.root);
  final Directory root;
  final _ioZone = Zone.current;
  final events = <Data>[];
  Future<void> _pending=Future.value();
  bool failed=false;
  String? active;
  static const _numeric={'rev','elapsedUs','nativeUs','next'};
  static const _flags={'debug','ok','warning'};
  static final _code=RegExp(r'^[a-zA-Z0-9_-]{1,40}$');
  static final _correlation=RegExp(r'^[a-f0-9]{32}$');
  void write(String kind,{String? token, Object? error, StackTrace? stack, Data? meta}) {
    final id=token??active;
    final event=<String,dynamic>{
      'time':DateTime.now().toUtc().toIso8601String(),
      'kind':kind, if(id!=null && _correlation.hasMatch(id))'token':id,
      for(final entry in (meta??const <String,dynamic>{}).entries)
        if((_numeric.contains(entry.key)&&entry.value is int)||
            (_flags.contains(entry.key)&&entry.value is bool)||
            (const {'op','os','phase','reason'}.contains(entry.key)&&
             entry.value is String&&_code.hasMatch(entry.value)))
          entry.key:entry.value,
      if(error!=null)'type':error.runtimeType.toString(),
      if(stack!=null)'frames':stack.toString().split('\n').take(14)
        .map((s)=>RegExp(r'^#\d+\s+([a-zA-Z0-9_.<>]+)').firstMatch(s)?.group(1))
        .whereType<String>().toList(),
    };
    events.add(event);
    if(events.length>150) events.removeAt(0);
    _pending=_ioZone.run(() => _pending.then((_)async{
      final f=File('${root.path}/client.jsonl');
      if(await f.exists() && await f.length()>512*1024){
        await f.rename('${root.path}/client.previous.jsonl');
      }
      await f.writeAsString('${jsonEncode(event)}\n',mode:FileMode.append,flush:error!=null);
    }).catchError((Object e){
      failed=true;
      debugPrint('ClientLog write failure: ${e.runtimeType}');
    }));
  }
  Future<void> flush()=>_pending;
  void install(){
    final prior=FlutterError.onError;
    FlutterError.onError=(details){
      write('flutter.error',error:details.exception,stack:details.stack);
      prior?.call(details);
    };
    final old=PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError=(error,stack){
      write('platform.error',error:error,stack:stack);
      return old?.call(error,stack)??false;
    };
    write('start',meta:{'os':Platform.operatingSystem,'debug':kDebugMode});
  }
}

final class NativeEngine {
  NativeEngine._(this.log);
  final ClientLog log;
  static Future<NativeEngine> start({Directory? testFolder,String? library}) async {
    perfMark('boot');
    final folder=testFolder??await getApplicationSupportDirectory();
    await folder.create(recursive:true);
    perfMark('folder');
    final log=ClientLog(folder);
    if(testFolder==null)log.install();
    try {
      await RustLib.init(externalLibrary:library==null?null:ExternalLibrary.open(library));
    } catch(e,st) {
      log.write('init.error',error:e,stack:st);
      rethrow;
    }
    return NativeEngine._(log);
  }

  Future<Data> call(Data command)async{
    // This is a local request ID for replay and diagnostics, never the room credential.
    final id = command['token'] as String? ?? uniqueId();
    final watch=Stopwatch()..start();
    log.active=id;
    final meta={'op':command['op'],'rev':command['rev']};
    log.write('bridge.start',token:id,meta:meta);
    try {
      final result=jsonDecode(await native.dispatch(directory:log.root.path,
        request:jsonEncode({...command,'token':id}))) as Data;
      log.write('bridge.end',token:id,meta:{
        ...meta,'elapsedUs':watch.elapsedMicroseconds,'ok':result['ok'],
        'nativeUs':result['trace']?['us'],'next':result['rev'],'reason':result['trace']?['reason'],
        'phase':result['state']?['game']?['phase'],'warning':result['warning']!=null,
      });
      if(result['ok']!=true) throw EngineFailure(result['error'] as String);
      if(result['state']!=null)result['state']['_rev']=result['rev'];
      return result;
    } catch(e,st) {
      log.write('bridge.error',token:id,error:e,stack:st,meta:meta);
      rethrow;
    } finally { if(log.active==id) log.active=null; }
  }
}
