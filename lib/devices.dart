// Bluetooth cihaz katmanı: FTMS koşu bandı, nabız bandı ve demo (simülasyon) bandı.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'fitshow.dart';
import 'l10n.dart';
import 'models.dart';

/// flutter_blue_plus lisansı: kişisel / kâr amacı gütmeyen kullanım ücretsiz.
/// Uygulamayı ticari bir şirket olarak yayınlarsanız [License.commercial] gerekir.
const kBleLicense = License.nonprofit;

// Bluetooth SIG standart UUID'leri
final ftmsService = Guid('1826');
final treadmillDataChar = Guid('2ACD');
final controlPointChar = Guid('2AD9');
final speedRangeChar = Guid('2AD4');
final inclineRangeChar = Guid('2AD5');
final hrService = Guid('180D');
final hrMeasurementChar = Guid('2A37');

abstract class Treadmill {
  String get name;
  bool get isDemo => false;
  Stream<TreadmillData> get data;
  Stream<bool> get connection;

  double minSpeed = 1.0;
  double maxSpeed = 16.0;
  double minIncline = 0;
  double maxIncline = 15;
  bool supportsIncline = true;

  /// false: bant uygulamadan komut kabul etmiyor (yalnızca veri gönderiyor).
  /// O zaman bant kendi düğmeleriyle kullanılır, uygulama yine kaydeder.
  bool get controllable => true;

  Future<void> start();
  Future<void> pause();
  Future<void> stop();
  Future<void> setSpeed(double kmh);
  Future<void> setIncline(double pct);
  Future<void> disconnect();
}

// ---------------------------------------------------------------------------
// FTMS ayrıştırıcı (Fitness Machine Service, Treadmill Data 0x2ACD)
// ---------------------------------------------------------------------------

class _Reader {
  final List<int> b;
  int i = 0;
  _Reader(this.b);
  bool has(int n) => i + n <= b.length;
  int u8() => b[i++];
  int u16() {
    final v = b[i] | (b[i + 1] << 8);
    i += 2;
    return v;
  }

  int s16() {
    final v = u16();
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  int u24() {
    final v = b[i] | (b[i + 1] << 8) | (b[i + 2] << 16);
    i += 3;
    return v;
  }
}

@visibleForTesting
TreadmillData parseTreadmillData(List<int> bytes) {
  if (bytes.length < 2) return const TreadmillData();
  final r = _Reader(bytes);
  final flags = r.u16();
  bool f(int bit) => (flags & (1 << bit)) != 0;

  double? speed, incline;
  int? dist, kcal, hr, elapsed;
  try {
    if (!f(0) && r.has(2)) speed = r.u16() / 100.0; // bit0=0 → anlık hız var
    if (f(1) && r.has(2)) r.u16(); // ortalama hız
    if (f(2) && r.has(3)) dist = r.u24();
    if (f(3) && r.has(4)) {
      incline = r.s16() / 10.0;
      r.s16(); // rampa açısı
    }
    if (f(4) && r.has(4)) {
      r.u16();
      r.u16(); // yükseklik kazancı +/-
    }
    if (f(5) && r.has(1)) r.u8(); // anlık tempo
    if (f(6) && r.has(1)) r.u8(); // ortalama tempo
    if (f(7) && r.has(5)) {
      kcal = r.u16();
      r.u16();
      r.u8();
    }
    if (f(8) && r.has(1)) hr = r.u8();
    if (f(9) && r.has(1)) r.u8(); // MET
    if (f(10) && r.has(2)) elapsed = r.u16();
  } catch (_) {
    // Kısa / standart dışı paketlerde elde edilenle devam
  }
  return TreadmillData(
    speedKmh: speed,
    inclinePct: incline,
    totalDistanceM: dist,
    kcal: (kcal != null && kcal != 0xFFFF) ? kcal : null,
    heartRate: (hr != null && hr > 0) ? hr : null,
    elapsedS: elapsed,
  );
}

@visibleForTesting
int parseHeartRate(List<int> b) {
  if (b.length < 2) return 0;
  final is16 = (b[0] & 0x01) != 0;
  if (is16 && b.length >= 3) return b[1] | (b[2] << 8);
  return b[1];
}

// ---------------------------------------------------------------------------
// FTMS Control Point (0x2AD9) protokolü — Bluetooth'tan bağımsız, test edilebilir
// ---------------------------------------------------------------------------

/// FTMS Control Point sonuç kodları (yanıt: 0x80, istek opcode'u, sonuç).
const ftmsSuccess = 0x01;
const ftmsOpNotSupported = 0x02;
const ftmsInvalidParameter = 0x03;
const ftmsOperationFailed = 0x04;
const ftmsControlNotPermitted = 0x05;

/// Komutları sırayla gönderir ve bandın onayını (indication) bekler.
///
/// Birçok bant önce "Request Control" (0x00) için başarı yanıtı vermeden sonraki
/// komutları sessizce yok sayar; bazıları izni zamanla geri alır ve
/// "Control Not Permitted" döner. Bu sınıf izni gerektiğinde yeniden ister ve
/// komutu bir kez tekrarlar. Yanıt gelmezse (bazı bantlar hiç göndermez)
/// zaman aşımından sonra devam eder.
class FtmsControl {
  final Future<void> Function(List<int> bytes) _write;
  final Duration timeout;
  bool _granted = false;
  bool _refused = false;
  Future<void> _queue = Future.value();
  Completer<List<int>>? _pending;
  int? _pendingOp;

