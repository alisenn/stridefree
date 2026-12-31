// App state: settings, programs, history, devices and the active workout.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, Locale;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'background.dart';
import 'diagnostics.dart';
import 'devices.dart';
import 'l10n.dart';
import 'models.dart';

late SharedPreferences prefs;

// ---------------------------------------------------------------------------
class SettingsStore extends ChangeNotifier {
  double weightKg = prefs.getDouble('weight') ?? 75;
  double heightCm = prefs.getDouble('height') ?? 170;

  /// The app's 3 s countdown on start. null = not asked yet (counts down).
  /// Can be turned off if the treadmill already does its own countdown.
  bool? appCountdown = prefs.getBool('countdown');

  void setAppCountdown(bool v) {
    prefs.setBool('countdown', appCountdown = v);
    notifyListeners();
  }

  /// Whether the workout screen also shows steps, pace, elevation and incline
  /// presets. The choice is remembered.
  bool workoutDetails = prefs.getBool('workoutDetails') ?? false;

  void setWorkoutDetails(bool v) {
    prefs.setBool('workoutDetails', workoutDetails = v);
    notifyListeners();
  }

  int age = prefs.getInt('age') ?? 30;
  double speedLimit = prefs.getDouble('speedLimit') ?? 16;
  double speedStep = prefs.getDouble('speedStep') ?? 0.5;
  double weeklyGoalKm = prefs.getDouble('weeklyGoal') ?? 20;
  bool fitshowMiles = prefs.getBool('fsMiles') ?? false;
  bool preferFitShow = prefs.getBool('fsPrefer') ?? false;

  /// Diagnostic logging of Bluetooth connections. Off unless the user enables
  /// it in Profile > Diagnostics. The log file itself is optional.
  bool diagnosticsLogEnabled = prefs.getBool('diagLog') ?? false;

  void setDiagnosticsLog(bool v) {
    prefs.setBool('diagLog', diagnosticsLogEnabled = v);
    notifyListeners();
  }

  /// UI language: 'system', 'tr', 'en' or 'es'.
  String language = prefs.getString('lang') ?? 'system';

  /// Language for MaterialApp; null follows the phone's language.
  Locale? get localeOverride => language == 'system' ? null : Locale(language);

  /// Applies the saved language choice to the l10n layer.
  void applyLanguage() {
    applyLocale(switch (language) {
      'tr' => const Locale('tr'),
      'en' => const Locale('en'),
      'es' => const Locale('es'),
      _ => resolvedSystemLocale(),
    });
  }

  void setLanguage(String v) {
    prefs.setString('lang', language = v);
    applyLanguage();
    notifyListeners();
  }

  /// For treadmills without motorized incline, inclined by raising the front feet.
  bool manualInclineEnabled = prefs.getBool('manIncEnabled') ?? false;

  /// Whether the incline feet are currently attached (toggled from the workout screen).
  bool manualInclineActive = prefs.getBool('manIncActive') ?? true;

  /// Treadmill incline (%) with the feet attached.
  double manualInclinePct = prefs.getDouble('manIncPct') ?? 5;

  /// The manual incline value if in use, otherwise null.
  double? get manualIncline =>
      manualInclineEnabled && manualInclineActive ? manualInclinePct : null;

  void setFitShow({bool? miles, bool? prefer}) {
    if (miles != null) prefs.setBool('fsMiles', fitshowMiles = miles);
    if (prefer != null) prefs.setBool('fsPrefer', preferFitShow = prefer);
    notifyListeners();
  }

  void setManualIncline({bool? enabled, bool? active, double? pct}) {
    if (enabled != null) {
      prefs.setBool('manIncEnabled', manualInclineEnabled = enabled);
    }
    if (active != null) {
      prefs.setBool('manIncActive', manualInclineActive = active);
    }
    if (pct != null) prefs.setDouble('manIncPct', manualInclinePct = pct);
    notifyListeners();
  }

  int get maxHr => 220 - age;

  Map<String, dynamic> toJson() => {
    'weight': weightKg,
    'height': heightCm,
    if (appCountdown != null) 'countdown': appCountdown,
    'age': age,
    'speedLimit': speedLimit,
    'speedStep': speedStep,
    'weeklyGoal': weeklyGoalKm,
    'manIncEnabled': manualInclineEnabled,
    'manIncPct': manualInclinePct,
  };

  void restore(Map<String, dynamic> j) {
    double? d(String k) => (j[k] as num?)?.toDouble();
    final cd = j['countdown'];
    if (cd is bool) setAppCountdown(cd);
    setManualIncline(enabled: j['manIncEnabled'] as bool?, pct: d('manIncPct'));
    update(
      weight: d('weight'),
      height: d('height'),
      age: (j['age'] as num?)?.toInt(),
      limit: d('speedLimit'),
      step: d('speedStep'),
      weekly: d('weeklyGoal'),
    );
  }

