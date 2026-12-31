// Active workout screen.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../state.dart';
import '../widgets.dart';
import 'history.dart';

Future<void> startWorkout(
  BuildContext context, {
  WorkoutProgram? program,
  Goal goal = Goal.none,
}) async {
  final wc = context.read<WorkoutController>();
  if (!context.read<DeviceManager>().connected) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.connectTreadmillFirstTurnDemo)));
    return;
  }
  // A workout is already running (e.g. minimized): go back to it.
  if (wc.active) return openWorkoutScreen(context);
  await wc.begin(program: program, goal: goal);
  if (!context.mounted) return;
  await openWorkoutScreen(context);
}

/// Shows the screen of the running workout (also used by the mini bar).
Future<void> openWorkoutScreen(BuildContext context) async {
  if (WorkoutScreen.isOpen.value) return;
  WorkoutScreen.isOpen.value = true;
  try {
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const WorkoutScreen(),
      ),
    );
  } finally {
    // Minimized, or replaced by the summary when the workout ended.
    WorkoutScreen.isOpen.value = false;
  }
}

/// Quick speed buttons. A big jump up has to be confirmed first, because a
/// mistaken tap would speed the belt up under the runner; everything else
/// (above all slowing down) applies immediately.
void _pickSpeed(BuildContext context, WorkoutController wc, double v) {
  final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
  if (!wc.isBigSpeedUp(v)) {
    wc.setSpeed(v);
    return;
  }
  // A snack bar sits above the bottom bar, so slowing down, pausing and
  // finishing stay reachable. Ignoring it changes nothing.
  final state = wc.state;
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
      persist: false,
      content: Text(l10n.speedUpQuestion(wc.allowedSpeed(v).toString())),
      action: SnackBarAction(
        label: l10n.speedUpConfirm,
        // Paused or finished meanwhile: the question no longer applies.
        onPressed: () {
          if (wc.state == state) wc.setSpeed(v);
        },
      ),
    ),
  );
}

