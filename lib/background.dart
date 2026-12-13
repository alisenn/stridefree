// Keeps the app from being killed in the background during a workout.
//
// Android: starts a "foreground service" shown in the notification bar; the system
//          won't kill the app while it runs (even with YouTube etc. open).
// iOS:     no background mode is used (App Review 2.5.4); the app gets suspended.
//          On return, WorkoutController makes up the gap from the treadmill's
//          counters; the workout is saved every 5 s and when going to background.
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'l10n.dart';

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

class WorkoutBackground {
  static bool _initialized = false;

  static void _init() {
    if (_initialized) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'workout',
        channelName: tx('Aktif antrenman', 'Active workout'),
        channelDescription: tx(
          'Antrenman sürerken gösterilir; uygulamanın kapanmasını önler.',
          'Shown during a workout; keeps the app from being closed.',
        ),
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        stopWithTask: false,
      ),
    );
    _initialized = true;
  }

  static Future<void> start(String title, String text) async {
    if (!_isAndroid) return;
    try {
      _init();
      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
        );
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 1001,
          serviceTypes: [ForegroundServiceTypes.connectedDevice],
          notificationTitle: title,
          notificationText: text,
        );
      }
    } catch (e) {
      debugPrint('Ön plan servisi başlatılamadı: $e');
    }
  }

  static Future<void> update(String title, String text) async {
    if (!_isAndroid || !_initialized) return;
    try {
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
      );
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!_isAndroid || !_initialized) return;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }
}
