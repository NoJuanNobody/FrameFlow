import 'package:flutter/material.dart';

import '../derive/sampling.dart';
import '../models/capture_format.dart';
import '../state/frameflow_model.dart';
import '../theme.dart';

/// Which derived videos are saved when a recording finishes, plus the format.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.model});

  final FrameFlowModel model;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('Modes')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              const Text(
                'When a recording finishes, FrameFlow saves a video for each mode that is on.',
                style: TextStyle(
                  color: FrameFlowTheme.muted,
                  height: 1.4,
                  fontSize: 14,
                ),
              ),
              if (model.modeWarning != null) ...[
                const SizedBox(height: 12),
                Text(
                  model.modeWarning!,
                  key: const Key('mode-warning'),
                  style: const TextStyle(
                    color: FrameFlowTheme.ink,
                    height: 1.4,
                    fontSize: 14,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              for (final mode in allDeriveModes)
                SwitchListTile(
                  key: Key('mode-${mode.wireName}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(mode.title),
                  subtitle: Text(
                    '${model.planFor(mode).selectionLabel} · ${model.planFor(mode).timingLabel}',
                    style: const TextStyle(color: FrameFlowTheme.muted),
                  ),
                  value: model.isEnabled(mode),
                  onChanged: (enabled) => model.setModeEnabled(mode, enabled),
                ),
              const SizedBox(height: 8),
              const Text(
                'Time-lapse speed',
                style: TextStyle(fontSize: 13, color: FrameFlowTheme.muted),
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 4, label: Text('4×')),
                  ButtonSegment(value: 8, label: Text('8×')),
                  ButtonSegment(value: 16, label: Text('16×')),
                ],
                selected: {model.timeLapseFactor},
                onSelectionChanged: (value) {
                  model.setTimeLapseFactor(value.first);
                },
              ),
              const SizedBox(height: 28),
              const Text('Format', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              const Text(
                'The stock camera plugin cannot open a 240 fps session. These formats are what a platform channel will ask the device for. Unavailable ones stay disabled.',
                style: TextStyle(
                  color: FrameFlowTheme.muted,
                  height: 1.4,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final format in captureFormats)
                    ChoiceChip(
                      label: Text(format.chipLabel),
                      selected: format.id == model.format.id,
                      onSelected: format.supported
                          ? (_) => model.setFormat(format)
                          : null,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