  void update({
    double? weight,
    double? height,
    int? age,
    double? limit,
    double? step,
    double? weekly,
  }) {
    if (weight != null) prefs.setDouble('weight', weightKg = weight);
    if (height != null) prefs.setDouble('height', heightCm = height);
    if (age != null) prefs.setInt('age', this.age = age);
    if (limit != null) prefs.setDouble('speedLimit', speedLimit = limit);
    if (step != null) prefs.setDouble('speedStep', speedStep = step);
    if (weekly != null) prefs.setDouble('weeklyGoal', weeklyGoalKm = weekly);
    notifyListeners();
  }

  /// Heart rate zone 1..5 (0 = no data)
  int hrZone(int? hr) {
    if (hr == null || hr <= 0) return 0;
    final p = hr / maxHr;
    if (p < 0.6) return 1;
    if (p < 0.7) return 2;
    if (p < 0.8) return 3;
    if (p < 0.9) return 4;
    return 5;
  }
}

// ---------------------------------------------------------------------------
class ProgramStore extends ChangeNotifier {
  final List<WorkoutProgram> custom = [];

  ProgramStore() {
    final raw = prefs.getString('programs');
    if (raw != null) {
      custom.addAll(
        (jsonDecode(raw) as List).map(
          (e) => WorkoutProgram.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );
    }
  }

  List<WorkoutProgram> get all => [...builtInPrograms, ...custom];

  void _save() {
    prefs.setString(
      'programs',
      jsonEncode(custom.map((p) => p.toJson()).toList()),
    );
    notifyListeners();
  }

  void upsert(WorkoutProgram p) {
    final i = custom.indexWhere((e) => e.id == p.id);
    i >= 0 ? custom[i] = p : custom.add(p);
    _save();
  }

  void remove(String id) {
    custom.removeWhere((p) => p.id == id);
    _save();
  }

  int importMany(Iterable<WorkoutProgram> incoming) {
    var added = 0;
    for (final p in incoming) {
      if (custom.any((e) => e.id == p.id)) continue;
      custom.add(p);
      added++;
    }
    _save();
    return added;
  }
}

// ---------------------------------------------------------------------------
class HistoryStore extends ChangeNotifier {
  final List<WorkoutSession> sessions = [];

  HistoryStore() {
    final raw = prefs.getString('history');
    if (raw != null) {
      sessions.addAll(
        (jsonDecode(raw) as List).map(
          (e) => WorkoutSession.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );
      sessions.sort((a, b) => b.start.compareTo(a.start));
    }
  }

  void _save() {
    prefs.setString(
      'history',
      jsonEncode(sessions.map((s) => s.toJson()).toList()),
    );
    notifyListeners();
  }

  void add(WorkoutSession s) {
    sessions.insert(0, s);
    _save();
  }

  void remove(String id) {
    sessions.removeWhere((s) => s.id == id);
    _save();
  }

  /// Skips a workout that already exists (start within ±2 min and similar duration).
  /// Returns the number added.
  int importMany(Iterable<WorkoutSession> incoming) {
    var added = 0;
    for (final s in incoming) {
      final dup = sessions.any(
        (e) =>
            e.start.difference(s.start).inSeconds.abs() < 120 &&
            (e.durationSec - s.durationSec).abs() < 120,
      );
      if (dup) continue;
      sessions.add(s);
      added++;
    }
    sessions.sort((a, b) => b.start.compareTo(a.start));
    _save();
    return added;
  }

  /// Daily km totals for this week (starting Monday)
  List<double> thisWeekKm() {
    final now = DateTime.now();
    final monday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    final out = List<double>.filled(7, 0);
    for (final s in sessions) {
      final d = s.start.difference(monday).inDays;
      if (!s.start.isBefore(monday) && d < 7) out[d] += s.distanceKm;
    }
    return out;
  }

  double get totalKm => sessions.fold(0.0, (a, s) => a + s.distanceKm);
  double get totalKcal => sessions.fold(0.0, (a, s) => a + s.kcal);
  int get totalSec => sessions.fold(0, (a, s) => a + s.durationSec);

  /// Streak of consecutive workout days
  int get streakDays {
    if (sessions.isEmpty) return 0;
    final days = sessions
        .map((s) => DateTime(s.start.year, s.start.month, s.start.day))
        .toSet();
    var day = DateTime.now();
    day = DateTime(day.year, day.month, day.day);
    if (!days.contains(day)) day = day.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(day)) {
      n++;
      day = day.subtract(const Duration(days: 1));
    }
    return n;
  }

