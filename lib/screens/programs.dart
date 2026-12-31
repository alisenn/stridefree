// Programs: preset workouts + unlimited custom program editor.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../state.dart';
import '../widgets.dart';
import 'workout.dart';

class ProgramsScreen extends StatelessWidget {
  const ProgramsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ProgramStore>();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.programs)),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(l10n.newProgram),
        onPressed: () => _openEditor(context, null),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        children: [
          if (store.custom.isNotEmpty) ...[
            _Header(l10n.myPrograms),
            for (final p in store.custom) _ProgramCard(p),
          ],
          _Header(l10n.builtPrograms),
          for (final p in builtInPrograms) _ProgramCard(p),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _ProgramCard extends StatelessWidget {
  final WorkoutProgram p;
  const _ProgramCard(this.p);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showDetail(context, p),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    l10n.programDurationKm(
                      (p.totalSec / 60).round(),
                      p.estimatedKm.localized(1),
                    ),
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              if (p.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  p.description,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 12),
              ProgramChart(program: p, height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

void _showDetail(BuildContext context, WorkoutProgram p) {
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final cs = Theme.of(c).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(p.name, style: Theme.of(c).textTheme.headlineSmall),
              if (p.description.isNotEmpty)
                Text(
                  p.description,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              const SizedBox(height: 16),
              ProgramChart(program: p, height: 90),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.timer, size: 16),
                    label: Text(
                      l10n.durationMinutes((p.totalSec / 60).round()),
                    ),
                  ),
                  Chip(
                    avatar: const Icon(Icons.straighten, size: 16),
                    label: Text('~${p.estimatedKm.localized(1)} km'),
                  ),
                  Chip(
                    avatar: const Icon(Icons.bolt, size: 16),
                    label: Text(l10n.maxSpeedValue(p.maxSpeed.localized(1))),
                  ),
                  Chip(
                    avatar: const Icon(Icons.view_week, size: 16),
                    label: Text(l10n.segmentsCount(p.segments.length)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow_rounded),
                label: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.startProgram),
                ),
                onPressed: () {
                  Navigator.pop(c);
                  startWorkout(context, program: p);
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(p.builtIn ? Icons.copy : Icons.edit),
                      label: Text(p.builtIn ? l10n.copyEdit : l10n.edit),
                      onPressed: () {
                        Navigator.pop(c);
                        _openEditor(context, p);
                      },
                    ),
                  ),
                  if (!p.builtIn) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: l10n.delete,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final store = context.read<ProgramStore>();
                        final ok = await _confirm(
                          c,
                          title: l10n.deleteProgram,
                          body: p.name,
                          action: l10n.delete,
                        );
                        if (!ok) return;
                        store.remove(p.id);
                        if (c.mounted) Navigator.pop(c);
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void _openEditor(BuildContext context, WorkoutProgram? source) {
  final WorkoutProgram draft;
  if (source == null) {
    draft = WorkoutProgram(
      id: 'c_${DateTime.now().microsecondsSinceEpoch}',
      name: l10n.newProgram,
      segments: [
        Segment(durationSec: 300, speed: 5.0),
        Segment(durationSec: 600, speed: 8.0),
        Segment(durationSec: 300, speed: 5.0),
      ],
    );
  } else {
    draft = WorkoutProgram(
      id: source.builtIn
          ? 'c_${DateTime.now().microsecondsSinceEpoch}'
          : source.id,
      name: source.builtIn ? l10n.copySuffix(source.name) : source.name,
      description: source.description,
      segments: source.segments.map((s) => s.copy()).toList(),
    );
  }
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ProgramEditor(draft: draft)),
  );
}

class ProgramEditor extends StatefulWidget {
  final WorkoutProgram draft;
  const ProgramEditor({super.key, required this.draft});

  @override
  State<ProgramEditor> createState() => _ProgramEditorState();
}

class _ProgramEditorState extends State<ProgramEditor> {
  late final TextEditingController name = TextEditingController(
    text: widget.draft.name,
  );
  late final TextEditingController desc = TextEditingController(
    text: widget.draft.description,
  );
  WorkoutProgram get p => widget.draft;

