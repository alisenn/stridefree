import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/devices.dart';
import 'package:stride_free/models.dart';
import 'package:stride_free/state.dart';

/// Gönderilen hız/eğim komutlarını kaydeden sahte bant.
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

  test('bant 1 km/s ile başlarsa hedef 3 ve 6 sn\'de gönderilir', () {
    reported(1.0); // bant kendi en düşük hızıyla başladı
    wc.debugKick(t0.add(const Duration(seconds: 1)));
    expect(t.speeds, isEmpty, reason: '3 sn dolmadan tekrar gönderilmez');
    wc.debugKick(t0.add(const Duration(seconds: 3)));
    expect(t.speeds, [5.0]);
    wc.debugKick(t0.add(const Duration(seconds: 4)));
    expect(t.speeds, [5.0], reason: '3 sn aralıkla');
    wc.debugKick(t0.add(const Duration(seconds: 6)));
    expect(t.speeds, [5.0, 5.0]);
  });

  test(
    'bant hedefi yankılasa bile 3 ve 6 sn\'de yeniden gönderilir, sonra durur',
    () {
      reported(4.9); // bant hedefi raporluyor ama gerçek hız farklı
      wc.debugKick(t0.add(const Duration(seconds: 3)));
      expect(t.speeds, [5.0], reason: '3 sn: zorunlu gönderim');
      wc.debugKick(t0.add(const Duration(seconds: 4)));
      expect(t.speeds, [5.0], reason: '3 sn aralıkla');
      wc.debugKick(t0.add(const Duration(seconds: 6)));
      expect(t.speeds, [5.0, 5.0], reason: '6 sn: son zorunlu gönderim');
      wc.debugKick(t0.add(const Duration(seconds: 7)));
      expect(t.speeds, [5.0, 5.0], reason: 'pencere bitti, hedefte');
      reported(2.0); // kullanıcı konsoldan yavaşlattı
      wc.debugKick(t0.add(const Duration(seconds: 10)));
      expect(t.speeds, [5.0, 5.0]);
    },
  );

  test('20 sn sonunda bant hâlâ duruyorsa uyarı gösterilir, komut kesilir', () {
    reported(0);
    wc.debugKick(t0.add(const Duration(seconds: 21)));
    expect(wc.beltNotMoving, isTrue);
    final n = t.speeds.length;
    wc.debugKick(t0.add(const Duration(seconds: 25)));
    expect(t.speeds.length, n);
    reported(3.0);
    wc.debugKick(t0.add(const Duration(seconds: 26)));
    expect(wc.beltNotMoving, isFalse);
  });

  test('komut kabul etmeyen bantta hiç gönderilmez', () {
    t.canControl = false;
    reported(0);
    wc.debugKick(t0.add(const Duration(seconds: 3)));
    wc.debugKick(t0.add(const Duration(seconds: 6)));
    expect(t.speeds, isEmpty);
  });

  test('eğim de hedefe gelmediyse tekrar gönderilir', () {
    t.supportsIncline = true;
    wc.targetIncline = 5;
    dev.last = const TreadmillData(speedKmh: 5.0, inclinePct: 0);
    wc.debugKick(t0.add(const Duration(seconds: 3)));
    expect(t.speeds, [5.0], reason: 'hız da zorla gönderilir');
    expect(t.inclines, [5]);
  });
}
