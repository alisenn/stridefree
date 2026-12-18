import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stride_free/diagnostics.dart';
import 'package:stride_free/state.dart';

void main() {
  test('formatLine includes tag and sanitizes newlines', () {
    final line = DiagnosticsLog.formatLine(
      DateTime(2026, 12, 14, 18, 2, 3, 45),
      'BLE',
      'first\nsecond',
    );
    expect(line, contains('2026-12-14 18:02:03.045 [BLE] first second'));
  });

  test('keeps the log on stop and starts fresh on re-enable', () async {
    final dir = await Directory.systemTemp.createTemp('stridefree_diag_');
    final log = DiagnosticsLog(
      directoryProvider: () async => dir,
      headerBuilder: () async => 'TEST HEADER',
    );
    addTearDown(() async {
      await log.deleteLog();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    expect(await log.startNewSession(), isTrue);
    log.event('BLE', 'first event');
    await log.flush();
    await log.stop();

    expect(await log.hasLogFile(), isTrue);
    final kept = await log.readLogText();
    expect(kept, contains('first event'));

    expect(await log.startNewSession(), isTrue);
    log.event('BLE', 'second event');
    await log.flush();
    final fresh = await log.readLogText();
    expect(fresh, contains('second event'));
    expect(fresh, isNot(contains('first event')));

    expect(await log.deleteLog(), isTrue);
    expect(await log.hasLogFile(), isFalse);
  });

  test('init with logging enabled keeps the previous session', () async {
    final dir = await Directory.systemTemp.createTemp('stridefree_diag_');
    final log = DiagnosticsLog(
      directoryProvider: () async => dir,
      headerBuilder: () async => 'TEST HEADER',
    );
    addTearDown(() async {
      await log.deleteLog();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    expect(await log.startNewSession(), isTrue);
    log.event('BLE', 'before restart');
    await log.flush();
    await log.stop();

    expect(await log.init(enabled: true), isTrue);
    log.event('BLE', 'after restart');
    await log.flush();
    await log.stop();

    final text = await log.readLogText();
    expect(text, contains('before restart'));
    expect(text, contains('after restart'));
  });

  test('stops at the size limit and notifies once', () async {
    final dir = await Directory.systemTemp.createTemp('stridefree_diag_');
    var limitCalls = 0;
    final log = DiagnosticsLog(
      directoryProvider: () async => dir,
      headerBuilder: () async => 'TEST HEADER',
      maxBytes: 400,
    );
    log.onLimitReached = () => limitCalls++;
    addTearDown(() async {
      await log.deleteLog();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    expect(await log.startNewSession(), isTrue);
    for (var i = 0; i < 40; i++) {
      log.event('BLE', 'line $i ${'x' * 40}');
    }
    await log.flush();

    expect(log.isEnabled, isFalse);
    expect(limitCalls, 1);
    final text = await log.readLogText();
    expect(text, contains('size limit reached'));
  });

  test('diagnostic logging preference is persisted', () async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore();

    expect(settings.diagnosticsLogEnabled, isFalse);
    settings.setDiagnosticsLog(true);

    expect(settings.diagnosticsLogEnabled, isTrue);
    expect(SettingsStore().diagnosticsLogEnabled, isTrue);
  });
}