class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({super.key});

  /// True while the workout screen is on screen. When it is minimized the
  /// workout keeps running and the app shows a mini bar instead.
  static final isOpen = ValueNotifier<bool>(false);

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  bool _leaving = false;

  Future<void> _confirmStop(BuildContext context) async {
    final wc = context.read<WorkoutController>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l10n.finishWorkout),
        // Follows the clock: the workout keeps running behind the dialog.
        content: Consumer<WorkoutController>(
          builder: (_, wc, _) => Text(
            wc.elapsed < WorkoutController.minSavedSec
                ? l10n.finishWorkoutTooShort(WorkoutController.minSavedSec)
                : l10n.finishWorkoutBody,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l10n.keepGoing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(l10n.finish),
          ),
        ],
      ),
    );
    if (ok == true) wc.finish();
  }

  @override
  Widget build(BuildContext context) {
    final wc = context.watch<WorkoutController>();
    final dev = context.watch<DeviceManager>();
    final settings = context.watch<SettingsStore>();
    final cs = Theme.of(context).colorScheme;

    // Go to the summary when the workout ends
    if (wc.state == RunState.idle) {
      if (_leaving) return const Scaffold();
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        // An open speed-up question must not reach the next workout.
        ScaffoldMessenger.of(context).clearSnackBars();
        final s = wc.lastFinished;
        if (s != null) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => SessionDetailScreen(session: s, isSummary: true),
            ),
          );
        } else {
          Navigator.of(context).maybePop();
        }
      });
      return const Scaffold();
    }

    if (wc.state == RunState.countdown) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(wc.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Text(
                '${wc.countdown}',
                style: TextStyle(
                  fontSize: 160,
                  fontWeight: FontWeight.w900,
                  color: cs.primary,
                ),
              ),
              TextButton(
                // Cancelling a resume keeps the workout, still paused.
                onPressed: wc.resuming ? wc.togglePause : wc.finish,
                child: Text(l10n.cancel),
              ),
            ],
          ),
        ),
      );
    }

    if (wc.state == RunState.starting) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(wc.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 24),
              const CircularProgressIndicator(),
              const SizedBox(height: 24),
              Text(
                l10n.starting,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  color: cs.primary,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: wc.finish, child: Text(l10n.cancel)),
            ],
          ),
        ),
      );
    }

    final hr = wc.hr;
    final zone = settings.hrZone(hr);
    final paused = wc.state == RunState.paused;
    final seg = wc.currentSegment;
    final next = wc.nextSegment;
    final remainingTotal = wc.program != null
        ? wc.program!.totalSec - wc.elapsed
        : (wc.goal.type == GoalType.time
              ? (wc.goal.value * 60).round() - wc.elapsed
              : null);

    // Back (gesture or button) minimizes; the workout keeps running.
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: Text(wc.title),
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down),
            tooltip: l10n.minimize,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth > 700;
              final metrics = _Metrics(wc: wc, hr: hr, zone: zone);
              final controls = _Controls(wc: wc);
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // ---- progress ----
                  if (wc.program != null) ...[
                    ProgramChart(
                      program: wc.program!,
                      elapsedSec: wc.elapsed,
                      height: 56,
                    ),
                    const SizedBox(height: 8),
                    if (seg != null)
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        children: [
                          Text(
                            l10n.segmentProgress(
                              wc.segmentIndex + 1,
                              wc.program!.segments.length,
                            ),
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                          Text(
                            next != null
                                ? l10n.nextSegment(
                                    wc
                                        .allowedSpeed(next.speed)
                                        .toStringAsFixed(1),
                                    next.incline.round(),
                                    fmtDuration(wc.segmentRemaining),
                                  )
                                : l10n.lastSegment(
                                    fmtDuration(wc.segmentRemaining),
                                  ),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: wc.segmentRemaining <= 5
                                  ? cs.tertiary
                                  : cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                  ] else if (wc.progress != null) ...[
                    LinearProgressIndicator(
                      value: wc.progress,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.goalProgress(
                        wc.goal.label,
                        (wc.progress! * 100).round(),
                      ),
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 12),

                  if (wc.pausedByDisconnect || dev.reconnecting)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            dev.reconnecting
                                ? Icons.bluetooth_searching
                                : Icons.bluetooth_disabled,
                            color: cs.onErrorContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              dev.reconnecting
                                  ? l10n.treadmillConnectionLostWorkoutPaused
                                  : dev.connected
                                  ? l10n.connectionRestoredHelp
                                  : l10n.reconnectFailedHelp,
                              style: TextStyle(color: cs.onErrorContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!wc.pausedByDisconnect &&
                      dev.treadmill != null &&
                      (!dev.treadmill!.controllable || wc.beltNotMoving))
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.tertiaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            color: cs.onTertiaryContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              !dev.treadmill!.controllable
                                  ? l10n.treadmillNoCommandsHelp
                                  : l10n.beltNotMovingHelp,
                              style: TextStyle(color: cs.onTertiaryContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  // ---- large gauges ----
                  Row(
                    children: [
                      Expanded(
                        child: _Hero(
                          label: paused ? l10n.paused : l10n.timeHero,
                          value: fmtDuration(wc.elapsed),
                          sub: remainingTotal != null
                              ? l10n.timeLeft(
                                  fmtDuration(remainingTotal.clamp(0, 99999)),
                                )
                              : null,
                          color: paused ? cs.tertiary : null,
                        ),
                      ),
                      Expanded(
                        child: _Hero(
                          label: l10n.speedHero,
                          value: wc.speed.toStringAsFixed(1),
                          sub: l10n.speedTarget(
                            wc.targetSpeed.toStringAsFixed(1),
                          ),
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: metrics),
                        const SizedBox(width: 16),
                        Expanded(child: controls),
                      ],
                    )
                  else ...[
                    metrics,
                    const SizedBox(height: 16),
                    controls,
                  ],
                ],
              );
            },
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            // The speed stays next to Pause and Finish, so it never has to be
            // scrolled to while running.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AdjustControl(
                  label: l10n.speedMetric,
                  value: wc.targetSpeed.toStringAsFixed(1),
                  onMinus: () => wc.nudgeSpeed(-1),
                  onPlus: () => wc.nudgeSpeed(1),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 60,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: paused
                                ? cs.primary
                                : cs.secondaryContainer,
                            foregroundColor: paused
                                ? cs.onPrimary
                                : cs.onSecondaryContainer,
                          ),
                          icon: Icon(
                            paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            size: 30,
                          ),
                          label: Text(
                            paused ? l10n.resume : l10n.pause,
                            style: const TextStyle(fontSize: 18),
                          ),
                          onPressed: () async {
                            final ok = await wc.togglePause();
                            if (!ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(l10n.treadmillNotConnectedHelp),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      height: 60,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: cs.errorContainer,
                          foregroundColor: cs.onErrorContainer,
                        ),
                        icon: const Icon(Icons.stop_rounded, size: 30),
                        label: Text(
                          l10n.finish,
                          style: const TextStyle(fontSize: 18),
                        ),
                        onPressed: () => _confirmStop(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final String label, value;
  final String? sub;
  final Color? color;
  const _Hero({required this.label, required this.value, this.sub, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            letterSpacing: 1.5,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: color ?? cs.onSurfaceVariant,
          ),
        ),
        FittedBox(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 64,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (sub != null)
          Text(sub!, style: TextStyle(color: cs.onSurfaceVariant)),
      ],
    );
  }
}

class _Metrics extends StatelessWidget {
  final WorkoutController wc;
  final int? hr;
  final int zone;
  const _Metrics({required this.wc, required this.hr, required this.zone});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final details = settings.workoutDetails;
    final tiles = [
      MetricTile(
        label: l10n.distance,
        value: (wc.distanceM / 1000).toStringAsFixed(2),
        unit: 'km',
        icon: Icons.straighten,
      ),
      MetricTile(
        label: l10n.calories,
        value: wc.kcal.toStringAsFixed(0),
        unit: 'kcal',
        icon: Icons.local_fire_department,
      ),
      // The heart icon already says what it is; the zone name alone stays
      // readable in a narrow tile.
      MetricTile(
        label: zone > 0 ? zoneNames[zone] : l10n.heartRate,
        value: hr?.toString() ?? '--',
        unit: 'bpm',
        icon: Icons.favorite,
        color: zone > 0 ? zoneColors[zone] : null,
      ),
      if (details) ...[
        MetricTile(
          label: l10n.steps,
          value: fmtSteps(wc.steps.round(), estimated: wc.stepsEstimated),
          icon: Icons.directions_walk,
        ),
        MetricTile(
          label: l10n.pace,
          value: fmtPace(wc.paceMinPerKm),
          unit: '/km',
          icon: Icons.speed,
        ),
        MetricTile(
          label: l10n.elevation,
          value: wc.elevationM.toStringAsFixed(0),
          unit: 'm',
          icon: Icons.landscape,
        ),
      ],
    ];
    return Column(
      children: [
        GridView(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            mainAxisExtent: 80,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: tiles,
        ),
        TextButton.icon(
          icon: Icon(details ? Icons.expand_less : Icons.expand_more),
          label: Text(details ? l10n.fewerDetails : l10n.moreDetails),
          onPressed: () => settings.setWorkoutDetails(!details),
        ),
      ],
    );
  }
}