  WorkoutSession? get longestRun => sessions.isEmpty
      ? null
      : sessions.reduce((a, b) => a.distanceKm >= b.distanceKm ? a : b);
}

// ---------------------------------------------------------------------------
class DeviceManager extends ChangeNotifier {
  Treadmill? treadmill;
  HeartRateMonitor? hrm;
  TreadmillData last = const TreadmillData();
  int? strapHr;
  String? error;
  bool busy = false;

  /// True during a workout: tries to reconnect automatically if the connection drops.
  bool keepAlive = false;
  bool reconnecting = false;
  Future<Treadmill> Function()? _lastMake;

  final _dataCtrl = StreamController<TreadmillData>.broadcast();
  Stream<TreadmillData> get data => _dataCtrl.stream;

  StreamSubscription? _dataSub, _connSub, _hrSub;

  bool get connected => treadmill != null;
  int? get heartRate => strapHr ?? last.heartRate;

  Future<void> connectDemo() => _attach(() async {
    DiagnosticsLog.instance.event('BLE', 'Demo mode: simulated treadmill');
    return SimulatedTreadmill();
  });

  Future<void> connectTreadmill(BluetoothDevice d, SettingsStore s) {
    DiagnosticsLog.instance.event(
      'BLE',
      'Connect treadmill name="${d.platformName}" adv="${d.advName}" '
          'id=${d.remoteId}; preferFitShow=${s.preferFitShow} '
          'fitshowMiles=${s.fitshowMiles} appCountdown=${s.appCountdown}',
    );
    return _attach(
      () => connectAnyTreadmill(
        d,
        age: s.age,
        weightKg: s.weightKg,
        fitshowMiles: s.fitshowMiles,
        preferFitShow: s.preferFitShow,
      ),
    );
  }

  Future<bool> _attach(Future<Treadmill> Function() make) async {
    busy = true;
    error = null;
    notifyListeners();
    var ok = false;
    try {
      await disconnectTreadmill();
      final t = await make();
      treadmill = t;
      _lastMake = t.isDemo ? null : make;
      DiagnosticsLog.instance.event('BLE', 'Treadmill connected: ${t.name}');
      _dataSub = t.data.listen((d) {
        last = d;
        _dataCtrl.add(d);
        notifyListeners();
      });
      _connSub = t.connection.listen((connected) {
        DiagnosticsLog.instance.event(
          'BLE',
          'Treadmill connection changed: connected=$connected',
        );
        if (!connected && treadmill == t) {
          _clearTreadmill();
          if (keepAlive && _lastMake != null) {
            _reconnectLoop();
          } else {
            error = l10n.treadmillConnectionLost;
            notifyListeners();
          }
        }
      });
      ok = true;
    } catch (e) {
      DiagnosticsLog.instance.event('BLE', 'Treadmill connection failed: $e');
      error = e.toString().replaceFirst('Exception: ', '');
    }
    busy = false;
    notifyListeners();
    return ok;
  }

  /// If the connection drops during a workout, retries every 5 s for 2 minutes.
  Future<void> _reconnectLoop() async {
    if (reconnecting) return;
    reconnecting = true;
    error = l10n.connectionLostReconnecting;
    DiagnosticsLog.instance.event(
      'BLE',
      'Reconnect loop started (treadmill disconnected during workout)',
    );
    notifyListeners();
    final make = _lastMake!;
    for (var i = 0; i < 24 && keepAlive && treadmill == null; i++) {
      await Future.delayed(const Duration(seconds: 5));
      if (!keepAlive || treadmill != null) break;
      if (await _attach(make)) break;
    }
    reconnecting = false;
    DiagnosticsLog.instance.event(
      'BLE',
      'Reconnect loop finished: ${treadmill == null ? 'failed' : 'connected'}',
    );
    error = treadmill == null ? l10n.couldNotReconnectTreadmill : null;
    notifyListeners();
  }

  void _clearTreadmill() {
    _dataSub?.cancel();
    _connSub?.cancel();
    treadmill = null;
    last = const TreadmillData();
    notifyListeners();
  }

  Future<void> disconnectTreadmill() async {
    final t = treadmill;
    DiagnosticsLog.instance.event(
      'BLE',
      'Disconnect treadmill requested: ${t?.name ?? '(none)'}',
    );
    _clearTreadmill();
    await t?.disconnect();
  }

  Future<void> connectHrm(BluetoothDevice d) async {
    busy = true;
    error = null;
    DiagnosticsLog.instance.event(
      'BLE',
      'Connect heart-rate monitor name="${d.platformName}" '
          'adv="${d.advName}" id=${d.remoteId}',
    );
    notifyListeners();
    try {
      await disconnectHrm();
      final m = await HeartRateMonitor.connect(d);
      hrm = m;
      DiagnosticsLog.instance.event(
        'BLE',
        'Heart-rate monitor connected: ${m.name}',
      );
      _hrSub = m.heartRate.listen((v) {
        strapHr = v > 0 ? v : null;
        notifyListeners();
      });
    } catch (e) {
      DiagnosticsLog.instance.event(
        'BLE',
        'Heart-rate monitor connection failed: $e',
      );
      error = e.toString().replaceFirst('Exception: ', '');
    }
    busy = false;
    notifyListeners();
  }

