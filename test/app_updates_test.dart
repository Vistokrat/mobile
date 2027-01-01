import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferans/app_updates.dart';
import 'package:preferans/engine.dart';
import 'package:preferans/main.dart';
import 'package:preferans/l10n/strings.dart';

class _Local implements Engine {
  @override
  ClientLog get log => throw StateError('Unexpected log access');
  @override
  Future<Data> call(Data command) async {
    if (command['op'] == 'catalog') {
      return {
        'games': [],
        'players': {
          'language': 'en',
          'selected': 'main',
          'items': {'main': {'name':'Player 1', 'learning':false}},
        },
      };
    }
    throw StateError('Update touched game data');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vistokrat/updates');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const offer = <String, Object>{
    'latest': '0.1.17', 'build': 34, 'current': 33, 'minimum': 33,
    'available': true, 'required': false, 'maintenance': false, 'publicBuild': true,
  };
  late AppUpdates updates;
  late List<String> calls;
  setUp(() {
    updates = AppUpdates(android:true);
    calls = [];
    appLanguage.value = 'en';
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    appLanguage.value = 'ru';
  });
  void serve(Future<Object?> Function(String) result) {
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.arguments, isNull);
      calls.add(call.method);
      return result(call.method);
    });
  }
  Future<void> profile(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(home:Scaffold(body:UpdateButton(updates:updates))));
  }

  testWidgets('Startup does not block the lobby and Later installs nothing', (t) async {
    final status = Completer<Object?>();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    serve((_) => status.future);
    await t.pumpWidget(PreferansApp(engine:_Local(), updates:updates));
    await t.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('new-game')), findsOneWidget);
    expect(calls, ['check']);
    status.complete(offer);
    await t.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    await t.tap(find.text('Later'));
    await t.pumpAndSettle();
    expect(calls, ['check']);
    expect(find.byKey(const Key('new-game')), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Offline startup remains playable with no blocking dialog', (t) async {
    serve((_) async => throw PlatformException(code:'network'));
    await t.pumpWidget(PreferansApp(engine:_Local(), updates:updates));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('new-game')), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(calls,['check']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Profile shows no update and rejects inconsistent metadata', (t) async {
    var bad = false;
    serve((_) async => {...offer,'current':34,'available':bad});
    await profile(t);
    await t.tap(find.text('Check for updates'));
    await t.pumpAndSettle();
    expect(find.text('You’re up to date'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    bad = true;
    await t.tap(find.text('Check for updates'));
    await t.pumpAndSettle();
    expect(find.text('Update check unavailable'), findsOneWidget);
    expect(find.text('Update'), findsNothing);
    expect(calls, ['check','check']);
  });

  testWidgets('Cancel during download and double tap cannot start a second install', (t) async {
    final download = Completer<Object?>();
    serve((method) async {
      if (method == 'install') return download.future;
      if (method == 'cancel') {
        download.completeError(PlatformException(code:'cancelled'));
        return true;
      }
      return offer;
    });
    await profile(t);
    await t.tap(find.text('Check for updates'));
    await t.pumpAndSettle();
    await t.tap(find.text('Update'));
    await t.tap(find.text('Update'));
    await t.pump();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls, ['check','install','cancel']);
    expect(find.byType(AlertDialog),findsNothing);
  });

  testWidgets('Russian narrow dialog refuses an untrusted build and keeps offline access', (t) async {
    appLanguage.value='ru';
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320,600);
    addTearDown(t.view.reset);
    serve((method) async {
      if (method == 'install') throw PlatformException(code:'untrusted');
      return offer;
    });
    await profile(t);
    await t.tap(find.text('Проверить обновления'));
    await t.pumpAndSettle();
    await t.tap(find.text('Обновить'));
    await t.pumpAndSettle();
    expect(find.textContaining('Установка остановлена'),findsOneWidget);
    await t.tap(find.text('Позже'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(t.takeException(),isNull);
  });

  testWidgets('A lab build must not install a public APK', (t) async {
    serve((_) async => {...offer, 'publicBuild':false});
    await profile(t);
    await t.tap(find.text('Check for updates'));
    await t.pumpAndSettle();
    expect(find.textContaining('server administrator'), findsOneWidget);
    expect(find.textContaining('GitHub'), findsNothing);
    expect(find.text('Update'), findsNothing);
    expect(calls,['check']);
  });

  testWidgets('A failed recheck retains the restriction but no stale install button', (t) async {
    serve((_) async {
      if (calls.length > 1) throw PlatformException(code:'network');
      return {...offer, 'minimum':34, 'required':true};
    });
    await profile(t);
    final context=t.element(find.byType(UpdateButton));
    for (final expected in ['Update available','Update check unavailable']) {
      await t.tap(find.text('Check for updates'));
      await t.pumpAndSettle();
      expect(find.text(expected),findsOneWidget);
      await t.tap(find.text(calls.length == 1 ? 'Later' : 'Close'));
      await t.pumpAndSettle();
    }
    if (!context.mounted) fail('profile closed');
    final entry = updates.allowOnline(context);
    await t.pumpAndSettle();
    expect(find.text('Update'),findsNothing);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(await entry,isFalse);
    expect(calls,['check','check','check']);
  });

  for (final maintenance in [true,false]) {
    testWidgets('Online gate refuses maintenance=$maintenance and accepts a fresh status', (t) async {
      bool blocked = true;
      serve((_) async => blocked ? {...offer,'maintenance':maintenance,
        'minimum':maintenance ? 33 : 34, 'required':!maintenance} : offer);
      await profile(t);
      final context=t.element(find.byType(UpdateButton));
      final entry = updates.allowOnline(context);
      await t.pumpAndSettle();
      expect(find.textContaining(maintenance ? 'under maintenance' : 'Update to play'),findsOneWidget);
      await t.tap(find.text('Later'));
      await t.pumpAndSettle();
      expect(await entry,isFalse);
      blocked=false;
      await t.tap(find.text('Check for updates'));
      await t.pumpAndSettle();
      await t.tap(find.text('Later'));
      await t.pumpAndSettle();
      expect(context.mounted,isTrue);
      if(context.mounted) expect(await updates.allowOnline(context),isTrue);
    });
  }
}