  /// The segment whose controls are open; the others are one-line summaries.
  Segment? _open;

  late final String _original = _contents();
  bool get _dirty => _contents() != _original;

  String _contents() => jsonEncode([
    name.text,
    desc.text,
    for (final s in p.segments) s.toJson(),
  ]);

  @override
  void initState() {
    super.initState();
    _original; // remember the starting point before anything is edited
    name.addListener(_onText);
    desc.addListener(_onText);
  }

  void _onText() => setState(() {});

  @override
  void dispose() {
    name.dispose();
    desc.dispose();
    super.dispose();
  }

  Future<void> _confirmDiscard() async {
    final ok = await _confirm(
      context,
      title: l10n.discardChanges,
      body: l10n.discardChangesBody,
      action: l10n.discard,
    );
    if (ok && mounted) Navigator.pop(context);
  }

  void _removeSegment(int i) {
    final removed = p.segments[i];
    setState(() => p.segments.removeAt(i));
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text(l10n.segmentDeleted),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () {
              if (!mounted) return;
              setState(
                () => p.segments.insert(i.clamp(0, p.segments.length), removed),
              );
            },
          ),
        ),
      );
  }

  void _save() {
    p.name = name.text.trim().isEmpty ? l10n.myProgram : name.text.trim();
    p.description = desc.text.trim();
    context.read<ProgramStore>().upsert(p);
    Navigator.pop(context);
  }

  void _addIntervals() async {
    final res = await showDialog<(int, int, double, int, double)>(
      context: context,
      builder: (_) => const _IntervalDialog(),
    );
    if (res == null) return;
    final (reps, fastSec, fast, slowSec, slow) = res;
    setState(() {
      for (var i = 0; i < reps; i++) {
        p.segments.add(Segment(durationSec: fastSec, speed: fast));
        p.segments.add(Segment(durationSec: slowSec, speed: slow));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: _editor(cs),
    );
  }

  Widget _editor(ColorScheme cs) {
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.editProgram),
        actions: [TextButton(onPressed: _save, child: Text(l10n.save))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          TextField(
            controller: name,
            decoration: InputDecoration(labelText: l10n.name),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: desc,
            decoration: InputDecoration(labelText: l10n.description),
          ),
          const SizedBox(height: 16),
          ProgramChart(program: p, height: 70),
          const SizedBox(height: 4),
          Text(
            l10n.programTotal(
              fmtDuration(p.totalSec),
              p.estimatedKm.localized(2),
            ),
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < p.segments.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      title: Text(
                        l10n.segmentSummary(
                          i + 1,
                          fmtDuration(p.segments[i].durationSec),
                          p.segments[i].speed.localized(1),
                          p.segments[i].incline.round(),
                        ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Icon(
                        _open == p.segments[i]
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                      onTap: () => setState(
                        () => _open = _open == p.segments[i]
                            ? null
                            : p.segments[i],
                      ),
                    ),
                    if (_open == p.segments[i]) ...[
                      Row(
                        children: [
                          const Spacer(),
                          IconButton(
                            tooltip: l10n.duplicate,
                            icon: const Icon(Icons.copy, size: 20),
                            onPressed: () => setState(
                              () => p.segments.insert(
                                i + 1,
                                p.segments[i].copy(),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.delete,
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: p.segments.length > 1
                                ? () => _removeSegment(i)
                                : null,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          AdjustControl(
                            compact: true,
                            label: l10n.timeLabel,
                            value: fmtDuration(p.segments[i].durationSec),
                            onMinus: () => setState(() {
                              final s = p.segments[i];
                              s.durationSec =
                                  (s.durationSec -
                                          (s.durationSec > 120 ? 60 : 15))
                                      .clamp(15, 7200);
                            }),
                            onPlus: () => setState(() {
                              final s = p.segments[i];
                              s.durationSec =
                                  (s.durationSec +
                                          (s.durationSec >= 120 ? 60 : 15))
                                      .clamp(15, 7200);
                            }),
                          ),
                          AdjustControl(
                            compact: true,
                            name: l10n.speedMetric,
                            label: l10n.kmhUnit,
                            value: p.segments[i].speed.localized(1),
                            onMinus: () => setState(
                              () => p.segments[i].speed =
                                  (p.segments[i].speed - 0.5).clamp(1.0, 20.0),
                            ),
                            onPlus: () => setState(
                              () => p.segments[i].speed =
                                  (p.segments[i].speed + 0.5).clamp(1.0, 20.0),
                            ),
                          ),
                          AdjustControl(
                            compact: true,
                            label: l10n.inclineShort,
                            value: p.segments[i].incline.localized(0),
                            onMinus: () => setState(
                              () => p.segments[i].incline =
                                  (p.segments[i].incline - 1).clamp(0.0, 15.0),
                            ),
                            onPlus: () => setState(
                              () => p.segments[i].incline =
                                  (p.segments[i].incline + 1).clamp(0.0, 15.0),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(l10n.addSegment),
                  onPressed: () => setState(() {
                    _open = p.segments.isEmpty
                        ? Segment(durationSec: 300, speed: 5)
                        : p.segments.last.copy();
                    p.segments.add(_open!);
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.repeat),
                  label: Text(l10n.addIntervals),
                  onPressed: _addIntervals,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IntervalDialog extends StatefulWidget {
  const _IntervalDialog();
  @override
  State<_IntervalDialog> createState() => _IntervalDialogState();
}

class _IntervalDialogState extends State<_IntervalDialog> {
  int reps = 6, fastSec = 60, slowSec = 90;
  double fast = 10, slow = 5;

  @override
  Widget build(BuildContext context) {
    Widget row(String l, Widget w) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(l)),
          w,
        ],
      ),
    );
    return AlertDialog(
      title: Text(l10n.addIntervalBlock),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(
            l10n.repeats,
            AdjustControl(
              name: l10n.repeats,
              compact: true,
              label: l10n.repsUnit,
              value: '$reps',
              onMinus: () => setState(() => reps = (reps - 1).clamp(1, 30)),
              onPlus: () => setState(() => reps = (reps + 1).clamp(1, 30)),
            ),
          ),
          row(
            l10n.fast,
            AdjustControl(
              name: l10n.fast,
              compact: true,
              label: l10n.kmhUnit,
              value: fast.localized(1),
              onMinus: () =>
                  setState(() => fast = (fast - 0.5).clamp(1.0, 20.0)),
              onPlus: () =>
                  setState(() => fast = (fast + 0.5).clamp(1.0, 20.0)),
            ),
          ),
          row(
            l10n.fastTime,
            AdjustControl(
              name: l10n.fastTime,
              compact: true,
              label: l10n.secondsUnit,
              value: '$fastSec',
              onMinus: () =>
                  setState(() => fastSec = (fastSec - 15).clamp(15, 600)),
              onPlus: () =>
                  setState(() => fastSec = (fastSec + 15).clamp(15, 600)),
            ),
          ),
          row(
            l10n.slow,
            AdjustControl(
              name: l10n.slow,
              compact: true,
              label: l10n.kmhUnit,
              value: slow.localized(1),
              onMinus: () =>
                  setState(() => slow = (slow - 0.5).clamp(1.0, 20.0)),
              onPlus: () =>
                  setState(() => slow = (slow + 0.5).clamp(1.0, 20.0)),
            ),
          ),
          row(
            l10n.slowTime,
            AdjustControl(
              name: l10n.slowTime,
              compact: true,
              label: l10n.secondsUnit,
              value: '$slowSec',
              onMinus: () =>
                  setState(() => slowSec = (slowSec - 15).clamp(15, 600)),
              onPlus: () =>
                  setState(() => slowSec = (slowSec + 15).clamp(15, 600)),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, (reps, fastSec, fast, slowSec, slow)),
          child: Text(l10n.add),
        ),
      ],
    );
  }
}
