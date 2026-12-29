import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

/// Fake treadmill with a configurable speed range.
class RangeTreadmill extends Treadmill {
  RangeTreadmill(double min, double max) {
    minSpeed = min;
    maxSpeed = max;
  }

  final speeds = <double>[];

  @override
  String get name => 'Range';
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
  Future<void> setIncline(double pct) async {}
  @override
  Future<void> disconnect() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<double>> startFreeRun(Treadmill t) async {
    SharedPreferences.setMockInitialValues({'countdown': false});
    prefs = await SharedPreferences.getInstance();
    final dev = DeviceManager()..treadmill = t;
    final wc = WorkoutController(dev, SettingsStore(), HistoryStore());
    addTearDown(() => wc.finish());
    await wc.begin();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(wc.state, RunState.running);
    return (t as RangeTreadmill).speeds;
  }

  test('a free run on a walking pad starts at 1 km/h', () async {
    expect(await startFreeRun(RangeTreadmill(1, 6)), [1.0]);
  });

  test('a free run on a running treadmill still starts at 3 km/h', () async {
    expect(await startFreeRun(RangeTreadmill(1, 16)), [3.0]);
  });

  test('the start speed stays within what the walking pad supports', () {
    expect(RangeTreadmill(1.6, 6).startSpeed, 1.6);
    expect(
      RangeTreadmill(0, 6).startSpeed,
      1.0,
      reason: 'starting at 0 would leave the belt stopped',
    );
  });

  test('walking pads are recognized by a top speed of 8 km/h or less', () {
    expect(RangeTreadmill(1, 8).isWalkingPad, isTrue);
    expect(RangeTreadmill(1, 8.1).isWalkingPad, isFalse);
    expect(
      RangeTreadmill(0, 0).isWalkingPad,
      isFalse,
      reason: 'an empty speed range says nothing about the treadmill',
    );
  });

  test('speed buttons match what the treadmill can do', () {
    expect(RangeTreadmill(1, 6).quickSpeeds, [1, 2, 3, 4, 5, 6]);
    expect(RangeTreadmill(1.6, 6).quickSpeeds, [2, 3, 4, 5, 6]);
    expect(RangeTreadmill(1, 16).quickSpeeds, [3, 5, 6.5, 8, 10, 12]);
  });
}