  Future<void> disconnectHrm() async {
    if (hrm != null) {
      DiagnosticsLog.instance.event(
        'BLE',
        'Disconnect heart-rate monitor: ${hrm!.name}',
      );
    }
    await _hrSub?.cancel();
    await hrm?.disconnect();
    hrm = null;
    strapHr = null;
    notifyListeners();
  }
}

// ---------------------------------------------------------------------------
enum RunState { idle, countdown, starting, running, paused }

const _kActiveWorkout = 'activeWorkout';

class WorkoutController extends ChangeNotifier {
  final DeviceManager dev;
  final SettingsStore settings;
  final HistoryStore history;
  late final AppLifecycleListener _lifecycle;

  WorkoutController(this.dev, this.settings, this.history) {
    // Save immediately when the app goes to the background.
    _lifecycle = AppLifecycleListener(
      onHide: _autosave,
      onPause: _autosave,
      onDetach: _autosave,
    );
  }

  RunState state = RunState.idle;
  int countdown = 0;
  WorkoutProgram? program;
  Goal goal = Goal.none;

  int elapsed = 0;
  double distanceM = 0;
  double kcal = 0;
  double elevationM = 0;
  double steps = 0;
  double maxSpeed = 0;
  double targetSpeed = 0;
  double targetIncline = 0;
  int segmentIndex = -1;
  final List<double> speedSamples = [];
  final List<int> hrSamples = [];
  double _hrSum = 0, _hrWeight = 0;
  int _maxHr = 0;

  /// Auto-paused because the connection dropped
  bool pausedByDisconnect = false;

  /// The treadmill is still stopped after Start/Resume (commands didn't take or it
  /// is waiting to be started with its own button): show a guiding warning.
  bool beltNotMoving = false;

  // If the treadmill stops shortly after start, resend the speed command:
  // many FTMS treadmills ignore speed commands sent during the post-Start countdown.
  DateTime? _kickUntil;
  DateTime? _lastKick;

  Timer? _timer;
  StreamSubscription? _dataSub;
  int? _lastDeviceDist;
  bool _usingDeviceDist = false;
  int? _lastDeviceElapsed;
  DateTime? _lastDataAt;

  // iOS suspends the app in the background (no Bluetooth background mode).
  // On return, the gap is made up from the treadmill's own counters.
  static const _gapThreshold = 15.0; // s

  /// Shorter workouts are not saved to the history.
  static const minSavedSec = 20;

  /// Raising the target by more than this (km/h) in one tap needs a second,
  /// confirming tap. See [isBigSpeedUp].
  static const maxUnconfirmedSpeedUp = 2.0;

  /// The current countdown resumes a paused workout (it doesn't start one).
  bool resuming = false;
  Timer? _resumeTimer;
  double _pendingGap = 0; // suspended time waiting to be made up
  double _lastV = 0, _lastInc = 0; // speed/incline before suspension
  int? _lastDeviceSteps;
  bool _usingDeviceSteps = false;
  DateTime? _startTime;

  // Duration is computed from the wall clock: no drift even if the app sleeps.
  double _accumSec = 0;
  DateTime? _runningSince;
  DateTime? _lastTick;
  int _nextSampleAt = 5;
  int _lastSavedAt = 0;

  double get speed => dev.last.speedKmh ?? 0;

  /// If manual incline is on, use it instead of the treadmill's reported value
  /// (such treadmills don't know the incline and usually report 0).
  double get incline =>
      settings.manualIncline ?? dev.last.inclinePct ?? targetIncline;
  int? get hr => dev.heartRate;
  bool get active => state != RunState.idle;

  double? get paceMinPerKm => speed < 0.5 ? null : 60 / speed;

  int _elapsedNow() {
    final run = _runningSince == null
        ? 0.0
        : DateTime.now().difference(_runningSince!).inMilliseconds / 1000;
    return (_accumSec + run).floor();
  }

  Segment? get currentSegment =>
      (program != null &&
          segmentIndex >= 0 &&
          segmentIndex < program!.segments.length)
      ? program!.segments[segmentIndex]
      : null;

  Segment? get nextSegment =>
      (program != null && segmentIndex + 1 < program!.segments.length)
      ? program!.segments[segmentIndex + 1]
      : null;