  FtmsControl(
    this._write,
    Stream<List<int>> indications, {
    this.timeout = const Duration(milliseconds: 1500),
  }) {
    indications.listen(_onIndication);
  }

  /// Bant kontrol iznini açıkça reddetti mi (yanıt geldi ve başarısızdı).
  bool get refused => _refused;

  /// Son komutun sonucu (null: yanıt gelmedi).
  int? lastResult;

  void _onIndication(List<int> v) {
    if (v.length >= 3 && v[0] == 0x80 && v[1] == _pendingOp) {
      final p = _pending;
      if (p != null && !p.isCompleted) p.complete(v);
    }
  }

  /// Komutu yazar, yanıtın sonuç kodunu döndürür (zaman aşımında null).
  Future<int?> _send(List<int> cmd) async {
    _pendingOp = cmd.first;
    final c = _pending = Completer<List<int>>();
    try {
      await _write(cmd);
    } catch (e) {
      debugPrint('FTMS yazma hatası: $e');
      return null;
    }
    try {
      final r = await c.future.timeout(timeout);
      return r[2];
    } on TimeoutException {
      return null;
    } finally {
      _pending = null;
      _pendingOp = null;
    }
  }

  Future<void> _requestControl() async {
    final r = await _send([0x00]);
    // Yanıt hiç gelmezse izin varsayılır (bazı bantlar indication göndermez).
    _granted = r == null || r == ftmsSuccess;
    _refused = r != null && r != ftmsSuccess;
  }

  /// Bağlanınca bir kez çağrılır.
  Future<void> init() => _enqueue(_requestControl);

  /// Komutu kuyruğa alır; gerekirse önce izin ister, izin geri alınmışsa bir kez
  /// yeniden ister ve tekrar dener. Sonuç kodunu döndürür.
  Future<int?> command(List<int> cmd) {
    final done = Completer<int?>();
    _enqueue(() async {
      if (!_granted) await _requestControl();
      var r = await _send(cmd);
      if (r == ftmsControlNotPermitted) {
        await _requestControl();
        r = await _send(cmd);
      }
      if (r == ftmsSuccess) _refused = false;
      lastResult = r;
      done.complete(r);
    });
    return done.future;
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _queue.then((_) => job());
    _queue = next.catchError((Object e) => debugPrint('FTMS: $e'));
    return next;
  }
}

/// Hızı bandın bildirdiği adıma (Supported Speed Range, 0.01 km/s birim) yuvarlar.
@visibleForTesting
int ftmsSpeedValue(
  double kmh, {
  double min = 0,
  double max = 99,
  double step = 0.01,
}) {
  final s = step <= 0 ? 0.01 : step;
  final snapped = min + ((kmh.clamp(min, max) - min) / s).round() * s;
  return (snapped.clamp(min, max) * 100).round();
}

// ---------------------------------------------------------------------------
// Gerçek FTMS koşu bandı
// ---------------------------------------------------------------------------

/// Bağlanır, servisleri keşfeder ve uygun sürücüyü seçer:
/// standart FTMS varsa onu, yoksa FitShow özel protokolünü kullanır.
Future<Treadmill> connectAnyTreadmill(
  BluetoothDevice device, {
  required int age,
  required double weightKg,
  bool fitshowMiles = false,
  bool preferFitShow = false,
}) async {
  await device.connect(
    license: kBleLicense,
    timeout: const Duration(seconds: 15),
  );
  try {
    final services = await device.discoverServices();
    final ftms = services.where((s) => s.uuid == ftmsService).firstOrNull;
    if (ftms != null && !preferFitShow) {
      return await FtmsTreadmill.attach(device, ftms);
    }
    final fs = await FitShowTreadmill.tryAttach(
      device,
      services,
      age: age,
      weightKg: weightKg,
      miles: fitshowMiles,
    );
    if (fs != null) return fs;
    if (ftms != null) return await FtmsTreadmill.attach(device, ftms);
  } catch (e) {
    await device.disconnect();
    rethrow;
  }
  await device.disconnect();
  throw Exception(
    tx(
      'Bu cihazda desteklenen bir koşu bandı protokolü bulunamadı (FTMS veya FitShow).',
      'No supported treadmill protocol found on this device (FTMS or FitShow).',
    ),
  );
}

class FtmsTreadmill extends Treadmill {
  final BluetoothDevice device;
  FtmsControl? _ctl;
  double _speedStep = 0.01;
  final _data = StreamController<TreadmillData>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final List<StreamSubscription> _subs = [];
  TreadmillData _merged = const TreadmillData();

