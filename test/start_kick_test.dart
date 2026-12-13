import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

/// Fake treadmill that records the speed/incline commands sent to it.
class RecordingTreadmill extends Treadmill {
  final speeds = <double>[];
  final inclines = <double>[];
  bool canControl = true;

  @override
  String get name => 'Test';
  @override
  bool get controllable => canControl;
  @override
  Stream<TreadmillData> get data => const Stream.empty();
  @override
  Stream<bool> get connection => const Stream.empty();
  @override
  Future<void> start() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setSpeed(double kmh) async => speeds.add(kmh);
  @override
  Future<void> setIncline(double pct) async => inclines.add(pct);

  @override
  Future<void> disconnect() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DeviceManager dev;
  late WorkoutController wc;
  late RecordingTreadmill t;
  final t0 = DateTime(2026, 12, 5, 10);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dev = DeviceManager();
    t = RecordingTreadmill()..supportsIncline = false;
    dev.treadmill = t;
    wc = WorkoutController(dev, SettingsStore(), HistoryStore());
    wc.targetSpeed = 5.0;
    wc.debugArmKick(t0);
  });

  void reported(double kmh) => dev.last = TreadmillData(speedKmh: kmh);

  test(
    'if the treadmill starts at 1 km/h, the target is sent at 3 and 6 s',
    () {
      reported(1.0); // treadmill started at its own minimum speed
      wc.debugKick(t0.add(const Duration(seconds: 1)));
      expect(t.speeds, isEmpty, reason: 'not resent before 3 s have passed');
      wc.debugKick(t0.add(const Duration(seconds: 3)));
      expect(t.speeds, [5.0]);
      wc.debugKick(t0.add(const Duration(seconds: 4)));
      expect(t.speeds, [5.0], reason: 'at 3 s intervals');
      wc.debugKick(t0.add(const Duration(seconds: 6)));
      expect(t.speeds, [5.0, 5.0]);
    },
  );

  test(
    'resent at 3 and 6 s even if the treadmill echoes the target, then stops',
    () {
      reported(
        4.9,
      ); // treadmill reports the target but the actual speed differs
      wc.debugKick(t0.add(const Duration(seconds: 3)));
      expect(t.speeds, [5.0], reason: '3 s: forced send');
      wc.debugKick(t0.add(const Duration(seconds: 4)));
      expect(t.speeds, [5.0], reason: 'at 3 s intervals');
      wc.debugKick(t0.add(const Duration(seconds: 6)));
      expect(t.speeds, [5.0, 5.0], reason: '6 s: last forced send');
      wc.debugKick(t0.add(const Duration(seconds: 7)));
      expect(t.speeds, [5.0, 5.0], reason: 'window over, at target');
      reported(2.0); // user slowed down from the console
      wc.debugKick(t0.add(const Duration(seconds: 10)));
      expect(t.speeds, [5.0, 5.0]);
    },
  );

  test(
    'if the treadmill is still stopped after 20 s, a warning is shown and commands stop',
    () {
      reported(0);
      wc.debugKick(t0.add(const Duration(seconds: 21)));
      expect(wc.beltNotMoving, isTrue);
      final n = t.speeds.length;
      wc.debugKick(t0.add(const Duration(seconds: 25)));
      expect(t.speeds.length, n);
      reported(3.0);
      wc.debugKick(t0.add(const Duration(seconds: 26)));
      expect(wc.beltNotMoving, isFalse);
    },
  );

  test('never sent to a treadmill that does not accept commands', () {
    t.canControl = false;
    reported(0);
    wc.debugKick(t0.add(const Duration(seconds: 3)));
    wc.debugKick(t0.add(const Duration(seconds: 6)));
    expect(t.speeds, isEmpty);
  });

  test('resent if the incline has not reached the target either', () {
    t.supportsIncline = true;
    wc.targetIncline = 5;
    dev.last = const TreadmillData(speedKmh: 5.0, inclinePct: 0);
    wc.debugKick(t0.add(const Duration(seconds: 3)));
    expect(t.speeds, [5.0], reason: 'speed is forced as well');
    expect(t.inclines, [5]);
  });
}
