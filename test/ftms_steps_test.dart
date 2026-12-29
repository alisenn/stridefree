import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

List<int> hex(String s) => [
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
];

/// Recorded from a UREVO CyberPad (URTM051): reserved flag bit 13 is set and
/// the last 3 bytes are the step count.
final walking = hex('9c25640050000000000000000000000900000000003a01e00000');
final stopped = hex('9c250000c800008c000000000000001c0000000000e002f20000');

class IdleTreadmill extends Treadmill {
  @override
  String get name => 'Test';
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
  Future<void> setSpeed(double kmh) async {}
  @override
  Future<void> setIncline(double pct) async {}
  @override
  Future<void> disconnect() async {}
}

/// Lets the test send treadmill data without Bluetooth.
class FakeDevices extends DeviceManager {
  final _out = StreamController<TreadmillData>.broadcast(sync: true);
  @override
  Stream<TreadmillData> get data => _out.stream;

  void send(TreadmillData d) {
    last = d;
    _out.add(d);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FTMS step count', () {
    test('read from the recorded packets, other fields unchanged', () {
      final a = parseTreadmillData(walking, countsSteps: true);
      expect(a.steps, 224);
      expect(a.speedKmh, 1.0);
      expect(a.totalDistanceM, 80);
      expect(a.kcal, 9);
      expect(a.elapsedS, 314);

      final b = parseTreadmillData(stopped, countsSteps: true);
      expect(b.steps, 242);
      expect(b.inclinePct, 14);
    });

    test('ignored if the treadmill does not say it counts steps', () {
      expect(parseTreadmillData(walking).steps, isNull);
    });

    test('ignored without bit 13 or with another number of extra bytes', () {
      final noBit = [...walking]..[1] = 0x05;
      expect(parseTreadmillData(noBit, countsSteps: true).steps, isNull);
      final longer = [...walking, 0x01];
      expect(parseTreadmillData(longer, countsSteps: true).steps, isNull);
      final shorter = walking.sublist(0, walking.length - 1);
      expect(parseTreadmillData(shorter, countsSteps: true).steps, isNull);
    });

    test('remaining time, force and power are skipped before the steps', () {
      // flags 0x3801: no speed, remaining time, force + power, bit 13
      final d = parseTreadmillData([
        ...[0x01, 0x38],
        ...[0x3C, 0x00],
        ...[0x01, 0x00, 0x02, 0x00],
        ...[0x35, 0x07, 0x01],
      ], countsSteps: true);
      expect(d.steps, 0x010735);
    });

    test('feature bit 6 tells whether the treadmill counts steps', () {
      expect(ftmsCountsSteps(hex('5c16000003000000')), isTrue); // URTM051
      expect(ftmsCountsSteps(hex('0c16000003000000')), isFalse);
      expect(ftmsCountsSteps(const []), isFalse);
    });
  });

  group('workout', () {
    late FakeDevices dev;
    late WorkoutController wc;

    Future<void> begin() async {
      SharedPreferences.setMockInitialValues({'countdown': false});
      prefs = await SharedPreferences.getInstance();
      dev = FakeDevices()..treadmill = IdleTreadmill();
      wc = WorkoutController(dev, SettingsStore(), HistoryStore());
      addTearDown(() => wc.finish());
      await wc.begin();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(wc.state, RunState.running);
    }

    TreadmillData moving({int? steps}) =>
        TreadmillData(speedKmh: 3, inclinePct: 0, steps: steps);

    test('uses the treadmill count and adds no estimate to it', () async {
      await begin();
      dev.send(moving(steps: 0));
      expect(wc.stepsEstimated, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 1200)); // 1 tick
      expect(wc.steps, 0, reason: 'belt moving, nobody walking');
      dev.send(moving(steps: 2));
      dev.send(moving(steps: 5));
      expect(wc.steps, 5);
    });

    test('keeps the total when the treadmill restarts from 0', () async {
      await begin();
      for (final s in [0, 40, 100, 0, 3]) {
        dev.send(moving(steps: s));
      }
      expect(wc.steps, 103);
    });

    test('still estimates if the treadmill sends no steps', () async {
      await begin();
      dev.send(moving());
      expect(wc.stepsEstimated, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(wc.steps, greaterThan(0));
    });
  });
}
