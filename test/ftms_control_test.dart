import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stride_free/devices.dart';

/// Sahte FTMS control point: yazılan komutları kaydeder, [respond] ile yanıt üretir.
class FakeCp {
  final ind = StreamController<List<int>>.broadcast();
  final written = <List<int>>[];
  int? Function(List<int> cmd) respond;
  FakeCp(this.respond);

  Future<void> write(List<int> cmd) async {
    written.add(cmd);
    final r = respond(cmd);
    if (r != null) {
      // Gerçek bantlar gibi biraz sonra yanıt ver.
      scheduleMicrotask(() => ind.add([0x80, cmd.first, r]));
    }
  }
}

FtmsControl control(FakeCp cp) => FtmsControl(
  cp.write,
  cp.ind.stream,
  timeout: const Duration(milliseconds: 50),
);

void main() {
  test('izin istenir, sonra komut gönderilir ve başarı okunur', () async {
    final cp = FakeCp((_) => ftmsSuccess);
    final c = control(cp);
    await c.init();
    final r = await c.command([0x07]);
    expect(r, ftmsSuccess);
    expect(cp.written, [
      [0x00],
      [0x07],
    ]);
    expect(c.refused, isFalse);
  });

  test(
    'izin geri alınmışsa yeniden istenir ve komut bir kez tekrarlanır',
    () async {
      var denyOnce = true;
      final cp = FakeCp((cmd) {
        if (cmd.first == 0x02 && denyOnce) {
          denyOnce = false;
          return ftmsControlNotPermitted;
        }
        return ftmsSuccess;
      });
      final c = control(cp);
      await c.init();
      final r = await c.command([0x02, 0x2C, 0x01]);
      expect(r, ftmsSuccess);
      expect(cp.written.map((e) => e.first), [0x00, 0x02, 0x00, 0x02]);
    },
  );

  test('yanıt vermeyen bantta zaman aşımından sonra devam edilir', () async {
    final cp = FakeCp((_) => null);
    final c = control(cp);
    await c.init();
    final r = await c.command([0x07]);
    expect(r, isNull);
    expect(c.refused, isFalse); // izin varsayıldı, uyarı gösterilmez
    expect(cp.written.map((e) => e.first), [0x00, 0x07]);
  });

  test(
    'bant izni açıkça reddederse "kontrol edilemez" olarak işaretlenir',
    () async {
      final cp = FakeCp(
        (cmd) => cmd.first == 0x00 ? ftmsOperationFailed : ftmsSuccess,
      );
      final c = control(cp);
      await c.init();
      expect(c.refused, isTrue);
    },
  );

  test('komutlar sırayla gider, üst üste binmez', () async {
    final cp = FakeCp((_) => ftmsSuccess);
    final c = control(cp);
    await Future.wait([
      c.init(),
      c.command([0x07]),
      c.command([0x02, 0x2C, 0x01]),
    ]);
    expect(cp.written.map((e) => e.first), [0x00, 0x07, 0x02]);
  });

  test('hız bandın adımına ve sınırlarına yuvarlanır', () {
    // 0.5 km/s adım, 1–12 km/s
    expect(ftmsSpeedValue(3.2, min: 1, max: 12, step: 0.5), 300);
    expect(ftmsSpeedValue(3.3, min: 1, max: 12, step: 0.5), 350);
    expect(ftmsSpeedValue(0.5, min: 1, max: 12, step: 0.5), 100);
    expect(ftmsSpeedValue(20, min: 1, max: 12, step: 0.5), 1200);
    // 0.1 km/s adım
    expect(ftmsSpeedValue(5.0, min: 0.8, max: 16, step: 0.1), 500);
    // Adım bildirilmemişse 0.01
    expect(ftmsSpeedValue(4.37, min: 1, max: 16, step: 0), 437);
  });
}