  int get segmentRemaining {
    if (program == null || segmentIndex < 0) return 0;
    var end = 0;
    for (var i = 0; i <= segmentIndex; i++) {
      end += program!.segments[i].durationSec;
    }
    return end - elapsed;
  }

  /// 0..1 – progress toward the goal / program (null in a free run)
  double? get progress {
    if (program != null) return (elapsed / program!.totalSec).clamp(0, 1);
    return switch (goal.type) {
      GoalType.none => null,
      GoalType.time => (elapsed / (goal.value * 60)).clamp(0, 1),
      GoalType.distance => (distanceM / 1000 / goal.value).clamp(0, 1),
      GoalType.calories => (kcal / goal.value).clamp(0, 1),
    };
  }

  String get title =>
      program?.name ??
      (goal.type == GoalType.none
          ? l10n.freeRun
          : '${l10n.goal}: ${goal.label}');

  // ---------------- flow ----------------

  Future<void> begin({WorkoutProgram? program, Goal goal = Goal.none}) async {
    if (dev.treadmill == null || active) return;
    this.program = program;
    this.goal = goal;
    _reset();
    WakelockPlus.enable().catchError((_) {});
    if (settings.appCountdown == false) {
      // The treadmill does its own countdown: skip the app's countdown and let
      // the start flow show the starting screen while the belt starts.
      countdown = 0;
      // Open the screen immediately; the belt's real start is awaited inside.
      unawaited(_startRunning());
      return;
    }
    state = RunState.countdown;
    countdown = 3;
    notifyListeners();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (state != RunState.countdown) return;
      countdown--;
      HapticFeedback.mediumImpact();
      if (countdown <= 0) {
        _timer?.cancel();
        await _startRunning();
      }
      notifyListeners();
    });
  }

  void _reset() {
    elapsed = 0;
    distanceM = 0;
    kcal = 0;
    elevationM = 0;
    steps = 0;
    maxSpeed = 0;
    segmentIndex = -1;
    speedSamples.clear();
    hrSamples.clear();
    _hrSum = _hrWeight = 0;
    _maxHr = 0;
    _lastDeviceDist = null;
    _usingDeviceDist = false;
    _lastDeviceElapsed = null;
    _lastDataAt = null;
    _pendingGap = 0;
    _lastV = _lastInc = 0;
    _lastDeviceSteps = null;
    _usingDeviceSteps = false;
    _accumSec = 0;
    _runningSince = null;
    _lastTick = null;
    _nextSampleAt = 5;
    _lastSavedAt = 0;
    pausedByDisconnect = false;
    beltNotMoving = false;
    _kickUntil = null;
    _resumeTimer?.cancel();
    resuming = false;
  }

  Future<void> _startRunning() async {
    final t = dev.treadmill;
    if (t == null) {
      finish();
      return;
    }
    dev.keepAlive = true;

    // A treadmill with a native countdown reports its own real start. Keep the
    // app clock stopped and hold the target speed/incline until then. Treadmills
    // without a reliable start signal keep the previous immediate-start behavior.
    if (!t.supportsStartDetection) {
      _startTime = DateTime.now();
      _runningSince = _startTime;
      _lastTick = _startTime;
      state = RunState.running;
      WorkoutBackground.start(title, l10n.workoutStarted);
      await t.start();
      await _applyInitialTarget(t);
      _armKick();
      _dataSub = dev.data.listen(_onData);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      notifyListeners();
      return;
    }

    state = RunState.starting;
    countdown = 0;
    notifyListeners();
    WorkoutBackground.start(title, l10n.starting);
    try {
      await t.start();
      if (state != RunState.starting) return;
      await t.waitForStart();
      if (state != RunState.starting) return;
    } catch (_) {
      if (state == RunState.starting) finish();
      return;
    }

    final now = DateTime.now();
    _startTime = now;
    _runningSince = now;
    _lastTick = now;
    state = RunState.running;
    await _applyInitialTarget(t);
    if (state != RunState.running) return;
    _armKick();
    _dataSub = dev.data.listen(_onData);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    WorkoutBackground.update(title, l10n.workoutStarted);
    notifyListeners();
  }

  Future<void> _applyInitialTarget(Treadmill t) async {
    if (program != null) {
      _applySegment(0);
    } else {
      targetSpeed = 3.0;
      await t.setSpeed(targetSpeed);
    }
  }

  void _onData(TreadmillData d) {
    final now = DateTime.now();
    final sinceData = _lastDataAt == null
        ? 0.0
        : now.difference(_lastDataAt!).inMilliseconds / 1000;
    _lastDataAt = now;
    // The treadmill may have kept counting while disconnected: count it on reconnect.
    final counting = state == RunState.running || pausedByDisconnect;

    // Back from suspension: make up as much as the treadmill's time counter advanced
    // (if it stopped meanwhile, its counter stopped too, so nothing is overcounted).
    if (state == RunState.running && sinceData > _gapThreshold) {
      final e = d.elapsedS;
      final last = _lastDeviceElapsed;
      final double ran;
      if (e != null && last != null && e >= last) {
        ran = (e - last).toDouble().clamp(0.0, sinceData);
      } else {
        // Treadmill doesn't report time: count the whole gap if still moving, else none.
        ran = (d.speedKmh ?? 0) >= 0.5 ? sinceData : 0;
      }
      _creditGap(ran);
    }
    if (d.elapsedS != null) _lastDeviceElapsed = d.elapsedS;

    final dist = d.totalDistanceM;
    if (dist != null) {
      if (counting && _lastDeviceDist != null) {
        final delta = dist - _lastDeviceDist!;
        // Jumps above 25 km/h are counter resets/corrupt data.
        final maxDelta = 7 * (sinceData < 1 ? 1 : sinceData) + 100;
        if (delta >= 0 && delta <= maxDelta) {
          distanceM += delta;
          elevationM += delta * (incline / 100);
          _usingDeviceDist = true;
        }
      }
      _lastDeviceDist = dist;
    }
    final st = d.steps;
    if (st != null) {
      if (counting && _lastDeviceSteps != null) {
        final delta = st - _lastDeviceSteps!;
        if (delta >= 0 && delta < 1000) {
          steps += delta;
          _usingDeviceSteps = true;
        }
      }
      _lastDeviceSteps = st;
    }
  }

  /// Whether steps come from an estimate rather than the treadmill's counter
  bool get stepsEstimated => !_usingDeviceSteps;

  void _tick() {
    if (state == RunState.paused) {
      notifyListeners();
      return;
    }
    if (state != RunState.running) return;

    // Auto-pause if the treadmill disconnected (stop counting time and distance).
    if (dev.treadmill == null) {
      // If it dropped while suspended, the counters can't be read: count the gap at
      // the last speed (max 1 hour).
      if (_pendingGap > 0) _creditGap(_pendingGap.clamp(0, 3600).toDouble());
      _pauseClock();
      state = RunState.paused;
      pausedByDisconnect = true;
      _autosave();
      HapticFeedback.heavyImpact();
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    var dt = now.difference(_lastTick ?? now).inMilliseconds / 1000;
    _lastTick = now;
    elapsed = _elapsedNow();
    _kickIfStalled(now);
    if (dt > _gapThreshold) {
      // The app was suspended. Don't estimate distance here; _onData makes it up
      // when counters arrive (if it disconnects first, at the last speed above).
      final dataAlreadyBack =
          _lastDataAt != null &&
          now.difference(_lastDataAt!).inMilliseconds / 1000 < dt;
      if (!dataAlreadyBack) _pendingGap = dt;
      dt = 0;
    }

    final v = speed;
    if (dt > 0) {
      _lastV = v;
      _lastInc = incline;
    }
    if (!_usingDeviceDist) {
      distanceM += v / 3.6 * dt;
      elevationM += v / 3.6 * dt * (incline / 100);
    }
    kcal += _kcalPerSec(v, incline) * dt;
    if (!_usingDeviceSteps && v >= 0.5) {
      steps += v / 3.6 * dt / strideLengthM(settings.heightCm, v);
    }
    if (v > maxSpeed) maxSpeed = v;
    final h = hr;
    if (h != null && h > 0) {
      _hrSum += h * dt;
      _hrWeight += dt;
      if (h > _maxHr) _maxHr = h;
    }
    while (elapsed >= _nextSampleAt) {
      speedSamples.add(v);
      hrSamples.add(h ?? 0);
      _nextSampleAt += 5;
    }
    if (elapsed - _lastSavedAt >= 5) {
      _lastSavedAt = elapsed;
      _autosave();
      WorkoutBackground.update(
        title,
        '${fmtDuration(elapsed)} · ${(distanceM / 1000).toStringAsFixed(2)} km · ${kcal.round()} kcal',
      );
    }

    if (program != null) {
      var acc = 0, idx = program!.segments.length;
      for (var i = 0; i < program!.segments.length; i++) {
        acc += program!.segments[i].durationSec;
        if (elapsed < acc) {
          idx = i;
          break;
        }
      }
      if (idx >= program!.segments.length) {
        finish();
        return;
      }
      if (idx != segmentIndex) _applySegment(idx);
    } else {
      final done = switch (goal.type) {
        GoalType.none => false,
        GoalType.time => elapsed >= goal.value * 60,
        GoalType.distance => distanceM >= goal.value * 1000,
        GoalType.calories => kcal >= goal.value,
      };
      if (done) {
        finish();
        return;
      }
    }
    notifyListeners();
  }

  void _pauseClock() {
    if (_runningSince != null) {
      _accumSec +=
          DateTime.now().difference(_runningSince!).inMilliseconds / 1000;
      _runningSince = null;
    }
    elapsed = _accumSec.floor();
  }

  void _resumeClock() {
    _runningSince = DateTime.now();
    _lastTick = _runningSince;
  }

  /// Add [sec] suspended seconds using the pre-suspension speed and incline.
  void _creditGap(double sec) {
    _pendingGap = 0;
    if (sec <= 0 || _lastV < 0.5) return;
    if (!_usingDeviceDist) {
      distanceM += _lastV / 3.6 * sec;
      elevationM += _lastV / 3.6 * sec * (_lastInc / 100);
    }
    kcal += _kcalPerSec(_lastV, _lastInc) * sec;
    if (!_usingDeviceSteps) {
      steps += _lastV / 3.6 * sec / strideLengthM(settings.heightCm, _lastV);
    }
  }

  /// ACSM metabolic equations – calories based on your weight
  double _kcalPerSec(double kmh, double inclinePct) {
    if (kmh < 0.5) return 0;
    final v = kmh * 1000 / 60; // m/min
    final g = inclinePct / 100;
    final vo2 = kmh < 8
        ? 0.1 * v + 1.8 * v * g + 3.5
        : 0.2 * v + 0.9 * v * g + 3.5;
    return vo2 * settings.weightKg / 1000 * 5 / 60;
  }

  void _applySegment(int i) {
    segmentIndex = i;
    final s = program!.segments[i];
    HapticFeedback.heavyImpact();
    if (i > 0) _armKick();
    setSpeed(s.speed);
    setIncline(s.incline);
  }

  void _armKick({DateTime? at}) {
    final now = at ?? DateTime.now();
    _kickUntil = now.add(const Duration(seconds: 20));
    _lastKick = now;
    beltNotMoving = false;
  }

  /// For tests: open the speed/incline resend window at [at] and step it.
  @visibleForTesting
  void debugArmKick(DateTime at) => _armKick(at: at);
  @visibleForTesting
  void debugKick(DateTime now) => _kickIfStalled(now);

  /// If the treadmill hasn't reached the target speed (and incline) within 20 s
  /// of Start/Resume/segment change, resends the command every 3 s. Many treadmills
  /// ignore commands during their own countdown and start at minimum speed.
  /// Stops once the target is reached, so it won't fight later console
  /// adjustments. Shows a warning if the treadmill is still stopped after 20 s.
  void _kickIfStalled(DateTime now) {
    final t = dev.treadmill;
    if (speed >= 0.5) beltNotMoving = false;
    final until = _kickUntil;
    if (until == null || t == null || targetSpeed <= 0) return;

    final reportedIncline = dev.last.inclinePct;
    final speedOk = (speed - targetSpeed).abs() <= 0.3;
    final inclineOk =
        !t.supportsIncline ||
        reportedIncline == null ||
        (reportedIncline - targetIncline).abs() <= 0.5;
    if (speedOk && inclineOk) {
      _kickUntil = null;
      return;
    }
    if (now.isBefore(until)) {
      if (t.controllable && now.difference(_lastKick ?? now).inSeconds >= 3) {
        _lastKick = now;
        if (!speedOk) t.setSpeed(targetSpeed);
        if (!inclineOk) t.setIncline(targetIncline);
      }
    } else {
      if (speed < 0.5) beltNotMoving = true;
      _kickUntil = null;
    }
  }

  /// [v] limited to what the treadmill can do and the safety speed limit.
  double allowedSpeed(double v) {
    final t = dev.treadmill;
    final max = t == null || settings.speedLimit < t.maxSpeed
        ? settings.speedLimit
        : t.maxSpeed;
    final min = t == null || t.minSpeed > max ? 0.0 : t.minSpeed;
    return double.parse(v.clamp(min, max).toStringAsFixed(1));
  }

  /// Whether going to [v] speeds the belt up so much that a mistaken tap could
  /// throw the runner off balance. Slowing down is never held back.
  bool isBigSpeedUp(double v) =>
      allowedSpeed(v) - targetSpeed > maxUnconfirmedSpeedUp;

  /// While paused (or counting down to resume) only the target changes: the
  /// treadmill gets it when the workout resumes.
  Future<void> setSpeed(double v) async {
    final t = dev.treadmill;
    if (t == null) return;
    targetSpeed = allowedSpeed(v);
    notifyListeners();
    if (state == RunState.paused || resuming) return;
    await t.setSpeed(targetSpeed);
  }

  Future<void> setIncline(double v) async {
    final t = dev.treadmill;
    if (t == null) return;
    targetIncline = double.parse(
      v.clamp(t.minIncline, t.maxIncline).toStringAsFixed(1),
    );
    notifyListeners();
    await t.setIncline(targetIncline);
  }

  void nudgeSpeed(int dir) => setSpeed(targetSpeed + dir * settings.speedStep);
  void nudgeIncline(int dir) => setIncline(targetIncline + dir);

  /// Pause / resume. Can't resume if the treadmill isn't connected (returns false).
  /// Resuming counts down like the start does, unless the app's countdown is
  /// turned off; calling this again during the countdown goes back to paused.
  Future<bool> togglePause() async {
    final t = dev.treadmill;
    if (state == RunState.running) {
      _pauseClock();
      state = RunState.paused;
      _autosave();
      notifyListeners();
      await t?.pause();
      return true;
    }
    if (resuming) {
      _backToPaused();
      return true;
    }
    if (state == RunState.paused) {
      if (t == null) return false;
      if (settings.appCountdown == false) {
        await _resumeRunning(t);
        return true;
      }
      resuming = true;
      state = RunState.countdown;
      countdown = 3;
      notifyListeners();
      _resumeTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final t = dev.treadmill;
        if (t == null) {
          // The connection dropped during the countdown: stay paused.
          pausedByDisconnect = true;
          _backToPaused();
          return;
        }
        countdown--;
        HapticFeedback.mediumImpact();
        if (countdown > 0) {
          notifyListeners();
          return;
        }
        _resumeTimer?.cancel();
        resuming = false;
        unawaited(_resumeRunning(t));
      });
      return true;
    }
    return false;
  }

  void _backToPaused() {
    _resumeTimer?.cancel();
    resuming = false;
    state = RunState.paused;
    notifyListeners();
  }

  Future<void> _resumeRunning(Treadmill t) async {
    pausedByDisconnect = false;
    state = RunState.running;
    _resumeClock();
    _armKick();
    notifyListeners();
    await t.start();
    // Paused or finished meanwhile: don't get the belt moving again.
    if (state != RunState.running) return;
    await t.setSpeed(targetSpeed);
    if (targetIncline != 0) await t.setIncline(targetIncline);
  }

  WorkoutSession? _snapshot() {
    if (_startTime == null) return null;
    return WorkoutSession(
      id: _startTime!.microsecondsSinceEpoch.toString(),
      start: _startTime!,
      title: title,
      durationSec: elapsed,
      distanceKm: distanceM / 1000,
      kcal: kcal,
      maxSpeed: maxSpeed,
      avgHr: _hrWeight > 0 ? (_hrSum / _hrWeight).round() : null,
      maxHr: _maxHr > 0 ? _maxHr : null,
      elevationM: elevationM,
      steps: steps.round(),
      stepsEstimated: stepsEstimated,
      speedSamples: List.of(speedSamples),
      hrSamples: List.of(hrSamples),
    );
  }

  /// Writes the ongoing workout to the phone so it survives the app being killed.
  void _autosave() {
    if (state != RunState.running && state != RunState.paused) return;
    if (state == RunState.running) elapsed = _elapsedNow();
    final s = _snapshot();
    if (s == null || s.durationSec < 1) return;
    prefs.setString(_kActiveWorkout, jsonEncode(s.toJson()));
  }

  void _clearAutosave() => prefs.remove(_kActiveWorkout);

  /// Finishes, saves and returns the session (doesn't save if too short).
  WorkoutSession? finish() {
    if (state == RunState.idle) return null;
    if (state == RunState.running) _pauseClock();
    _timer?.cancel();
    _resumeTimer?.cancel();
    resuming = false;
    _dataSub?.cancel();
    dev.keepAlive = false;
    dev.treadmill?.stop();
    WakelockPlus.disable().catchError((_) {});
    WorkoutBackground.stop();
    WorkoutSession? s;
    if (elapsed >= minSavedSec) {
      s = _snapshot();
      if (s != null) history.add(s);
    }
    _clearAutosave();
    lastFinished = s;
    state = RunState.idle;
    targetSpeed = 0;
    targetIncline = 0;
    pausedByDisconnect = false;
    notifyListeners();
    return s;
  }

  WorkoutSession? lastFinished;

  // ---------------- recovery ----------------

  /// Workout left unfinished in the previous run (the app was closed).
  WorkoutSession? get recoverable {
    if (active) return null;
    final raw = prefs.getString(_kActiveWorkout);
    if (raw == null) return null;
    try {
      final s = WorkoutSession.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      return s.durationSec >= minSavedSec ? s : null;
    } catch (_) {
      return null;
    }
  }

  void resolveRecovery({required bool save}) {
    final s = recoverable;
    if (save && s != null) history.importMany([s]);
    _clearAutosave();
    notifyListeners();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    _resumeTimer?.cancel();
    _dataSub?.cancel();
    super.dispose();
  }
}
