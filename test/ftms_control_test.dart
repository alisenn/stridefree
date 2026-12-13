import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stride_free/devices.dart';

/// Fake FTMS control point: records written commands and replies via [respond].
class FakeCp {
  final ind = StreamController<List<int>>.broadcast();
  final written = <List<int>>[];
  int? Function(List<int> cmd) respond;
  FakeCp(this.respond);

  Future<void> write(List<int> cmd) async {
    written.add(cmd);
    final r = respond(cmd);
    if (r != null) {
      // Reply after a short delay, like real treadmills.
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
  test('requests control, then sends the command and reads success', () async {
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
    'if control was revoked, requests it again and retries the command once',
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

  test('continues after a timeout on an unresponsive treadmill', () async {
    final cp = FakeCp((_) => null);
    final c = control(cp);
    await c.init();
    final r = await c.command([0x07]);
    expect(r, isNull);
    expect(c.refused, isFalse); // permission assumed, no warning shown
    expect(cp.written.map((e) => e.first), [0x00, 0x07]);
  });

  test(
    'marked as "not controllable" if the treadmill explicitly refuses control',
    () async {
      final cp = FakeCp(
        (cmd) => cmd.first == 0x00 ? ftmsOperationFailed : ftmsSuccess,
      );
      final c = control(cp);
      await c.init();
      expect(c.refused, isTrue);
    },
  );

  test('commands are sent in order, never overlapping', () async {
    final cp = FakeCp((_) => ftmsSuccess);
    final c = control(cp);
    await Future.wait([
      c.init(),
      c.command([0x07]),
      c.command([0x02, 0x2C, 0x01]),
    ]);
    expect(cp.written.map((e) => e.first), [0x00, 0x07, 0x02]);
  });

  test('speed is rounded to the treadmill step and clamped to its limits', () {
    // 0.5 km/h step, 1–12 km/h
    expect(ftmsSpeedValue(3.2, min: 1, max: 12, step: 0.5), 300);
    expect(ftmsSpeedValue(3.3, min: 1, max: 12, step: 0.5), 350);
    expect(ftmsSpeedValue(0.5, min: 1, max: 12, step: 0.5), 100);
    expect(ftmsSpeedValue(20, min: 1, max: 12, step: 0.5), 1200);
    // 0.1 km/h step
    expect(ftmsSpeedValue(5.0, min: 0.8, max: 16, step: 0.1), 500);
    // 0.01 if no step is reported
    expect(ftmsSpeedValue(4.37, min: 1, max: 16, step: 0), 437);
  });
}
