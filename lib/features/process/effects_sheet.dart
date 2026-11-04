import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../derive/effects.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';

class EffectsSheet extends ConsumerStatefulWidget {
  const EffectsSheet({super.key, required this.mode});

  final DeriveMode mode;

  @override
  ConsumerState<EffectsSheet> createState() => _EffectsSheetState();
}

class _EffectsSheetState extends ConsumerState<EffectsSheet> {
  var _tab = EffectGroup.lens;
  final _presetName = TextEditingController();

  @override
  void dispose() {
    _presetName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(flowProvider);
    final specs = flow.effects[widget.mode] ?? defaultEffectSpecs();
    final title = switch (widget.mode) {
      DeriveMode.slowMotion => 'Slow Motion',
      DeriveMode.normal => 'Normal Speed',
      DeriveMode.timeLapse => 'Time-lapse',
      DeriveMode.cinematic => 'Cinematic',
    };
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 41,
            height: 5,
            decoration: BoxDecoration(
              color: const Color(0xFF4A4A52),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$title · Effects',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: FrameFlowTheme.raised,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  for (final group in [EffectGroup.lens, EffectGroup.time, EffectGroup.light])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: _Tab(
                          label: switch (group) {
                            EffectGroup.lens => 'Lens',
                            EffectGroup.time => 'Time',
                            EffectGroup.light => 'Light',
                          },
                          selected: _tab == group,
                          onTap: () => setState(() => _tab = group),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'Applied in order: time, then lens, then light. The plain version is always kept.',
              style: TextStyle(color: FrameFlowTheme.dim, fontSize: 12),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              children: [
                if (_tab == EffectGroup.light) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _Primary(
                          label: 'Auto',
                          onTap: () {
                            ref.read(flowProvider).replaceEffects(
                              widget.mode,
                              autoLight(
                                specs,
                                const LightMeasurement(averageLuma: 0.32, contrast: 0.12),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Secondary(
                          label: 'Reset',
                          onTap: () => ref
                              .read(flowProvider)
                              .replaceEffects(widget.mode, resetLight(specs)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                for (final spec in specs)
                  if (spec.group == _tab) _EffectRow(mode: widget.mode, spec: spec),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final preset in flow.presets)
                      ActionChip(
                        label: Text(preset.name),
                        onPressed: () => ref.read(flowProvider).usePreset(widget.mode, preset),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _presetName,
                  decoration: const InputDecoration(
                    hintText: 'Preset name',
                    filled: true,
                    fillColor: FrameFlowTheme.background,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Secondary(
                        label: 'Save preset',
                        onTap: () {
                          ref.read(flowProvider).savePreset(_presetName.text, widget.mode);
                          _presetName.clear();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Primary(
                        label: 'Apply',
                        onTap: () => Navigator.pop(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EffectRow extends ConsumerWidget {
  const _EffectRow({required this.mode, required this.spec});

  final DeriveMode mode;
  final EffectSpec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = catalogEntry(spec.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: spec.enabled ? FrameFlowTheme.accent : FrameFlowTheme.raised,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(entry.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (entry.longEncode)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Text('Slow', style: TextStyle(color: Color(0xFFFFB020), fontSize: 12)),
                  ),
                Switch(
                  key: Key('effect-${spec.id.name}'),
                  value: spec.enabled,
                  onChanged: (value) {
                    if (entry.longEncode && value) {
                      showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          backgroundColor: FrameFlowTheme.card,
                          title: Text(entry.title),
                          content: const Text(
                            'This effect is slow. It is generated in ffmpeg, with no licensed overlay.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Not now'),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.pop(context);
                                ref.read(flowProvider).setEffect(mode, spec.copyWith(enabled: true));
                              },
                              child: const Text('Turn on'),
                            ),
                          ],
                        ),
                      );
                      return;
                    }
                    ref.read(flowProvider).setEffect(mode, spec.copyWith(enabled: value));
                  },
                ),
              ],
            ),
            Text(entry.summary, style: const TextStyle(color: FrameFlowTheme.muted, fontSize: 12)),
            if (spec.enabled && entry.control == EffectControl.slider)
              Slider(
                value: spec.amount.clamp(entry.min, entry.max),
                min: entry.min,
                max: entry.max,
                activeColor: Colors.white,
                onChanged: (value) =>
                    ref.read(flowProvider).setEffect(mode, spec.copyWith(amount: value)),
              ),
            if (spec.enabled && entry.presets.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final preset in entry.presets)
                    ChoiceChip(
                      label: Text(preset),
                      selected: (spec.preset ?? entry.defaultPreset) == preset,
                      onSelected: (_) =>
                          ref.read(flowProvider).setEffect(mode, spec.copyWith(preset: preset)),
                    ),
                ],
              ),
            if (spec.enabled && spec.id == EffectId.fisheye)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Full frame'),
                value: spec.flag,
                onChanged: (value) =>
                    ref.read(flowProvider).setEffect(mode, spec.copyWith(flag: value)),
              ),
            if (spec.enabled && spec.id == EffectId.slowDown)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fill in frames'),
                value: spec.flag,
                onChanged: (value) =>
                    ref.read(flowProvider).setEffect(mode, spec.copyWith(flag: value)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? FrameFlowTheme.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
      ),
    );
  }
}

class _Primary extends StatelessWidget {
  const _Primary({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: FrameFlowTheme.accent,
          shape: const StadiumBorder(),
        ),
        onPressed: onTap,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class _Secondary extends StatelessWidget {
  const _Secondary({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white),
          shape: const StadiumBorder(),
        ),
        onPressed: onTap,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }
}