  FtmsTreadmill._(this.device);

  @override
  String get name => device.platformName.isNotEmpty
      ? device.platformName
      : (device.advName.isNotEmpty ? device.advName : device.remoteId.str);

  @override
  Stream<TreadmillData> get data => _data.stream;
  @override
  Stream<bool> get connection => _conn.stream;

  static Future<FtmsTreadmill> attach(
    BluetoothDevice device,
    BluetoothService ftms,
  ) async {
    final t = FtmsTreadmill._(device);
    await t._setup(ftms);
    return t;
  }

  Future<void> _setup(BluetoothService ftms) async {
    _subs.add(
      device.connectionState.listen((s) {
        _conn.add(s == BluetoothConnectionState.connected);
      }),
    );

    BluetoothCharacteristic? find(Guid g) =>
        ftms.characteristics.where((c) => c.uuid == g).firstOrNull;

    final dataC = find(treadmillDataChar);
    if (dataC != null) {
      _subs.add(
        dataC.onValueReceived.listen((v) {
          _merged = _merged.merge(parseTreadmillData(v));
          _data.add(_merged);
        }),
      );
      await dataC.setNotifyValue(true);
    }

    final sr = find(speedRangeChar);
    if (sr != null) {
      try {
        final r = _Reader(await sr.read());
        if (r.has(4)) {
          minSpeed = r.u16() / 100;
          maxSpeed = r.u16() / 100;
        }
        if (r.has(2)) _speedStep = r.u16() / 100;
      } catch (_) {}
    }
    final ir = find(inclineRangeChar);
    supportsIncline = ir != null;
    if (ir != null) {
      try {
        final r = _Reader(await ir.read());
        if (r.has(4)) {
          minIncline = r.s16() / 10;
          maxIncline = r.s16() / 10;
        }
      } catch (_) {}
    }

    final cp = find(controlPointChar);
    if (cp != null) {
      final ind = StreamController<List<int>>.broadcast();
      _subs.add(cp.onValueReceived.listen(ind.add));
      try {
        await cp.setNotifyValue(true); // indication: komut yanıtları
      } catch (e) {
        debugPrint('FTMS control point bildirimi açılamadı: $e');
      }
      _ctl = FtmsControl(
        (b) => cp.write(b, withoutResponse: false),
        ind.stream,
      );
      await _ctl!.init(); // Request Control
    }
  }

  /// Control point yoksa ya da bant izni reddettiyse bant yalnızca veri gönderir.
  @override
  bool get controllable => _ctl != null && !_ctl!.refused;

  Future<void> _cmd(List<int> bytes) async {
    final r = await _ctl?.command(bytes);
    if (r != null && r != ftmsSuccess) {
      debugPrint('FTMS komutu ${bytes.first} reddedildi: sonuç $r');
    }
  }

  @override
  Future<void> start() => _cmd([0x07]);
  @override
  Future<void> pause() => _cmd([0x08, 0x02]);
  @override
  Future<void> stop() => _cmd([0x08, 0x01]);

