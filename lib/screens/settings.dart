// Profile and settings.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../state.dart';
import '../widgets.dart';
import 'import.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsStore>();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileAndSettings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _Section(l10n.language, [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'system', label: Text(l10n.system)),
                const ButtonSegment(value: 'tr', label: Text('Türkçe')),
                const ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {s.language},
              onSelectionChanged: (v) => s.setLanguage(v.first),
            ),
          ]),
          _Section(l10n.profile, [
            _Row(
              l10n.weight,
              AdjustControl(
                compact: true,
                label: 'kg',
                value: s.weightKg.toStringAsFixed(0),
                onMinus: () =>
                    s.update(weight: (s.weightKg - 1).clamp(30, 250)),
                onPlus: () => s.update(weight: (s.weightKg + 1).clamp(30, 250)),
              ),
            ),
            _Row(
              l10n.height,
              AdjustControl(
                compact: true,
                label: 'cm',
                value: s.heightCm.toStringAsFixed(0),
                onMinus: () =>
                    s.update(height: (s.heightCm - 1).clamp(100, 230)),
                onPlus: () =>
                    s.update(height: (s.heightCm + 1).clamp(100, 230)),
              ),
            ),
            _Row(
              l10n.age,
              AdjustControl(
                compact: true,
                label: l10n.yearsUnit,
                value: '${s.age}',
                onMinus: () => s.update(age: (s.age - 1).clamp(10, 100)),
                onPlus: () => s.update(age: (s.age + 1).clamp(10, 100)),
              ),
            ),
            Text(
              l10n.profileFormulaHelp(s.maxHr),
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ]),
          _Section(l10n.goals, [
            _Row(
              l10n.weeklyGoal,
              AdjustControl(
                compact: true,
                label: 'km',
                value: s.weeklyGoalKm.toStringAsFixed(0),
                onMinus: () =>
                    s.update(weekly: (s.weeklyGoalKm - 1).clamp(1, 300)),
                onPlus: () =>
                    s.update(weekly: (s.weeklyGoalKm + 1).clamp(1, 300)),
              ),
            ),
          ]),
          _Section(l10n.safetyControl, [
            _Row(
              l10n.speedLimit,
              AdjustControl(
                compact: true,
                label: l10n.kmhUnit,
                value: s.speedLimit.toStringAsFixed(0),
                onMinus: () => s.update(limit: (s.speedLimit - 1).clamp(3, 25)),
                onPlus: () => s.update(limit: (s.speedLimit + 1).clamp(3, 25)),
              ),
            ),
            _Row(
              l10n.speedStep,
              SegmentedButton<double>(
                segments: const [
                  ButtonSegment(value: 0.1, label: Text('0.1')),
                  ButtonSegment(value: 0.5, label: Text('0.5')),
                  ButtonSegment(value: 1.0, label: Text('1.0')),
                ],
                selected: {s.speedStep},
                onSelectionChanged: (v) => s.update(step: v.first),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.countdown3Seconds),
              subtitle: Text(l10n.countdownSwitchHelp),
              value: s.appCountdown ?? true,
              onChanged: s.setAppCountdown,
            ),
          ]),
          _Section(l10n.heartRateZones, [
            for (var z = 1; z <= 5; z++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 8,
                  backgroundColor: zoneColors[z],
                ),
                title: Text(l10n.zoneRow(z, zoneNames[z])),
                trailing: Text(
                  '${(s.maxHr * (0.4 + z * 0.1)).round()}–${(s.maxHr * (0.5 + z * 0.1)).round()} bpm',
                ),
              ),
          ]),
          _Section(l10n.manualIncline, [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.myTreadmillHasManualIncline),
              subtitle: Text(l10n.manualInclineSwitchHelp),
              value: s.manualInclineEnabled,
              onChanged: (v) => s.setManualIncline(enabled: v),
            ),
            if (s.manualInclineEnabled) ...[
              _Row(
                l10n.inclineLabel,
                AdjustControl(
                  compact: true,
                  label: '%',
                  value: s.manualInclinePct.toStringAsFixed(1),
                  onMinus: () => s.setManualIncline(
                    pct: (s.manualInclinePct - 0.5).clamp(0.5, 15),
                  ),
                  onPlus: () => s.setManualIncline(
                    pct: (s.manualInclinePct + 0.5).clamp(0.5, 15),
                  ),
                ),
              ),
              Text(
                l10n.manualInclineHelp,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ]),
          _Section(l10n.myData, [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz),
              title: Text(l10n.importBackUpData),
              subtitle: Text(l10n.stravaAppleHealthTCXGPX),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ImportScreen()),
              ),
            ),
          ]),
          _Section(l10n.fitshowTreadmills, [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.treadmillSpeedMiles),
              subtitle: Text(l10n.fitshowMilesHelp),
              value: s.fitshowMiles,
              onChanged: (v) => s.setFitShow(miles: v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.preferFitShowProtocol),
              subtitle: Text(l10n.useFitShowIfTreadmillSupports),
              value: s.preferFitShow,
              onChanged: (v) => s.setFitShow(prefer: v),
            ),
          ]),
          _Section(l10n.about, [
            Text(
              l10n.aboutDescription,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section(this.title, this.children);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  final String label;
  final Widget child;
  const _Row(this.label, this.child);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        child,
      ],
    ),
  );
}
