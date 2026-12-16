import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

/// Fake treadmill whose real start is controlled by the test.
class GatedTreadmill extends Treadmill {
  GatedTreadmill({this.detectStart = true});

  final bool detectStart;
  final speeds = <double>[];
  final started = Completer<void>();
  bool startCalled = false;

  @override
  String get name => 'Gated';
  @override
  bool get supportsStartDetection => detectStart;
  @override
  Stream<TreadmillData> get data => const Stream.empty();
  @override
  Stream<bool> get connection => const Stream.empty();

  @override
  Future<void> waitForStart() =>
      detectStart ? started.future : Future<void>.value();

  @override
  Future<void> start() async {
    startCalled = true;
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double kmh) async => speeds.add(kmh);
  @override
  Future<void> setIncline(double pct) async {}
  @override
  Future<void> disconnect() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DeviceManager dev;
  late WorkoutController wc;

  Future<void> setUpController(Treadmill t) async {
    SharedPreferences.setMockInitialValues({'countdown': false});
    prefs = await SharedPreferences.getInstance();
    dev = DeviceManager();
    dev.treadmill = t;
    wc = WorkoutController(dev, SettingsStore(), HistoryStore());
    addTearDown(() => wc.finish());
  }

  test(
    'waits for the belt to start before starting the clock and sending the target',
    () async {
      final t = GatedTreadmill();
      await setUpController(t);

      await wc.begin();
      expect(wc.state, RunState.starting);
      expect(t.startCalled, isTrue);
      expect(t.speeds, isEmpty);
      expect(wc.elapsed, 0);

      t.started.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(wc.state, RunState.running);
      expect(t.speeds, [3.0]);
      expect(wc.elapsed, 0);
    },
  );

  test(
    'treadmills without start detection keep the old immediate start',
    () async {
      final t = GatedTreadmill(detectStart: false);
      await setUpController(t);

      await wc.begin();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(wc.state, RunState.running);
      expect(t.speeds, [3.0]);
    },
  );

  test(
    'FTMS start signal uses elapsed/distance, never the reported target speed',
    () {
      expect(
        treadmillDataStarted(const TreadmillData(speedKmh: 3)),
        isFalse,
        reason: 'the target speed can be echoed during the countdown',
      );
      expect(treadmillDataStarted(const TreadmillData(elapsedS: 1)), isTrue);
      expect(
        treadmillDataStarted(const TreadmillData(totalDistanceM: 1)),
        isTrue,
      );
    },
  );
}