  @override
  Future<void> setSpeed(double kmh) {
    final v = ftmsSpeedValue(
      kmh,
      min: minSpeed,
      max: maxSpeed,
      step: _speedStep,
    );
    return _cmd([0x02, v & 0xFF, (v >> 8) & 0xFF]);
  }

  @override
  Future<void> setIncline(double pct) {
    if (!supportsIncline) return Future.value();
    var v = (pct.clamp(minIncline, maxIncline) * 10).round();
    if (v < 0) v += 0x10000;
    return _cmd([0x03, v & 0xFF, (v >> 8) & 0xFF]);
  }

  @override
  Future<void> disconnect() async {
    for (final s in _subs) {
      await s.cancel();
    }
    try {
      await device.disconnect();
    } catch (_) {}
    _conn.add(false);
  }
}

// ---------------------------------------------------------------------------
// Demo bandı – cihaz olmadan uygulamayı denemek için
// ---------------------------------------------------------------------------

class SimulatedTreadmill extends Treadmill {
  final _data = StreamController<TreadmillData>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final _rnd = Random();
  Timer? _timer;
  double _speed = 0, _target = 0, _incline = 0, _targetIncline = 0, _dist = 0;
  bool _running = false;

  SimulatedTreadmill() {
    maxSpeed = 18;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  @override
  String get name => tx('Demo Koşu Bandı', 'Demo Treadmill');
  @override
  bool get isDemo => true;
  @override
  Stream<TreadmillData> get data => _data.stream;
  @override
  Stream<bool> get connection => _conn.stream;

  void _tick() {
    final goal = _running ? _target : 0.0;
    final d = goal - _speed;
    _speed += d.abs() < 0.25 ? d : 0.25 * d.sign; // gerçekçi hızlanma
    final di = _targetIncline - _incline;
    _incline += di.abs() < 0.5 ? di : 0.5 * di.sign;
    _dist += _speed / 3.6 * 0.5;
    final hr = _speed < 0.5
        ? null
        : (70 + _speed * 8 + _incline * 2 + _rnd.nextInt(4)).round();
    _data.add(
      TreadmillData(
        speedKmh: double.parse(_speed.toStringAsFixed(2)),
        inclinePct: _incline,
        totalDistanceM: _dist.round(),
        heartRate: hr,
      ),
    );
  }

  @override
  Future<void> start() async {
    _running = true;
    if (_target < minSpeed) _target = 3.0;
  }

  @override
  Future<void> pause() async => _running = false;
  @override
  Future<void> stop() async {
    _running = false;
    _target = 0;
    _targetIncline = 0;
  }

  @override
  Future<void> setSpeed(double kmh) async =>
      _target = kmh.clamp(minSpeed, maxSpeed);
  @override
  Future<void> setIncline(double pct) async =>
      _targetIncline = pct.clamp(minIncline, maxIncline);

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _conn.add(false);
  }
}

// ---------------------------------------------------------------------------
// Nabız bandı (standart Heart Rate Service 0x180D)
// ---------------------------------------------------------------------------

class HeartRateMonitor {
  final BluetoothDevice device;
  final _hr = StreamController<int>.broadcast();
  final List<StreamSubscription> _subs = [];

  HeartRateMonitor._(this.device);

  String get name => device.platformName.isNotEmpty
      ? device.platformName
      : tx('Nabız bandı', 'Heart-rate strap');
  Stream<int> get heartRate => _hr.stream;

  static Future<HeartRateMonitor> connect(BluetoothDevice device) async {
    final m = HeartRateMonitor._(device);
    await device.connect(
      license: kBleLicense,
      timeout: const Duration(seconds: 15),
    );
    final services = await device.discoverServices();
    final svc = services.where((s) => s.uuid == hrService).firstOrNull;
    final c = svc?.characteristics
        .where((c) => c.uuid == hrMeasurementChar)
        .firstOrNull;
    if (c == null) {
      await device.disconnect();
      throw Exception(
        tx(
          'Bu cihazda nabız servisi bulunamadı.',
          'No heart-rate service found on this device.',
        ),
      );
    }
    m._subs.add(c.onValueReceived.listen((v) => m._hr.add(parseHeartRate(v))));
    await c.setNotifyValue(true);
    return m;
  }

  Future<void> disconnect() async {
    for (final s in _subs) {
      await s.cancel();
    }
    try {
      await device.disconnect();
    } catch (_) {}
  }
}
