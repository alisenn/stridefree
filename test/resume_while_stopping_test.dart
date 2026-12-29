import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/l10n.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/screens/workout.dart';
import 'package:stride_free/state.dart';

/// Fake treadmill that counts commands and reports what the test tells it to.
class StoppingTreadmill extends Treadmill {
  StoppingTreadmill({this.canControl = true});

  final bool canControl;
  int starts = 0;
  int pauses = 0;

  @override
  String get name => 'Stopping';
  @override
  bool get controllable => canControl;
  @override
  Stream<TreadmillData> get data => const Stream.empty();
  @override
  Stream<bool> get connection => const Stream.empty();
  @override
  Future<void> start() async => starts++;
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double kmh) async {}
  @override
  Future<void> setIncline(double pct) async {}
  @override
  Future<void> disconnect() async {}
}

/// Device manager whose data stream is fed by the test.
class FedDeviceManager extends DeviceManager {
  final feed = StreamController<TreadmillData>.broadcast(sync: true);
  @override
  Stream<TreadmillData> get data => feed.stream;

  void report(double kmh) {
    last = TreadmillData(speedKmh: kmh);
    feed.add(last);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FedDeviceManager dev;
  late WorkoutController wc;

  Future<void> run(StoppingTreadmill t) async {
    SharedPreferences.setMockInitialValues({'countdown': false, 'lang': 'en'});
    prefs = await SharedPreferences.getInstance();
    dev = FedDeviceManager()..treadmill = t;
    wc = WorkoutController(dev, SettingsStore(), HistoryStore());
    await wc.begin();
    expect(wc.state, RunState.running);
    dev.report(3);
  }

  test('resume waits until the belt has stopped', () async {
    final t = StoppingTreadmill();
    await run(t);
    addTearDown(() => wc.finish());

    await wc.togglePause();
    expect(t.pauses, 1);
    expect(wc.stopping, isTrue);

    dev.report(1.2);
    await wc.togglePause();
    expect(wc.state, RunState.paused, reason: 'the belt is still moving');
    expect(t.starts, 1);

    dev.report(0);
    expect(wc.stopping, isFalse);
    await wc.togglePause();
    expect(wc.state, RunState.running);
    expect(t.starts, 2);
  });

  test('treadmills that never report 0 can resume after 5 s', () async {
    await run(StoppingTreadmill());
    addTearDown(() => wc.finish());
    await wc.togglePause();
    final paused = DateTime.now();

    for (var s = 1; s <= 4; s++) {
      wc.debugCheckStopped(paused.add(Duration(seconds: s)), speedKmh: 3);
      expect(wc.stopping, isTrue);
    }
    wc.debugCheckStopped(paused.add(const Duration(seconds: 6)), speedKmh: 3);
    expect(wc.stopping, isFalse);
  });

  test('a slow stop keeps waiting while the speed goes down', () async {
    await run(StoppingTreadmill());
    addTearDown(() => wc.finish());
    dev.report(12);
    await wc.togglePause();
    final paused = DateTime.now();

    for (var s = 1; s < 24; s++) {
      wc.debugCheckStopped(
        paused.add(Duration(seconds: s)),
        speedKmh: 12 - s * 0.5,
      );
      expect(wc.stopping, isTrue, reason: '$s s');
    }
    wc.debugCheckStopped(paused.add(const Duration(seconds: 24)), speedKmh: 0);
    expect(wc.stopping, isFalse);
  });

  test('a disconnect while stopping ends the wait', () async {
    await run(StoppingTreadmill());
    addTearDown(() => wc.finish());
    await wc.togglePause();
    dev.treadmill = null;
    wc.debugCheckStopped(DateTime.now());
    expect(wc.stopping, isFalse);
    expect(await wc.togglePause(), isFalse, reason: 'not connected');
  });

  test('treadmills the app cannot control resume right away', () async {
    await run(StoppingTreadmill(canControl: false));
    addTearDown(() => wc.finish());
    await wc.togglePause();
    expect(wc.stopping, isFalse);
    await wc.togglePause();
    expect(wc.state, RunState.running);
  });

  testWidgets('the resume button is disabled while the belt is stopping', (
    tester,
  ) async {
    await run(StoppingTreadmill());
    applyLocale(const Locale('en'));
    addTearDown(() => applyLocale(const Locale('tr')));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DeviceManager>.value(value: dev),
          ChangeNotifierProvider.value(value: wc),
          ChangeNotifierProvider.value(value: wc.settings),
        ],
        child: const MaterialApp(
          home: Scaffold(bottomNavigationBar: ActiveWorkoutBar()),
        ),
      ),
    );
    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(button(l10n.pause).onPressed, isNotNull);

    await wc.togglePause();
    await tester.pump();
    expect(button(l10n.resume).onPressed, isNull);

    dev.report(0);
    await tester.pump();
    expect(button(l10n.resume).onPressed, isNotNull);
    wc.finish();
    await tester.pump();
  });
}