/// One-tap values: speeds, and inclines when the details are open. Fine
/// adjustment of the speed is in the bottom bar.
class _Controls extends StatelessWidget {
  final WorkoutController wc;
  const _Controls({required this.wc});

  @override
  Widget build(BuildContext context) {
    final t = wc.dev.treadmill;
    final s = context.watch<SettingsStore>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final s in [3.0, 5.0, 6.5, 8.0, 10.0, 12.0])
              // Speeds the limit or the treadmill doesn't allow are left out.
              if (wc.allowedSpeed(s) == s)
                _QuickButton(
                  label: s.toStringAsFixed(s % 1 == 0 ? 0 : 1),
                  semanticLabel: '${s.toStringAsFixed(1)} ${l10n.kmhUnit}',
                  onPressed: () => _pickSpeed(context, wc, s),
                ),
          ],
        ),
        if (s.manualInclineEnabled) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              secondary: const Icon(Icons.terrain),
              title: Text(
                l10n.inclineRisersFitted(s.manualInclinePct.toStringAsFixed(1)),
              ),
              subtitle: Text(l10n.inclineCaloriesNote),
              value: s.manualInclineActive,
              onChanged: (v) => s.setManualIncline(active: v),
            ),
          ),
        ] else if (t?.supportsIncline ?? false) ...[
          const SizedBox(height: 12),
          AdjustControl(
            label: l10n.inclinePercentLabel,
            value: wc.targetIncline.toStringAsFixed(0),
            onMinus: () => wc.nudgeIncline(-1),
            onPlus: () => wc.nudgeIncline(1),
          ),
          if (s.workoutDetails) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final i in [0.0, 3.0, 6.0, 9.0, 12.0])
                  _QuickButton(
                    label: l10n.percentValue(i.toStringAsFixed(0)),
                    onPressed: () => wc.setIncline(i),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

/// A preset button big enough (48 x 48) to hit while running.
class _QuickButton extends StatelessWidget {
  final String label;
  final String? semanticLabel;
  final VoidCallback onPressed;
  const _QuickButton({
    required this.label,
    this.semanticLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    onPressed: onPressed,
    child: Text(label, semanticsLabel: semanticLabel),
  );
}

/// Slim bar shown above the bottom navigation while a workout runs but its
/// screen is minimized. Tap it to go back; pause/resume is always one tap away.
class ActiveWorkoutBar extends StatelessWidget {
  const ActiveWorkoutBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: WorkoutScreen.isOpen,
      builder: (context, open, _) {
        final wc = context.watch<WorkoutController>();
        if (open || !wc.active) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final paused = wc.state == RunState.paused;
        final status = switch (wc.state) {
          RunState.countdown => '${wc.countdown}',
          RunState.starting => l10n.starting,
          RunState.paused => '${fmtDuration(wc.elapsed)} · ${l10n.paused}',
          _ =>
            '${fmtDuration(wc.elapsed)} · '
                '${wc.speed.toStringAsFixed(1)} ${l10n.kmhUnit} · '
                '${(wc.distanceM / 1000).toStringAsFixed(2)} km',
        };
        return Material(
          color: cs.primaryContainer,
          child: InkWell(
            onTap: () => openWorkoutScreen(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(
                children: [
                  Icon(Icons.directions_run, color: cs.onPrimaryContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          wc.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onPrimaryContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (wc.state == RunState.running || paused || wc.resuming)
                    IconButton(
                      tooltip: paused ? l10n.resume : l10n.pause,
                      color: cs.onPrimaryContainer,
                      icon: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      ),
                      onPressed: () async {
                        final ok = await wc.togglePause();
                        if (!ok && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(l10n.treadmillNotConnectedHelp),
                            ),
                          );
                        }
                      },
                    ),
                  IconButton(
                    tooltip: l10n.backToWorkout,
                    color: cs.onPrimaryContainer,
                    icon: const Icon(Icons.keyboard_arrow_up),
                    onPressed: () => openWorkoutScreen(context),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
